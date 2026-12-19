# local-llm-bench

[Русская версия](README.ru.md)

Small, reproducible benchmarks of local LLMs on consumer hardware: generation and prompt speed, accuracy on questions with one correct answer, and how far the context window really goes before memory runs out.

Everything talks to an OpenAI-compatible endpoint, so the same suite runs against llama.cpp, oMLX, LM Studio, Ollama or Magnitude.

## Results

| Date | Hardware | Models | Report |
|---|---|---|---|
| 2026-12-05 | MacBook Pro M5 Pro, 24 GB | Qwen4-35B-A3B (Q2_K, Q4_K_M), Qwen3.8-27B MLX 4bit | [results/2026-12-05-m5pro-24gb](results/2026-12-05-m5pro-24gb/README.md) |
| 2026-12-06 | MacBook Pro M5 Pro, 24 GB | Qwen4-35B-A3B UD-Q4_K_XL and Q2_K on Magnitude (SSD expert streaming), drafters, context up to 256k | [results/2026-12-06-m5pro-24gb-magnitude](results/2026-12-06-m5pro-24gb-magnitude/README.md) |
| 2026-12-09 | MacBook Pro M5 Pro, 24 GB | Qwen4-35B-A3B Q2_K with and without the Cyber refusal-removal LoRA: refusals, speed, quiz | [results/2026-12-09-m5pro-24gb-cyber-lora](results/2026-12-09-m5pro-24gb-cyber-lora/README.md) |
| 2026-12-19 | MacBook Pro M5 Pro, 24 GB | Muse Glimmer 1.5 30B dense, UD-Q4_K_XL: 16/16 quiz at effort low and xhigh, 17 t/s, ~280 t/s prefill, needle OK at 117k | [results/2026-12-19-m5pro-24gb-muse-glimmer](results/2026-12-19-m5pro-24gb-muse-glimmer/README.md) |

Short version for a 24 GB Mac: **Qwen4-35B-A3B Q2_K, 128k context, q8_0 KV cache** gives 41-55 t/s generation, ~770-930 t/s prompt processing and finds a needle at 126k tokens without swapping. On llama.cpp, Q4_K_M and anything past 128k do not fit into Metal memory and fall off a cliff.

If accuracy matters more than speed: **UD-Q4_K_XL on [Magnitude](https://github.com/magnitudedev/magnitude)**, which streams experts from the SSD. 16/16 on the quiz with thinking, 25 t/s generation, needle found at 256k (261 t/s prefill, 16 min to first token) without swap; 512k does not fit. Q2_K on Magnitude gives 33 t/s and also reaches 256k (15 t/s generation, a few GB of swap). The DFlash2 drafter adds 29% on Q4 and nothing on Q2_K.

```bash
llama-server -m Qwen4-35B-A3B-Q2_K-00001-of-00003.gguf --lazy-mode auto \
  -c 131072 -ctk q8_0 -ctv q8_0 -np 1 -fa on
```

## What is measured

| Test | How |
|---|---|
| `speed` | 400-token answer, generation t/s and time to first token |
| `quality` | 16 questions with one correct answer (subnetting, ports, RAID, arithmetic, logic, dates), scored automatically; with thinking off and on |
| `needle` | N filler lines about servers, one of them carries a key; the model must name the server and the key. ~21.8 tokens per line |
| memory | Metal buffers from the llama.cpp log, `memory_pressure`, swapouts during the run |

Prompts are in Russian (the author's working language); scoring does not depend on that.

## Running

Requirements: Python 3.10+, `llama-server` (llama.cpp), LM Studio with the oMLX engine or Magnitude, macOS for the memory counters.

```bash
# one config on llama.cpp: speed, quality, needles
MODEL=~/models/Qwen4-35B-A3B-GGUF/Qwen4-35B-A3B-Q2_K-00001-of-00003.gguf \
CTX=131072 KV=q8_0 NEEDLES="340 1350 5800" \
  scripts/run_llamacpp.sh results/my-run.txt

# an MLX model on LM Studio's bundled oMLX, with a chosen memory guard
MODEL_DIR=~/.lmstudio/models/lmstudio-community/Qwen3.8-27B-MLX-4bit GUARD=aggressive \
  scripts/run_omlx.sh results/my-run.txt

# a GGUF served by Magnitude (expert streaming from SSD); start `magnitude serve` first
MODEL_ID=<id from magnitude models list> NEEDLES="340 1350 4000" \
  scripts/run_magnitude.sh results/my-run.txt

# or call the benchmark directly against any running server
python3 bench/bench.py --base-url http://127.0.0.1:8080 --model local speed
python3 bench/bench.py --base-url http://127.0.0.1:8080 --model local quality --thinking on
python3 bench/bench.py --base-url http://127.0.0.1:8080 --model local needle --entries 5800
```

Needle sizes: 340 entries is about 7.4k tokens, 1350 about 29k, 2900 about 63k, 4000 about 87k, 5800 about 126k, 11700 about 255k.

Tests: `python3 -m pytest -q`.

## Notes

- Pass `enable_thinking: false` to turn thinking off on Qwen4 in llama.cpp; `reasoning_effort: off` conflicts with the server's default and returns HTTP 500.
- Models that always reason and take a level instead (Muse Glimmer: `reasoning_effort` low/medium/high/xhigh, default xhigh) need `--effort-off low --effort-on xhigh` in bench.py, or `EFFORT_OFF=low EFFORT_ON=xhigh` for the runner; otherwise "thinking off" still reasons at xhigh.
- Do not use `-ngl 99` for models that are near the Metal limit; let llama.cpp fit the layers.
- Watch the swap counter: a config that does not fit can write hundreds of GB to the SSD in an hour.

## License

MIT
