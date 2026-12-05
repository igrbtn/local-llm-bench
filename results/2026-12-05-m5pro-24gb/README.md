# 2026-12-05: Qwen4-35B-A3B vs Qwen3.8-27B on a 24 GB MacBook

## Setup

| | |
|---|---|
| Machine | MacBook Pro, Apple M5 Pro, 24 GB unified memory, macOS 27.2 |
| Metal limit | 18.2 GB (`recommendedMaxWorkingSetSize`, `iogpu.wired_limit_mb` left at default) |
| llama.cpp | 1.1.1 (Homebrew, build 12977), first release with `qwen4_moe` |
| Qwen4 | [ggml-org/Qwen4-35B-A3B-GGUF](https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF), `Q2_K` and `Q4_K_M` |
| Qwen3.8 | `lmstudio-community/Qwen3.8-27B-MLX-4bit` (15.7 GB), oMLX engine bundled with LM Studio |
| Raw output | [raw.txt](raw.txt) |

Qwen4-35B-A3B has a 20B n-gram embedding table (about 11 GB at IQ4_NL). llama.cpp `--lazy-mode auto` keeps it memory-mapped on the SSD instead of loading it. The rest of the weights must fit in Metal memory, and that is what decides everything below.

## Qwen4 quant: only Q2_K fits

| Quant | Weights without n-gram table | Result |
|---|---|---|
| Q4_K_M | ~19.9 GB | Above the 18.2 GB Metal limit. `-ngl 99` fails at warmup (`compute status -1`). Auto-fit loads with part of the experts on CPU: 21 t/s gen, 63 t/s prompt at 11k-22k tokens, heavy swapping |
| Q2_K | ~15 GB | All layers on GPU: 55 t/s gen, ~930 t/s prompt |

The Q4_K_M numbers come from an earlier, non-streaming version of the script, so they are not in `raw.txt`.

## Context window (Qwen4 Q2_K)

Needle-in-a-haystack: one key hidden in the middle of the filler text, the model must name the server that holds it.

| Context | KV cache | Weights on GPU | Needle | Prompt speed | Gen after | Swap |
|---|---|---|---|---|---|---|
| 32k | f16 (0.8 GB) | 15.1 GB, all | 22k OK | ~930 t/s | 52 t/s | ~6 GB, mostly at load |
| 64k | f16 (1.6 GB) | 15.1 GB, all | 63k OK | 875 t/s | 49 t/s | 0 |
| **128k** | **q8_0 (1.7 GB)** | **14.7 GB** | **126k OK** | **774 t/s** | **41 t/s** | **0.3 GB** |
| 128k | f16 (3.2 GB) | 13.4 GB | 126k OK | 326 t/s | 25 t/s | 42 GB |
| 262k | f16 (6.4 GB) | 9.6 GB | stopped at 85% | 58 t/s | - | ~1 TB in one hour |

KV cache is about 25 KB per token in f16, because Qwen4 keeps KV only for 10 of its 40 layers (the other 30 are Gated DeltaNet with a fixed-size state). Once KV pushes experts out of Metal memory, prompt speed drops by an order of magnitude and macOS starts paging.

## Qwen4 Q2_K vs Qwen3.8-27B

Quality is 16 questions with a single correct answer (subnetting, ports, RAID, arithmetic, logic, dates, H3C CAS), see `QUESTIONS` in [bench.py](../../bench/bench.py).

| | Qwen4-35B-A3B Q2_K | Qwen3.8-27B MLX 4bit |
|---|---|---|
| Runtime | llama.cpp, 64k ctx | oMLX standalone, memory guard `aggressive` |
| Generation | 55 t/s | 17 t/s |
| Quality, thinking off | 15/16 in 4 s (wrong weekday) | 6/8, then requests rejected by memory guard |
| Quality, thinking on | 15/16 in 22 s (wrong arrival time) | 16/16 in 311 s |
| Needle 7k / 15k / 29k / 59k | all OK, 850-925 t/s | rejected at 7.4k tokens |

Qwen3.8-27B does not load in LM Studio at all with its default guard (`safe`, 15.1 GB ceiling) or `balanced` (13.8 GB). With `aggressive` (16.1 GB) it loads, but the prefill guard leaves under 1 GB for KV and rejects prompts from about 7k tokens.

## Takeaways

1. On a 24 GB Mac the working setup is **Qwen4-35B-A3B Q2_K with 128k context and q8_0 KV cache**. Use 64k with f16 KV if you want zero swap.
2. The rule is simple: weights + KV + compute buffers must stay under ~17 GB of Metal memory. Past that, speed collapses and the SSD takes the writes.
3. Q2_K still makes factual slips (seen on free-form answers), so check what it says.
4. Qwen3.8-27B is slightly more accurate with thinking, but 3x slower and has practically no context on this machine.
