"""Test the host bundle builder without running Windows Sandbox or game code."""

import hashlib
import io
import json
from pathlib import Path
import subprocess
import shutil
import sys
import tempfile
import unittest
import importlib.util
from unittest import mock
import xml.etree.ElementTree as ET
from zipfile import ZipFile

REPO = Path(__file__).resolve().parents[2]
TOOL = REPO / "tools/isolated_mods.py"
INSTALLED_TOOL = REPO / "hood_modloader/sandbox/isolated_mods.py"


class IsolatedModsTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.output = self.root / "output & spaces"
        self.output.mkdir()
        personal = self.root / "personal"
        personal.mkdir()
        self.sentinel = personal / "save.txt"
        self.sentinel.write_text("my save")
        blob = io.BytesIO()
        with ZipFile(blob, "w") as archive:
            archive.writestr("mod.json", '{"id":"test"}')
        self.zip = blob.getvalue()
        sha = hashlib.sha256(self.zip).hexdigest()
        manifest = json.dumps({"schema_version": 1, "server_id": "test-server", "packages": [{"sha256": sha, "size": len(self.zip)}]}).encode()
        self.generation = self.root / hashlib.sha256(manifest).hexdigest()
        (self.generation / "mods").mkdir(parents=True)
        (self.generation / "manifest.json").write_bytes(manifest)
        self.archive = self.generation / "mods" / (sha + ".zip")
        self.archive.write_bytes(self.zip)

    def build(self, *args):
        return subprocess.run(
            [sys.executable, str(TOOL), str(self.generation), "--output", str(self.output), *args],
            capture_output=True, text=True, check=False,
        )

    def test_shares_only_the_payload_read_only(self):
        for enabled in (False, True):
            result = self.build(*(["--network"] if enabled else []))
            self.assertEqual(result.returncode, 0, result.stderr)
            config = Path(result.stdout.strip())
            tree = ET.parse(config)
            maps = tree.findall("./MappedFolders/MappedFolder")
            self.assertEqual(len(maps), 1)
            payload = config.parent / "input"
            self.assertEqual(maps[0].findtext("HostFolder"), str(payload))
            self.assertEqual(maps[0].findtext("SandboxFolder"), r"C:\HoodInput")
            self.assertEqual(maps[0].findtext("ReadOnly"), "true")
            self.assertEqual(tree.findtext("ClipboardRedirection"), "Disable")
            self.assertEqual(tree.findtext("Networking"), "Enable" if enabled else "Disable")
            self.assertIsNone(tree.find("LogonCommand"))
            self.assertEqual({entry.name for entry in payload.iterdir()},
                             {"override.cfg", "hood_modloader", "mods", "Install-HoodMods.ps1", "Start-HoodSandbox.ps1"})
            splash = payload / "hood_modloader" / "splash"
            self.assertTrue((splash / "assets.gd").is_file())
            self.assertTrue((splash / "splash.json").is_file())
            self.assertFalse((splash / "jet_set.mp3").exists())
            self.assertFalse((splash / "logo.png").exists())
            self.assertEqual([file.name for file in (payload / "mods").iterdir()], [self.archive.name])
            self.assertEqual((payload / "mods" / self.archive.name).read_bytes(), self.zip)
            self.assertEqual(self.sentinel.read_text(), "my save")

    def test_automation_requires_network_and_sets_fixed_startup_command(self):
        bad = self.build("--automate")
        self.assertNotEqual(bad.returncode, 0)
        self.assertEqual(list(self.output.iterdir()), [])
        result = self.build("--network", "--automate")
        self.assertEqual(result.returncode, 0, result.stderr)
        config = Path(result.stdout.strip())
        tree = ET.parse(config)
        self.assertEqual(tree.findtext("./LogonCommand/Command"),
                         r"powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\HoodInput\Start-HoodSandbox.ps1")
        self.assertEqual(len(tree.findall("./MappedFolders/MappedFolder")), 1)
        self.assertEqual(self.sentinel.read_text(), "my save")

    def test_installed_tool_creates_ticket_for_selected_server_only(self):
        install = self.root / "Steam library" / "HOOD"
        install.mkdir(parents=True)
        shutil.copytree(REPO / "hood_modloader", install / "hood_modloader")
        (install / "override.cfg").write_text("personal autoload")
        request = self.root / "request.json"
        destination = {"server_id": "test-server", "address": "192.0.2.10", "port": 27015,
                       "requirements": {"protocol": 1, "mods": {"required": {
                           "version": "1", "hash": "1234567890abcdef", "mp": "required"}}}}
        request.write_text(json.dumps(destination))
        cmd = [sys.executable, "-I", str(install / "hood_modloader/sandbox/isolated_mods.py"),
               str(self.generation), "--output", str(self.output), "--network", "--automate",
               "--join-request", str(request)]
        result = subprocess.run(cmd, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = Path(result.stdout.strip()).parent / "input"
        self.assertEqual(json.loads((payload / "join.json").read_text()), destination)
        self.assertNotIn("personal autoload", (payload / "override.cfg").read_text())
        original = list(self.output.iterdir())
        for bad_fields, message in [
            ({"server_id": "other-server"}, "different server"),
            ({"address": "127.0.0.1"}, "not reachable"),
            ({"address": "::ffff:127.0.0.1"}, "not reachable"),
            ({"port": 65536}, "Invalid server port"),
        ]:
            request.write_text(json.dumps(destination | bad_fields))
            result = subprocess.run(cmd, capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(message, result.stderr)
            self.assertEqual(list(self.output.iterdir()), original)
        nested = install / "hood_modloader"
        result = subprocess.run(cmd + ["--output", str(nested)], capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("outside the loader", result.stderr)
        self.assertEqual(list(nested.glob("hood-sandbox-*")), [])
        self.assertEqual((install / "override.cfg").read_text(), "personal autoload")

    def test_launch_uses_fixed_executable_without_shell(self):
        sys.dont_write_bytecode = True
        spec = importlib.util.spec_from_file_location("isolated_mods", INSTALLED_TOOL)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        config = self.output / "HOOD.wsb"
        windows = self.root / "Windows"
        executable = windows / "System32" / "WindowsSandbox.exe"
        executable.parent.mkdir(parents=True)
        executable.write_bytes(b"fixture")
        with mock.patch.object(module, "_on_windows", return_value=True), \
             mock.patch.object(module.os, "environ", {"SystemRoot": str(windows)}), \
             mock.patch.object(module.subprocess, "Popen") as start:
            module.launch(config)
            start.assert_called_once_with([str(executable), str(config)], close_fds=True,
                                          stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                          stderr=subprocess.DEVNULL)

    def test_corrupt_archive_leaves_no_output(self):
        self.archive.write_bytes(self.zip[::-1])
        result = self.build()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("contents changed", result.stderr)
        self.assertEqual(list(self.output.iterdir()), [])

    def test_archive_symlink_leaves_no_output(self):
        self.archive.unlink()
        try:
            self.archive.symlink_to(self.sentinel)
        except OSError as error:
            self.skipTest(f"Host cannot create a symlink: {error}")
        result = self.build()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("ordinary file", result.stderr)
        self.assertEqual(list(self.output.iterdir()), [])
        self.assertEqual(self.sentinel.read_text(), "my save")

    def test_manifest_change_leaves_no_output(self):
        with (self.generation / "manifest.json").open("ab") as handle:
            handle.write(b" ")
        result = self.build()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("does not match", result.stderr)
        self.assertEqual(list(self.output.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
