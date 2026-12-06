"""Run the real Godot HTTPRequest against a temporary local server."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        body = {"/logo": b"test-logo", "/song": b"test-song", "/large": b"\0" * (4 * 1024 * 1024 + 1)}.get(self.path)
        if body is None:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass
    def log_message(self, *_args):
        pass

server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
try:
    with tempfile.TemporaryDirectory() as temp:
        env = dict(os.environ, HOOD_SPLASH_TEST_PORT=str(server.server_port), XDG_DATA_HOME=temp)
        run = subprocess.run([sys.argv[1], "--headless", "--path", sys.argv[2], "--script",
                              "res://splash_assets_test.gd", "--quit-after", "1800"],
                             env=env, capture_output=True, text=True, timeout=30)
        print(run.stdout, end="")
        if run.stderr:
            print(run.stderr, end="", file=sys.stderr)
        assert run.returncode == 0 and "PASS: splash downloads" in run.stdout
        assert "SCRIPT ERROR" not in run.stdout + run.stderr
        assert "ERROR:" not in run.stdout + run.stderr
finally:
    server.shutdown()
    server.server_close()
    thread.join()
