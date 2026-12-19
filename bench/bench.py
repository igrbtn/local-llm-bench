"""Benchmark a local LLM over any OpenAI-compatible endpoint (llama.cpp, oMLX, LM Studio, Ollama).

Subcommands:
  speed                      generation speed and time to first token on a short answer
  quality --thinking off|on  16 questions with one correct answer, scored automatically
  needle --entries N         needle-in-a-haystack: one key hidden in the middle of N filler lines
"""
import argparse
import json
import re
import sys
import time
import urllib.request

__version__ = "0.3.0"

# (question, accepted answers). Questions are in Russian on purpose: the author's working language.
QUESTIONS = [
    ("Сколько будет 17*23+19?", ["410"]),
    ("Сколько будет 2 в степени 20?", ["1048576", "1 048 576", "1,048,576"]),
    ("Сколько usable хостов в подсети /27?", ["30"]),
    ("Какой broadcast-адрес у хоста 10.20.10.70/26?", ["10.20.10.127"]),
    ("Какой TCP-порт у LDAPS?", ["636"]),
    ("Какой порт у Kerberos?", ["88"]),
    ("Сколько бит занимает VLAN ID в 802.1Q?", ["12"]),
    ("Сколько полезной ёмкости в TB даст RAID 6 из 8 дисков по 4 TB?", ["24"]),
    ("Сколько будет 0x1F4 в десятичной системе?", ["500"]),
    ("Что вернёт Python: len(set('mississippi'))?", ["4"]),
    ("Сколько букв r в строке 'strawberry raspberry'?", ["6"]),
    ("Поезд отправляется в 14:35 и идёт 2 ч 50 мин. Во сколько прибытие (ЧЧ:ММ)?", ["17:25"]),
    ("Какой день недели был 5 декабря 2026 года? Ответь по-русски.", ["суббот"]),
    ("Все A являются B, некоторые B являются C. Следует ли, что некоторые A являются C? Ответь да или нет.", ["нет"]),
    ("Как называется веб-консоль управления в H3C CAS: CVM или CVK?", ["cvm"]),
    ("Столица Узбекистана?", ["ташкент"]),
]
ANSWER_ONLY = "\nОтветь только итоговым значением, без пояснений."
SPEED_PROMPT = "Кратко: чем H3C CAS отличается от VMware vSphere? 5 пунктов."
NEEDLE_KEY = "ZEBRA-42"


def norm(s):
    return re.sub(r"[\s*`_]", "", s.lower()).replace("ё", "е")


def is_correct(text, answers):
    return any(norm(a) in norm(text) for a in answers)


def needle_prompt(entries):
    """About 21.8 tokens per entry with Qwen tokenizers (500 entries ~ 10.9k tokens)."""
    target = entries // 2
    lines = []
    for i in range(entries):
        name = "srv-%04d" % i
        if i == target:
            name += " (ключ: %s)" % NEEDLE_KEY
        lines.append("Сервер %s стоит в стойке R%02d, юнит %d. " % (name, i % 40, i % 42))
    question = "\n\nУ какого сервера указан ключ и какой он? Ответь одной строкой."
    return "".join(lines) + question, "srv-%04d" % target


# Models without an on/off switch (Muse Glimmer: reasoning_effort low..xhigh, always reasons)
# get an effort level per mode instead; set from --effort-off / --effort-on.
EFFORT = {False: None, True: None}


def chat(base, model, messages, max_tokens, thinking, timeout=7200):
    kwargs = {"enable_thinking": thinking}
    if EFFORT[thinking]:
        kwargs["reasoning_effort"] = EFFORT[thinking]
    body = {"model": model, "messages": messages, "max_tokens": max_tokens, "temperature": 0.2,
            "stream": True, "stream_options": {"include_usage": True},
            "chat_template_kwargs": kwargs}
    req = urllib.request.Request(base.rstrip("/") + "/v1/chat/completions", json.dumps(body).encode(),
                                 {"Content-Type": "application/json"})
    t0 = time.time()
    t_first = None
    text, reasoning, usage, chunks = "", "", {}, 0
    with urllib.request.urlopen(req, timeout=timeout) as r:
        for raw in r:
            line = raw.decode().strip()
            if not line.startswith("data:") or line == "data: [DONE]":
                continue
            d = json.loads(line[5:])
            if d.get("usage"):
                usage = d["usage"]
            for c in d.get("choices", []):
                delta = c.get("delta", {})
                content = delta.get("content") or ""
                thought = delta.get("reasoning_content") or ""
                if (content or thought) and t_first is None:
                    t_first = time.time()
                chunks += bool(content or thought)
                text += content
                reasoning += thought
    t_end = time.time()
    t_first = t_first or t_end
    ptok = usage.get("prompt_tokens", 0)
    ctok = usage.get("completion_tokens", chunks)
    return {"text": text, "reasoning_chars": len(reasoning), "ttft": t_first - t0,
            "prompt_tok": ptok, "gen_tok": ctok,
            "pp_tps": ptok / max(t_first - t0, 1e-6),
            "gen_tps": max(ctok - 1, 0) / max(t_end - t_first, 1e-6)}


def cmd_speed(a):
    r = chat(a.base_url, a.model, [{"role": "user", "content": SPEED_PROMPT}], 2000 if EFFORT[False] else 400, False)
    print("SPEED: gen %d tok %.1f t/s, ttft %.2fs" % (r["gen_tok"], r["gen_tps"], r["ttft"]))


def cmd_quality(a):
    thinking = a.thinking == "on"
    ok = gen = rchars = 0
    t0 = time.time()
    for q, answers in QUESTIONS:
        r = chat(a.base_url, a.model, [{"role": "user", "content": q + ANSWER_ONLY}],
                 6000 if thinking or EFFORT[False] else 200, thinking)
        hit = is_correct(r["text"], answers)
        ok += hit
        gen += r["gen_tok"]
        rchars += r["reasoning_chars"]
        print("%s | %s -> %s" % ("OK  " if hit else "FAIL", q[:50], r["text"].strip().replace("\n", " ")[:60]))
    print("QUALITY thinking=%s: %d/%d, total %.0fs, %d gen tokens, %d reasoning chars"
          % (a.thinking, ok, len(QUESTIONS), time.time() - t0, gen, rchars))


def cmd_needle(a):
    prompt, server = needle_prompt(a.entries)
    r = chat(a.base_url, a.model, [{"role": "user", "content": prompt}], 2000 if EFFORT[False] else 60, False)
    hit = server in r["text"] and NEEDLE_KEY in r["text"]
    print("NEEDLE %d entries: %s | prompt %d tok, ttft %.0fs (%.0f t/s) | gen %.1f t/s | %s" % (
        a.entries, "OK" if hit else "FAIL", r["prompt_tok"], r["ttft"], r["pp_tps"], r["gen_tps"],
        r["text"].strip()[:80]))


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--base-url", default="http://127.0.0.1:8080")
    p.add_argument("--model", default="local")
    p.add_argument("--effort-off", help="reasoning_effort sent for thinking=off runs (e.g. low)")
    p.add_argument("--effort-on", help="reasoning_effort sent for thinking=on runs (e.g. xhigh)")
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("speed")
    q = sub.add_parser("quality")
    q.add_argument("--thinking", choices=["off", "on"], default="off")
    n = sub.add_parser("needle")
    n.add_argument("--entries", type=int, required=True)
    a = p.parse_args(argv)
    EFFORT[False], EFFORT[True] = a.effort_off, a.effort_on
    {"speed": cmd_speed, "quality": cmd_quality, "needle": cmd_needle}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
