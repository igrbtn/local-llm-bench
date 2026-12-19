# CLAUDE.md

## Overview
Public repo igrbtn/local-llm-bench: benchmarks of local LLMs (speed, accuracy, context window) over OpenAI-compatible endpoints.
Класс: B

## Quick Start
- `python3 bench/bench.py --base-url URL --model NAME speed|quality|needle`
- `scripts/run_llamacpp.sh OUT` (env MODEL, CTX, KV, NEEDLES, SUITE), `scripts/run_omlx.sh OUT` (env MODEL_DIR, GUARD), `scripts/run_magnitude.sh OUT` (env MODEL_ID, NEEDLES; needs `magnitude serve`)
- `scripts/run_muse_glimmer.sh [QUANT]` - Muse Glimmer 1.5 wrapper (effort low/xhigh, env STOP_CMD/START_CMD to free memory)

## Architecture
- `bench/bench.py` - stdlib only, streaming client, quiz and needle generator.
- `scripts/` - start a server for one config, run the suite, stop it. ASCII only, bash 3.2.
- `results/<date>-<hardware>/` - README.md with tables + sanitized raw.txt.

## Rules
- Public repo: no hostnames, LAN IPs, usernames or home paths in results. Strip server logs before committing.
- Numbers in results only from actual runs; mark estimates as such.

## Testing
`python3 -m pytest -q`, `ruff check .`

## Versioning
Semver in pyproject.toml and `__version__` in bench/bench.py.
