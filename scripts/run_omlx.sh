#!/bin/bash
# Run an MLX model on the oMLX engine bundled with LM Studio, as a standalone server,
# so the memory guard tier can be chosen without touching LM Studio settings.
#
# Usage:
#   MODEL_DIR=~/.lmstudio/models/lmstudio-community/Qwen3.8-27B-MLX-4bit GUARD=aggressive \
#     scripts/run_omlx.sh results/my-run.txt
#
# Env:
#   MODEL_DIR  MLX model directory (required)
#   GUARD      oMLX memory guard: safe, balanced, aggressive (default balanced)
#   OMLX_PY    python of the bundled oMLX (default: newest under ~/.lmstudio/extensions/backends/vendor/_amphibian)
#   NEEDLES    needle sizes in entries (default "340 680 1350 2700")
#   PORT       server port (default 8000)
set -u
OUT=${1:?usage: run_omlx.sh OUTPUT_FILE}
: "${MODEL_DIR:?set MODEL_DIR to the MLX model directory}"
GUARD=${GUARD:-balanced}
NEEDLES=${NEEDLES:-"340 680 1350 2700"}
PORT=${PORT:-8000}
if [ -z "${OMLX_PY:-}" ]; then
  OMLX_PY=$(ls -d ~/.lmstudio/extensions/backends/vendor/_amphibian/app-omlx-* 2>/dev/null | sort -V | tail -1)/bin/python
fi
HERE=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
LOG=${OUT%.txt}.server.log
BENCH="python3 $HERE/bench/bench.py --base-url http://127.0.0.1:$PORT --model m"

mkdir -p "$WORK/models" "$WORK/base"
ln -s "$MODEL_DIR" "$WORK/models/m"
echo "===== oMLX $("$OMLX_PY" -m omlx.cli --version 2>&1 | tail -1) | model=$(basename "$MODEL_DIR") guard=$GUARD" >> "$OUT"
"$OMLX_PY" -m omlx.cli serve --model-dir "$WORK/models" --host 127.0.0.1 --port "$PORT" \
  --memory-guard "$GUARD" --max-concurrent-requests 1 --base-path "$WORK/base" --headless > "$LOG" 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null; rm -rf "$WORK"' EXIT

for i in $(seq 1 120); do
  curl -s "127.0.0.1:$PORT/v1/models" | grep -q '"m"' && break
  kill -0 $SRV 2>/dev/null || break
  sleep 2
done

if ! $BENCH speed >> "$OUT" 2>&1; then
  grep -E '507|400' "$LOG" | sed 's/.*WARNING - //' | tail -1 >> "$OUT"
  exit 1
fi
echo "memory after load: $(memory_pressure | tail -1)" >> "$OUT"
$BENCH quality --thinking off >> "$OUT" 2>&1 || grep -E ' 400: ' "$LOG" | sed 's/.*WARNING - //' | tail -1 >> "$OUT"
$BENCH quality --thinking on >> "$OUT" 2>&1 || grep -E ' 400: ' "$LOG" | sed 's/.*WARNING - //' | tail -1 >> "$OUT"
for n in $NEEDLES; do
  if ! $BENCH needle --entries "$n" >> "$OUT" 2>&1; then
    echo "needle $n failed: $(grep -E ' 400: ' "$LOG" | sed 's/.*WARNING - //' | tail -1)" >> "$OUT"
    break
  fi
done
