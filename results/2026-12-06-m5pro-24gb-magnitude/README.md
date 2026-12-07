# Qwen4-35B-A3B Q4 on Magnitude, MacBook Pro M5 Pro 24 GB (2026-12-06)

Can a 4-bit Qwen4-35B-A3B run on a 24 GB Mac if the engine streams experts from the SSD?
Same machine and bench as [2026-12-05-m5pro-24gb](../2026-12-05-m5pro-24gb/README.md).

- Engine: [Magnitude](https://github.com/magnitudedev/magnitude) 0.3.19, CLI only, `magnitude serve` on loopback.
- Model: `unsloth/Qwen4-35B-A3B-GGUF` UD-Q4_K_XL, 36.2 GB in two shards (24.7 GB weights + 11.5 GB n-gram table).
- Drafter: none. Magnitude turned it off itself ("not faster on this computer"). Drafters were compared in a separate run below.
- Magnitude's own placement plan before loading: 9.8 GB in unified memory, 14.2 GB streamed from SSD,
  11.6 GB stays on SSD; estimated decode ~36 tok/s. This is the engine's estimate, not a measurement.

## Results

| Test | Magnitude, UD-Q4_K_XL | llama.cpp, Q2_K (previous run) |
|---|---|---|
| Quiz, thinking off | 14/16 | 15/16 |
| Quiz, thinking on | 16/16 | 15/16 |
| Generation, 400-token answer | 25.0 t/s | 52-56 t/s at 32k, 41 t/s at 128k q8_0 |
| Prefill, 7.4k tokens | 1020 t/s | ~930 t/s |
| Prefill, 29k tokens | 710 t/s | ~875 t/s (64k f16 config) |
| Prefill, 87k tokens | 466 t/s, ttft 187 s | 774 t/s at 126k (128k q8_0 config) |
| Needle found | 3/3 (7.4k, 29k, 87k) | yes, up to 126k |
| Swapouts during the run | 2 MB | ~0 to 0.3 GB |

Generation inside the needle runs read 13.9-14.7 t/s, but those answers are about 15 tokens long,
so treat them as noisy. The first speed request also waited for the model to load (ttft 99 s).

For reference, the same 4-bit class through llama.cpp mmap (Q4_K_M, previous run) gave 21 t/s generation,
63 t/s prefill and heavy swap.

## Long context

Magnitude advertises 512K served context for this model. That is the model's ceiling; the context
actually available depends on free memory (about 11 KB of context memory per token in the engine's log).

| Needle | Result | Prefill | ttft | Generation | Swapouts |
|---|---|---|---|---|---|
| 126k tokens | found | 399 t/s | 316 s | 16.0 t/s | 1.3 GB (a 4 GB VM was running) |
| 256k tokens | found | 261 t/s | 981 s | 12.2 t/s | 0 MB |
| 512k tokens | failed: the engine could not allocate 0.85 GB for the context, empty answer | - | - | - | - |

With the VM running, the 256k request was refused up front (HTTP 400 `context_exceeds_memory`:
2.8 GB needed, 0.56 GB available). For comparison, Q2_K on llama.cpp at 262k gave 58 t/s prefill
and about 1 TB of swap writes in an hour.

## Drafters (speculative decoding)

Separate run after midnight, nothing else heavy running. Same model, needles at 7.4k and 29k only.

| Drafter | 400-token answer | Quiz off / on | Quiz with thinking, total | Needle 7.4k / 29k, gen on ~15-token answers |
|---|---|---|---|---|
| none | 21.2 t/s | 14/16 / 16/16 | 55 s | 14.0 / 14.9 t/s |
| DFlash2 (`magnitudedev/Qwen4-35B-A3B-GGUF`, 790 MB) | 27.3 t/s (+29%) | 14/16 / 16/16 | 45 s | 12.5 / 10.6 t/s |
| built-in MTP heads of the Unsloth GGUF | failed to load: internal load failure in the head graph, every request HTTP 409 | - | - | - |

DFlash2 pays off on long answers and does nothing for accuracy; on answers of a dozen tokens it is slower.
The no-drafter number (21.2 t/s) is below the first run (25.0 t/s), which may have shared the machine
with a 4 GB VM; treat the spread as run-to-run noise of about 15%.

## Same suite on Q2_K (2026-12-07)

`ggml-org/Qwen4-35B-A3B-GGUF` Q2_K (28.5 GB with the n-gram table), the same files as the llama.cpp run,
served by Magnitude 0.3.19. Nothing else heavy running.

The first no-drafter pass started while the model was still loading (`magnitude models load` returns
before the weights are read), so it measured the disk: 3.7 t/s generation, 105 s ttft. It is left out
below; `scripts/run_magnitude.sh` now waits for loading to finish. This GGUF has no built-in MTP heads
(Magnitude: "This drafter isn't available for this model"), so that pass ran without a drafter and is
the baseline.

| Drafter | 400-token answer | Quiz off / on | Quiz with thinking, total | Prefill 7.4k / 29k | Needle gen, ~15-token answers | Swapouts |
|---|---|---|---|---|---|---|
| none | 33.2 t/s | 15/16 / 15/16 | 51 s | 1155 / 755 t/s | 21.9 / 22.5 t/s | 1.6 GB |
| DFlash2 | 33.9 t/s | 15/16 / 16/16 | 48 s | 1092 / 747 t/s | 12.2 / 16.1 t/s | 1.9 GB |

Long context, no drafter:

| Needle | Result | Prefill | ttft | Generation |
|---|---|---|---|---|
| 87k tokens | found | 437 t/s | 199 s | 21.6 t/s |
| 126k tokens | found | 401 t/s | 315 s | 22.4 t/s |
| 256k tokens | found | 269 t/s | 953 s | 15.3 t/s |

Swapouts over the three long needles: 2.8 GB. With Q2_K DFlash2 brings nothing on long answers,
unlike Q4 (+29%). Q2_K on Magnitude generates faster than Q4 on Magnitude (33 vs 21-25 t/s) but slower
than Q2_K on llama.cpp (52-56 t/s); prefill and long context are about the same as Q4, and Q2_K reaches
256k here, where llama.cpp swapped about 1 TB.

## Takeaway

Expert streaming makes Q4 usable on 24 GB: no swap, quiz on par or better than Q2_K, about half the
generation speed of Q2_K. Q2_K on llama.cpp stays the faster choice up to 128k; Q4 on Magnitude is the more
accurate one and reaches 256k context without swap, where llama.cpp thrashed. Past 128k Q2_K on Magnitude
is the faster option (15-22 t/s generation at 126-256k, a few GB of swap). 512k does not fit in 24 GB.
Single run, one machine.

Raw output: [raw.txt](raw.txt).
