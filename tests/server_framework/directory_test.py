"""Start the real directory with an isolated package root and run the Godot client."""
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import threading
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
from zipfile import ZipFile

repo, project, godot = sys.argv[1:]
project = Path(project)
directory = Path(repo) / "hood server/server_directory/server.js"
share_root = project / "shared"
published = share_root / "published/mods/shared"
published.mkdir(parents=True)
(share_root / "empty/mods/shared").mkdir(parents=True)
zip_path = published / "test-mod.zip"
with ZipFile(zip_path, "w") as archive:
    archive.writestr("mod.json", '{"id":"download-smoke-test"}')
archive_bytes = zip_path.read_bytes()
digest = hashlib.sha256(archive_bytes).hexdigest()
other = published / "local-config.txt"
other.write_text("outside ZIP allowlist")
(published / "symlink.zip").symlink_to(other)
for server_id, filename in [("oversized", "large.zip"), ("bad-name", "mod (1).zip"), ("bad-zip", "broken.zip")]:
    folder = share_root / server_id / "mods/shared"
    folder.mkdir(parents=True)
    if server_id == "oversized":
        with (folder / filename).open("wb") as file:
            file.truncate(16 * 1024 * 1024 + 1)
    elif server_id == "bad-name":
        (folder / filename).write_bytes(archive_bytes)
    else:
        (folder / filename).write_bytes(b"not a ZIP")
with socket.socket() as listener:
    listener.bind(("127.0.0.1", 0))
    port = listener.getsockname()[1]
base = f"http://127.0.0.1:{port}"


class CorruptDirectory(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/api/servers":
            body = json.dumps({"servers": [
                {"id": "hood", "game_id": "hood"},
                {"id": "old-hood"},
                {"id": "other", "game_id": "another-game"},
                {"id": "malformed", "game_id": []},
                "invalid row",
            ]}).encode()
        elif self.path.endswith("/mods"):
            body = json.dumps({
                "schema_version": 1,
                "packages": [{"sha256": digest, "size": len(archive_bytes)}],
            }).encode()
        else:
            body = bytes([archive_bytes[0] ^ 1]) + archive_bytes[1:]
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


def get(path):
    with urlopen(base + path, timeout=2) as response:
        return response.read()


def heartbeat(server_id, shared_mods, *, status=200, **metadata):
    request = Request(
        base + "/api/heartbeat",
        data=json.dumps({
            "id": server_id, "port": 27015, "max_players": 8, "shared_mods": shared_mods,
            **metadata,
        }).encode(),
        headers={"Authorization": "Bearer directory-test-only", "Content-Type": "application/json"},
    )
    try:
        with urlopen(request, timeout=2) as response:
            assert response.status == status
    except HTTPError as error:
        assert error.code == status


def expect_status(path, status):
    try:
        get(path)
    except HTTPError as error:
        assert error.code == status, error
    else:
        raise AssertionError(f"Expected HTTP {status} at {path}")


def expect_code(path, expected):
    try:
        get(path)
    except HTTPError as error:
        assert error.code == 503
        assert json.load(error)["code"] == expected
    else:
        raise AssertionError(f"Expected a ZIP validation error at {path}")


env = {
    **os.environ, "HOST": "127.0.0.1", "PORT": str(port),
    "SHARED_MODS_ROOT": str(share_root), "DIRECTORY_TOKEN": "directory-test-only", "TRUST_PROXY": "0",
}
with subprocess.Popen(["node", str(directory)], env=env) as server:
    try:
        for _ in range(100):
            try:
                get("/health")
                break
            except URLError:
                if server.poll() is not None:
                    raise
                time.sleep(0.03)
        else:
            raise RuntimeError("Directory did not become ready")
        requirements = {"protocol": 1, "mods": {
            "download-smoke-test": {"version": "1", "hash": "1234567890abcdef", "mp": "required"}
        }}
        heartbeat("published", True, game_id="hood", mod_requirements=requirements, mode="RP", name="My RP Server")
        heartbeat("empty", True, game_id="hood", mod_requirements=requirements, mode="pVp")
        heartbeat("legacy", False)
        for server_id in ["oversized", "bad-name", "bad-zip"]:
            heartbeat(server_id, True, game_id="hood")
        heartbeat("bad-name", True, game_id="hood", mode={"invalid": "RP"})
        heartbeat("oversized", True, game_id="hood", mode="invented")
        heartbeat("foreign", False, status=400, game_id="another-game")
        rows = json.loads(get("/api/servers"))["servers"]
        assert {row["id"]: row["game_id"] for row in rows} == {
            "published": "hood", "empty": "hood", "legacy": "hood", "oversized": "hood", "bad-name": "hood", "bad-zip": "hood"
        }
        indexed = {row["id"]: row for row in rows}
        assert indexed["published"]["mode"] == "RP"
        assert indexed["empty"]["mode"] == "PVP"
        assert all("mode" not in indexed[key] for key in ["legacy", "bad-name", "oversized"])
        assert next(row for row in rows if row["id"] == "published")["mod_requirements"] == requirements
        assert "mod_requirements" not in next(row for row in rows if row["id"] == "legacy")
        expect_code("/api/servers/oversized/mods", "ARCHIVE_TOO_LARGE")
        expect_code("/api/servers/bad-name/mods", "INVALID_NAME")
        expect_code("/api/servers/bad-zip/mods", "INVALID_ZIP")
        expect_status("/api/servers/legacy/mods", 404)
        expect_status("/api/servers/unlisted/mods", 404)
        manifest = json.loads(get("/api/servers/published/mods"))
        assert manifest["packages"] == [{"name": "test-mod.zip", "size": len(archive_bytes), "sha256": digest}]
        route = "/api/servers/published/mods/" + digest
        assert get(route) == archive_bytes
        zip_path.write_bytes(archive_bytes[:-1] + bytes([archive_bytes[-1] ^ 1]))
        expect_status(route, 503)
        zip_path.write_bytes(archive_bytes)
        with ThreadingHTTPServer(("127.0.0.1", 0), CorruptDirectory) as corrupt:
            thread = threading.Thread(target=corrupt.serve_forever, daemon=True)
            thread.start()
            try:
                godot_env = {
                    **os.environ, "HOOD_TEST_DIRECTORY": base, "HOOD_TEST_ARCHIVE_HASH": digest,
                    "HOOD_TEST_BAD_DIRECTORY": f"http://127.0.0.1:{corrupt.server_port}",
                    "XDG_DATA_HOME": str(project / "client-data"),
                }
                result = subprocess.run(
                    [godot, "--headless", "--path", str(project), "--script", "res://shared_mods_test.gd",
                     "--quit-after", "1800"],
                    env=godot_env, text=True, capture_output=True, timeout=35,
                )
                print(result.stdout + result.stderr, end="")
                assert result.returncode == 0 and "ERROR:" not in result.stderr
                assert "PASS: dedicated launch and quest catalog" in result.stdout
            finally:
                corrupt.shutdown()
        # Real HTTP registration accepts every documented mode and canonicalizes it.
        for label, expected in [("rp", "RP"), ("PvP", "PVP"), ("Survival", "SURVIVAL"),
                                ("PvE", "PVE"), ("Sandbox", "SANDBOX"), ("Custom", "CUSTOM")]:
            heartbeat("legacy", False, mode=label)
            row = next(row for row in json.loads(get("/api/servers"))["servers"] if row["id"] == "legacy")
            assert row["mode"] == expected
    finally:
        server.terminate()

# The local demo serves the server's actual shared folder without a copied publication tree.
local_env = {**env, "HOOD_LOCAL_SHARED_MODS_DIR": str(published)}
with subprocess.Popen(["node", str(directory)], env=local_env) as server:
    try:
        for _ in range(100):
            try:
                get("/health")
                break
            except URLError:
                if server.poll() is not None:
                    raise
                time.sleep(0.03)
        else:
            raise RuntimeError("Local directory did not become ready")
        heartbeat("local-demo", True, game_id="hood")
        manifest = json.loads(get("/api/servers/local-demo/mods"))
        assert manifest["packages"][0]["sha256"] == digest
        assert get("/api/servers/local-demo/mods/" + digest) == archive_bytes
        expect_status("/api/servers/unlisted/mods", 404)
    finally:
        server.terminate()
        server.wait(timeout=5)

bad_env = {**local_env, "HOST": "0.0.0.0"}
assert subprocess.run(["node", str(directory)], env=bad_env, capture_output=True, timeout=5).returncode != 0
