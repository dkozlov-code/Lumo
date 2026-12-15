"""Exercise the bundled app against a loopback Ollama stand-in on a fresh CI runner."""
import json
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

requests = []


class Ollama(BaseHTTPRequestHandler):
    def do_POST(self):
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        requests.append((self.path, data))
        body = json.dumps({"message": {"role": "assistant", "content": "Привет, Мира!"}}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


with HTTPServer(("127.0.0.1", 11434), Ollama) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run(["Lumo.app/Contents/MacOS/lumo", "--lumo-smoke-test"], check=True, timeout=30)
    server.shutdown()

assert len(requests) == 2
for route, data in requests:
    assert route == "/api/chat" and data["model"] == "qwen2.5:0.5b"
    assert data["messages"][0]["role"] == "system"
assert requests[1][1]["messages"][1:] == [
    {"role": "user", "content": "Я Мира"},
    {"role": "assistant", "content": "Привет, Мира!"},
    {"role": "user", "content": "Как меня зовут?"},
]
