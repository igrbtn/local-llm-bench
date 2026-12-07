#!/bin/bash
# Run the bench suite against a model served by Magnitude (https://github.com/magnitudedev/magnitude).
# Needs a running `magnitude serve` (loopback, port 10100) and a model it already lists.
#   MODEL_ID=<id from `magnitude models list`> scripts/run_magnitude.sh results/out.txt
# Optional: NEEDLES="340 1350 4000", SUITE=full|needle, DRAFTER=none|auto|built-in, MAG=path to magnitude
set -u
OUT=${1:?usage: run_magnitude.sh OUTPUT_FILE}
: "${MODEL_ID:?set MODEL_ID to an id from magnitude models list}"
NEEDLES=${NEEDLES:-"340 1350 4000"}
SUITE=${SUITE:-full}
MAG=${MAG:-magnitude}
HERE=$(cd "$(dirname "$0")/.." && pwd)
BASE=http://127.0.0.1:10100/inference
BENCH="python3 $HERE/bench/bench.py --base-url $BASE --model $MODEL_ID"

swapouts() { vm_stat | awk '/Swapouts/ {gsub("\\.","",$2); print $2}'; }
page_kb=$(( $(pagesize) / 1024 ))

echo "===== magnitude $($MAG --version 2>&1 | head -1) | model=$MODEL_ID drafter=${DRAFTER:-default}" >> "$OUT"
if [ -n "${DRAFTER:-}" ]; then
  $MAG models drafter "$MODEL_ID" "$DRAFTER" >> "$OUT" 2>&1
fi
SW0=$(swapouts)
T0=$(date +%s)
$MAG models load "$MODEL_ID" >> "$OUT" 2>&1 || { echo "load failed" >> "$OUT"; exit 1; }
# load returns while weights are still being read; benchmarking then would measure the disk
i=0
while $MAG status 2>&1 | grep -q 'Active model.*Loading' && [ $i -lt 300 ]; do sleep 2; i=$((i + 1)); done
echo "load time: $(( $(date +%s) - T0 )) s" >> "$OUT"
$MAG status 2>&1 | grep -iE 'active model|context|placement|memory' >> "$OUT"
echo "memory after load: $(memory_pressure | tail -1)" >> "$OUT"

if [ "$SUITE" = "full" ]; then
  $BENCH speed >> "$OUT" 2>&1
  $BENCH quality --thinking off >> "$OUT" 2>&1
  $BENCH quality --thinking on >> "$OUT" 2>&1
fi
for n in $NEEDLES; do
  $BENCH needle --entries "$n" >> "$OUT" 2>&1 || { echo "needle $n failed" >> "$OUT"; break; }
done

echo "memory after run: $(memory_pressure | tail -1)" >> "$OUT"
echo "swapouts during run: $(( ($(swapouts) - SW0) * page_kb / 1024 )) MB" >> "$OUT"
