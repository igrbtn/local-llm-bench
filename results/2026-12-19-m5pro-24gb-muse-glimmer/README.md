# 2026-12-19: Muse Glimmer 1.5 30B (dense) on a 24 GB MacBook

## Setup

| | |
|---|---|
| Machine | MacBook Pro, Apple M5 Pro, 24 GB unified memory, macOS 27.2 |
| Metal limit | 18.2 GB (default `iogpu.wired_limit_mb`) |
| llama.cpp | 1.1.1 (Homebrew, build 12977); text works, `muse-glimmer` arch and `inkling2` tokenizer are already there |
| Model | [unsloth/Muse-Glimmer-1.5-30B-GGUF](https://huggingface.co/unsloth/Muse-Glimmer-1.5-30B-GGUF) `UD-Q4_K_XL` (15.7 GB, conversion of Meta's INT4 QAT), sha256 checked |
| Server | `-c 32768 -np 1 -fa on`, f16 KV, all 53/53 layers on GPU |
| Reasoning | always on; `reasoning_effort` `low` for "off" runs, `xhigh` for "on" runs (bench 0.3.0 `--effort-off/--effort-on`) |
| Raw output | [raw.txt](raw.txt) |
| Not tested | vision/video: needs llama.cpp after PR #35153 (merged 2026-12-18), not in Homebrew 1.1.1/1.2.0 yet |

Run: `scripts/run_muse_glimmer.sh` (the resident Qwen4 server was stopped for the run).

## Results

| | Muse Glimmer 1.5 UD-Q4_K_XL | Qwen4-35B-A3B Q2_K (2026-12-05, same Mac) |
|---|---|---|
| Architecture | dense 30B | MoE 35B, 3B active |
| Metal memory | 14.2 GB weights + 0.5 GB KV (32k) + 0.2 GB compute | ~15 GB |
| Generation | **17.3 t/s** (16.5-17.6 after long prompts) | 55 t/s |
| Prompt processing | 291 t/s at 6k, 274 t/s at 24k | ~930 t/s |
| Quiz, effort low / thinking off | **16/16** in 110 s, 1760 tokens | 15/16 in 4 s |
| Quiz, effort xhigh / thinking on | **16/16** in 433 s, 7356 tokens | 15/16 in 22 s |
| Needle 6k / 24k | OK / OK (ttft 22 s / 89 s) | OK, 850-925 t/s |
| Swap during run | 3.1 GB | ~6 GB, mostly at load |

Even at `low` the model reasons briefly before every answer (about 340 reasoning characters per question), so "off" is not free: 7 s per quiz question instead of a fraction of a second on Qwen4 with thinking off. llama.cpp 1.1.1 puts the `assistant to=self` channel into `reasoning_content`, the answer itself comes back clean.

## 128k context

Only 13 of 52 layers use full attention; the other 39 are sliding-window (2048 tokens), so KV stays small: 513 MiB at 32k, 1761 MiB at 128k (f16, about 13.6 KB per token). Second run with `-c 131072`, needle only:

| Prompt | Needle | Time to first token | Prompt speed | Gen after |
|---|---|---|---|---|
| 52k | OK | 205 s | 255 t/s | 15.6 t/s |
| 117k | OK | 554 s (9 min) | 211 t/s | 13.2 t/s |

Metal: 14.2 GB weights + 1.8 GB KV + 0.3 GB compute = 16.3 GB of 18.2 GB, all layers on GPU. The machine is tight on memory at this size: 5.6 GB of swap and 19 GB of SSD page-ins during the run (macOS dropped clean weight pages and read them back), yet no speed cliff like Qwen4 Q2_K at 128k f16 (326 t/s, 42 GB swap). Beyond 128k was not tried.

## Takeaways

1. UD-Q4_K_XL fits a 24 GB Mac fully on GPU with room left for context. Accuracy on this quiz is the best measured so far on this machine: 16/16 in both modes.
2. It is dense, so it is 3x slower than Qwen4-35B-A3B Q2_K in generation (17 vs 55 t/s) and prompt processing (~280 vs ~930 t/s). For interactive use and long documents Qwen4 Q2_K stays faster; Muse Glimmer is the more accurate option when 17 t/s is enough.
3. 128k context works with f16 KV: needle found at 117k tokens, but the first token takes 9 minutes.
4. Do not run it next to another resident model: both together exceed the Metal limit.
