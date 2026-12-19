#!/bin/bash
# Muse Glimmer 1.5 30B (dense) on a 24 GB Mac: optionally frees Metal memory from another
# resident model server, runs the llama.cpp suite with reasoning_effort low/xhigh, then
# starts that server again.
#
# Usage: scripts/run_muse_glimmer.sh [QUANT]      (default UD-Q4_K_XL)
# Env:   DIR        folder with the Unsloth GGUFs (default ~/models/Muse-Glimmer-1.5-30B-GGUF)
#        STOP_CMD   command that stops a resident model server before the run (optional)
#        START_CMD  command that starts it again afterwards (optional)
#        PORT, CTX, KV, NEEDLES, SUITE, EXTRA   passed to run_llamacpp.sh
set -u
QUANT=${1:-UD-Q4_K_XL}
DIR=${DIR:-$HOME/models/Muse-Glimmer-1.5-30B-GGUF}
HERE=$(cd "$(dirname "$0")/.." && pwd)
MODEL=$DIR/Muse-Glimmer-1.5-30B-$QUANT.gguf
OUTDIR=$HERE/results/$(date +%Y-%m-%d)-m5pro-24gb-muse-glimmer
mkdir -p "$OUTDIR"
OUT=$OUTDIR/raw-$QUANT.txt

[ -f "$MODEL" ] || { echo "no $MODEL"; exit 1; }

# Two ~15-19 GB models do not fit next to each other under the ~18 GB Metal limit.
[ -n "${STOP_CMD:-}" ] && eval "$STOP_CMD"
trap '[ -n "${START_CMD:-}" ] && eval "$START_CMD"' EXIT

MODEL=$MODEL PORT=${PORT:-8090} CTX=${CTX:-32768} KV=${KV:-f16} \
  NEEDLES=${NEEDLES:-"340 1350"} SUITE=${SUITE:-full} EXTRA=${EXTRA:-} \
  EFFORT_OFF=low EFFORT_ON=xhigh \
  "$HERE/scripts/run_llamacpp.sh" "$OUT"
echo "results: $OUT"
