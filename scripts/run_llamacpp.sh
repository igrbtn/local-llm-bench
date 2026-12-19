#!/bin/bash
# Start llama-server with one config, run the benchmark suite, stop the server.
#
# Usage:
#   MODEL=/path/model-00001-of-00003.gguf CTX=131072 KV=q8_0 NEEDLES="340 680 1350 2700" \
#     scripts/run_llamacpp.sh results/my-run.txt
#
# Env:
#   MODEL    first GGUF shard (required)
#   CTX      context size (default 32768)
#   KV       KV cache type: f16, q8_0, q4_0 (default f16)
#   NEEDLES  space-separated needle sizes in entries, ~21.8 tokens each (default "340 680 1350")
#   SUITE    "full" = speed + quality off/on + needles, "quick" = speed + quality off + needles,
#            "needle" = needles only (default full)
#   PORT     server port (default 8089)
#   EXTRA    extra llama-server args, e.g. "--mmproj /path/mmproj.gguf";
#            low-RAM MoE: "--cpu-moe --moe-cache-mib 2048" keeps experts in mmap on SSD
#   EFFORT_OFF / EFFORT_ON  reasoning_effort for thinking off/on runs, for models that always
#            reason and take a level instead of enable_thinking (Muse Glimmer: low / xhigh)
#
# Also logs peak footprint / RSS of the server and SSD page-ins (OUT.mem.<ts>.log has samples).
set -u
OUT=${1:?usage: run_llamacpp.sh OUTPUT_FILE}
: "${MODEL:?set MODEL to the first GGUF shard}"
CTX=${CTX:-32768}
KV=${KV:-f16}
NEEDLES=${NEEDLES:-"340 680 1350"}
SUITE=${SUITE:-full}
PORT=${PORT:-8089}
EXTRA=${EXTRA:-}
HERE=$(cd "$(dirname "$0")/.." && pwd)
LOG=${OUT%.txt}.server.log
BENCH="python3 $HERE/bench/bench.py --base-url http://127.0.0.1:$PORT --model local"
[ -n "${EFFORT_OFF:-}" ] && BENCH="$BENCH --effort-off $EFFORT_OFF"
[ -n "${EFFORT_ON:-}" ] && BENCH="$BENCH --effort-on $EFFORT_ON"

swapouts() { vm_stat | awk '/Swapouts/ {gsub("\\.","",$2); print $2}'; }
pageins() { vm_stat | awk '/Pageins/ {gsub("\\.","",$2); print $2}'; }
page_kb=$(( $(pagesize) / 1024 ))
MEMLOG=${OUT%.txt}.mem.$(date +%s).log

# Every 2 s: phys footprint (anon + wired, what the process really holds) and RSS
# (also counts clean mmap pages of the weights, which the OS can drop and re-read from SSD).
sample_mem() {
  while kill -0 "$1" 2>/dev/null; do
    fp=$(top -l 1 -pid "$1" -stats mem | tail -1)
    rss=$(ps -o rss= -p "$1" | tr -d ' ')
    echo "$(date +%s) fp=$fp rss_kb=$rss" >> "$MEMLOG"
    sleep 2
  done
}
to_mb() { awk '{v=$1; u=substr(v,length(v)); n=v+0; if(u=="G")n*=1024; else if(u=="K")n/=1024; else if(u=="B")n/=1048576; printf "%d", n}'; }
mem_peaks() {
  fpmax=$(sed -n 's/.*fp=\([^ ]*\).*/\1/p' "$MEMLOG" | sed 's/[+-]$//' | to_mb_all | sort -n | tail -1)
  rssmax=$(sed -n 's/.*rss_kb=\([0-9]*\).*/\1/p' "$MEMLOG" | sort -n | tail -1)
  echo "peak footprint: ${fpmax:-?} MB, peak RSS: $(( ${rssmax:-0} / 1024 )) MB"
}
to_mb_all() { while read -r v; do echo "$v" | to_mb; echo; done; }

echo "===== llama.cpp $(llama-server --version 2>&1 | head -1) | model=$(basename "$MODEL") ctx=$CTX kv=$KV" >> "$OUT"
SW0=$(swapouts)
PI0=$(pageins)
# --lazy-mode auto keeps per-layer n-gram embeddings (Qwen4) on disk instead of RAM.
# No -ngl: let llama.cpp fit layers into Metal memory itself; -ngl 99 overflows on 24 GB Macs.
llama-server -m "$MODEL" --lazy-mode auto -c "$CTX" -np 1 -fa on -ctk "$KV" -ctv "$KV" \
  --host 127.0.0.1 --port "$PORT" -lv 4 $EXTRA > "$LOG" 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null' EXIT
sample_mem $SRV &

for i in $(seq 1 300); do
  curl -s "127.0.0.1:$PORT/health" | grep -q '"ok"' && break
  kill -0 $SRV 2>/dev/null || break
  sleep 2
done
if ! curl -s "127.0.0.1:$PORT/health" | grep -q '"ok"'; then
  echo "server failed to start, see $LOG" >> "$OUT"
  exit 1
fi

grep -E 'memory_breakdown_print: \|   - MTL0|KV buffer size|compute buffer size|failed to compute' "$LOG" \
  | sed 's/^[0-9.]* [A-Z] //' | tail -5 >> "$OUT"
echo "memory after load: $(memory_pressure | tail -1)" >> "$OUT"
echo "after load: $(mem_peaks)" >> "$OUT"
PI1=$(pageins)

if [ "$SUITE" = "full" ] || [ "$SUITE" = "quick" ]; then
  $BENCH speed >> "$OUT" 2>&1
  $BENCH quality --thinking off >> "$OUT" 2>&1
fi
[ "$SUITE" = "full" ] && $BENCH quality --thinking on >> "$OUT" 2>&1
for n in $NEEDLES; do
  $BENCH needle --entries "$n" >> "$OUT" 2>&1 || { echo "needle $n failed" >> "$OUT"; break; }
done

echo "memory after run: $(memory_pressure | tail -1)" >> "$OUT"
echo "during run: $(mem_peaks)" >> "$OUT"
echo "SSD page-ins: load $(( (PI1 - PI0) * page_kb / 1024 )) MB, run $(( ($(pageins) - PI1) * page_kb / 1024 )) MB" >> "$OUT"
echo "swapouts during run: $(( ($(swapouts) - SW0) * page_kb / 1024 )) MB" >> "$OUT"
