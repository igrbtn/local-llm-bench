# local-llm-bench

[English version](README.md)

Небольшие воспроизводимые бенчмарки локальных LLM на обычном железе: скорость генерации и обработки промпта, точность на вопросах с однозначным ответом и реальный предел контекстного окна до того, как кончится память.

Все тесты ходят в OpenAI-совместимый API, поэтому один и тот же набор работает с llama.cpp, oMLX, LM Studio, Ollama и Magnitude.

## Результаты

| Дата | Железо | Модели | Отчёт |
|---|---|---|---|
| 2026-12-05 | MacBook Pro M5 Pro, 24 GB | Qwen4-35B-A3B (Q2_K, Q4_K_M), Qwen3.8-27B MLX 4bit | [results/2026-12-05-m5pro-24gb](results/2026-12-05-m5pro-24gb/README.md) (EN) |
| 2026-12-06 | MacBook Pro M5 Pro, 24 GB | Qwen4-35B-A3B UD-Q4_K_XL и Q2_K на Magnitude (подкачка экспертов с SSD), драфтеры, контекст до 256k | [results/2026-12-06-m5pro-24gb-magnitude](results/2026-12-06-m5pro-24gb-magnitude/README.md) (EN) |
| 2026-12-09 | MacBook Pro M5 Pro, 24 GB | Qwen4-35B-A3B Q2_K с LoRA Cyber (снятие отказов) и без неё: отказы, скорость, викторина | [results/2026-12-09-m5pro-24gb-cyber-lora](results/2026-12-09-m5pro-24gb-cyber-lora/README.md) (EN) |
| 2026-12-19 | MacBook Pro M5 Pro, 24 GB | Muse Glimmer 1.5 30B dense, UD-Q4_K_XL: викторина 16/16 на effort low и xhigh, 17 t/s, prefill ~280 t/s, needle на 117k найден | [results/2026-12-19-m5pro-24gb-muse-glimmer](results/2026-12-19-m5pro-24gb-muse-glimmer/README.md) (EN) |

Коротко для Mac на 24 GB: **Qwen4-35B-A3B Q2_K, контекст 128k, KV-кэш q8_0**. Генерация 41-55 t/s, обработка промпта ~770-930 t/s, «иголку» на 126k токенов находит без свопа. На llama.cpp Q4_K_M и всё, что больше 128k, в память Metal не помещается, и скорость падает в разы.

Если точность важнее скорости: **UD-Q4_K_XL на [Magnitude](https://github.com/magnitudedev/magnitude)**, который подкачивает экспертов с SSD. 16/16 в викторине с thinking, генерация 25 t/s, «иголка» на 256k найдена (prefill 261 t/s, первый токен через 16 мин) без свопа; 512k не помещается. Q2_K на Magnitude даёт 33 t/s и тоже берёт 256k (генерация 15 t/s, своп в несколько GB). Драфтер DFlash2 ускоряет Q4 на 29%, а Q2_K не ускоряет.

```bash
llama-server -m Qwen4-35B-A3B-Q2_K-00001-of-00003.gguf --lazy-mode auto \
  -c 131072 -ctk q8_0 -ctv q8_0 -np 1 -fa on
```

### Главные цифры

| Конфиг | Промпт | Генерация | Иголка | Своп |
|---|---|---|---|---|
| Qwen4 Q2_K, 64k, KV f16 | 875 t/s | 49 t/s | 63k OK | 0 |
| Qwen4 Q2_K, 128k, KV q8_0 | 774 t/s | 41 t/s | 126k OK | 0.3 GB |
| Qwen4 Q2_K, 128k, KV f16 | 326 t/s | 25 t/s | 126k OK | 42 GB |
| Qwen4 Q2_K, 262k, KV f16 | 58 t/s | - | остановлен | ~1 TB за час |
| Qwen4 Q4_K_M, 32k | 63 t/s | 21 t/s | 22k OK | сильный |
| Qwen3.8-27B MLX 4bit | - | 17 t/s | отказ уже на 7.4k | - |

Точность на 16 вопросах: Qwen4 Q2_K 15/16 и с thinking, и без; Qwen3.8-27B 16/16 с thinking, но в 14 раз дольше.

## Что измеряется

| Тест | Как |
|---|---|
| `speed` | ответ на 400 токенов, скорость генерации и время до первого токена |
| `quality` | 16 вопросов с одним правильным ответом (подсети, порты, RAID, арифметика, логика, даты), проверка автоматическая, с thinking и без |
| `needle` | N строк про серверы, в одной из них ключ; модель должна назвать сервер и ключ. ~21.8 токена на строку |
| память | буферы Metal из лога llama.cpp, `memory_pressure`, swapouts за прогон |

## Запуск

Нужно: Python 3.10+, `llama-server` (llama.cpp), LM Studio с движком oMLX или Magnitude, macOS для счётчиков памяти.

```bash
# один конфиг на llama.cpp: скорость, точность, иголки
MODEL=~/models/Qwen4-35B-A3B-GGUF/Qwen4-35B-A3B-Q2_K-00001-of-00003.gguf \
CTX=131072 KV=q8_0 NEEDLES="340 1350 5800" \
  scripts/run_llamacpp.sh results/my-run.txt

# MLX-модель на встроенном в LM Studio oMLX с выбранным memory guard
MODEL_DIR=~/.lmstudio/models/lmstudio-community/Qwen3.8-27B-MLX-4bit GUARD=aggressive \
  scripts/run_omlx.sh results/my-run.txt

# GGUF под Magnitude (подкачка экспертов с SSD); сначала запустите `magnitude serve`
MODEL_ID=<id из magnitude models list> NEEDLES="340 1350 4000" \
  scripts/run_magnitude.sh results/my-run.txt

# или напрямую против любого запущенного сервера
python3 bench/bench.py --base-url http://127.0.0.1:8080 --model local needle --entries 5800
```

Размеры иголки: 340 строк около 7.4k токенов, 1350 около 29k, 2900 около 63k, 4000 около 87k, 5800 около 126k, 11700 около 255k.

Тесты: `python3 -m pytest -q`.

## Заметки

- Thinking у Qwen4 в llama.cpp выключается через `enable_thinking: false`; `reasoning_effort: off` конфликтует с настройкой сервера по умолчанию и даёт HTTP 500.
- Модели, которые рассуждают всегда и принимают уровень (Muse Glimmer: `reasoning_effort` low/medium/high/xhigh, по умолчанию xhigh), запускать с `--effort-off low --effort-on xhigh` в bench.py или `EFFORT_OFF=low EFFORT_ON=xhigh` для runner'а; иначе "thinking off" всё равно рассуждает на xhigh.
- Для моделей у границы лимита Metal не ставьте `-ngl 99`, пусть llama.cpp сам подберёт слои.
- Следите за свопом: конфиг, который не влез, может за час записать на SSD сотни гигабайт.

## Лицензия

MIT
