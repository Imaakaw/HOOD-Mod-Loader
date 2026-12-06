"""Drive the real browser API against the real Godot bridge with native game API stubs."""

import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


def run(repo, project, godot, root):
    for file in ("server_control.js", "HOOD_Server_Panel.html", "HOOD_Server_Admin.html"):
        shutil.copyfile(repo / "hood server" / file, root / file)
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    url = f"http://127.0.0.1:{port}"
    env = {**os.environ, "HOOD_CONTROL_PORT": str(port), "HOOD_WEB_ADMIN_TEST_DIR": str(root),
           "XDG_DATA_HOME": str(root / "godot-data")}
    token = root / "hood_server_control.token"
    processes = [
        subprocess.Popen(["node", str(root / "server_control.js")], env=env),
        subprocess.Popen([godot, "--headless", "--path", project, "--script", "res://web_admin_fixture.gd"],
                         env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True),
    ]

    def request(route, data=None, *, status=200, auth=True, origin=None, raw=False):
        headers = {}
        if auth:
            headers["Authorization"] = "Bearer " + token.read_text().strip()
        if data is not None:
            headers["Content-Type"] = "application/json"
            headers["Origin"] = origin if origin is not None else url
        req = Request(url + route, data=json.dumps(data).encode() if data is not None else None, headers=headers)
        try:
            with urlopen(req, timeout=9) as response:
                assert response.status == status
                return response.read().decode() if raw else json.load(response)
        except HTTPError as error:
            assert error.code == status, error.read()
            return json.load(error)

    try:
        for _ in range(80):
            try:
                if token.is_file() and request("/api/players")["online"]:
                    break
            except URLError:
                pass
            if any(p.poll() is not None for p in processes):
                raise AssertionError("panel or Godot fixture exited")
            time.sleep(.05)
        else:
            raise AssertionError("panel never received the Godot snapshot")

        assert 'href="/admin"' in request("/panel", auth=False, raw=True)
        assert "Administración de jugadores" in request("/admin", auth=False, raw=True)
        request("/api/players", auth=False, status=401)
        live = request("/api/players")
        assert [p["name"] for p in live["players"]] == ["<Test Player>"]
        assert live["bans"] == ["192.0.2.55"]
        row = {**live["players"][0], "session": live["session"]}
        endpoint = "/api/admin/action"
        request(endpoint, {**row, "action": "kick"}, status=403, origin="https://example.invalid")
        request(endpoint, {**row, "action": "kick"}, status=401, auth=False)
        request(endpoint, {**row, "action": "give_money"}, status=400)
        request(endpoint, {**row, "action": "give_item", "item": "test_item", "count": 101}, status=400)
        request(endpoint, {**row, "action": "kick", "key": "0" * 32}, status=409)
        request(endpoint, {**row, "action": "kick", "session": "0" * 32}, status=409)
        request(endpoint, {**row, "action": "give_item", "item": "missing", "count": 3}, status=409)
        assert "2 de 3" in request(endpoint, {**row, "action": "give_item", "item": "test_item", "count": 3})["message"]
        request(endpoint, {**row, "action": "kick"})
        request(endpoint, {**row, "action": "ban"})
        bans = root / "hood_admin.bans.json"
        assert set(json.loads(bans.read_text())["addresses"]) == {"192.0.2.55", "127.0.0.1"}
        request(endpoint, {"session": live["session"], "action": "unban", "address": "192.0.2.55"})
        request(endpoint, {"session": live["session"], "action": "unban", "address": "127.0.0.1"})
        assert json.loads(bans.read_text()) == {"addresses": []}
        assert not (root / "hood_admin.request.json").exists()
    finally:
        for p in processes:
            if p.poll() is None:
                p.terminate()
        for p in processes:
            output, _ = p.communicate(timeout=5)
            assert not output or "ERROR:" not in output, output


with tempfile.TemporaryDirectory() as temp:
    run(Path(sys.argv[1]), sys.argv[2], sys.argv[3], Path(temp))
print("PASS: live web panel navigation, authorization, validated actions and Godot results")
