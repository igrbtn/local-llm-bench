import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "bench"))
import bench  # noqa: E402


def test_scoring_normalizes_markup_and_case():
    assert bench.is_correct("**10.20.10.127**", ["10.20.10.127"])
    assert bench.is_correct("Суббота", ["суббот"])
    assert bench.is_correct("1 048 576", ["1048576"])
    assert not bench.is_correct("10.20.10.63", ["10.20.10.127"])


def test_needle_is_unique_and_in_the_middle():
    prompt, server = bench.needle_prompt(500)
    assert server == "srv-0250"
    assert prompt.count(bench.NEEDLE_KEY) == 1
    pos = prompt.index(bench.NEEDLE_KEY) / len(prompt)
    assert 0.4 < pos < 0.6


class _FakeServer(BaseHTTPRequestHandler):
    bodies = []

    def do_POST(self):
        _FakeServer.bodies.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        for piece in ["У сервера srv-0250 ", "ключ ZEBRA-42."]:
            self.wfile.write(b"data: " + json.dumps({"choices": [{"delta": {"content": piece}}]}).encode() + b"\n\n")
        usage = {"choices": [], "usage": {"prompt_tokens": 100, "completion_tokens": 2}}
        self.wfile.write(b"data: " + json.dumps(usage).encode() + b"\n\ndata: [DONE]\n\n")

    def log_message(self, *args):
        pass


def test_needle_end_to_end_against_fake_server(capsys):
    srv = HTTPServer(("127.0.0.1", 0), _FakeServer)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        bench.main(["--base-url", "http://127.0.0.1:%d" % srv.server_port, "needle", "--entries", "500"])
    finally:
        srv.shutdown()
    out = capsys.readouterr().out
    assert "NEEDLE 500 entries: OK" in out
    assert "prompt 100 tok" in out


def test_effort_off_is_sent_as_reasoning_effort():
    _FakeServer.bodies.clear()
    srv = HTTPServer(("127.0.0.1", 0), _FakeServer)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        bench.main(["--base-url", "http://127.0.0.1:%d" % srv.server_port, "--effort-off", "low",
                    "needle", "--entries", "50"])
        bench.main(["--base-url", "http://127.0.0.1:%d" % srv.server_port, "needle", "--entries", "50"])
    finally:
        srv.shutdown()
    with_effort, without = _FakeServer.bodies
    assert with_effort["chat_template_kwargs"] == {"enable_thinking": False, "reasoning_effort": "low"}
    assert with_effort["max_tokens"] > 60
    assert without["chat_template_kwargs"] == {"enable_thinking": False}
    assert without["max_tokens"] == 60
