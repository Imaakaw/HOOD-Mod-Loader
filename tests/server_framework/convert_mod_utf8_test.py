"""Check real conversion without changing the source or accepting broken UTF-16."""
from pathlib import Path
import subprocess
import sys
import tempfile

repo = Path(__file__).resolve().parents[2]
tool = repo / "tools" / "convert_mod_utf8.py"

with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    source = root / "original"
    source.mkdir()
    (source / "lang").mkdir()
    original_script = 'extends SceneTree\nfunc _initialize():\n\tprint("MOD_OK canción 😀")\n\tquit()\n'.encode("utf-16")
    original_json = b"\xfe\xff" + '{"id":"mod-ñ"}'.encode("utf-16-be")
    (source / "main.gd").write_bytes(original_script)
    (source / "mod.json").write_bytes(original_json)
    (source / "lang" / "es.json").write_bytes('{"hola":"sí"}'.encode())
    asset = b"\xff\xfe\x00\x00\x01\x02"
    (source / "image.png").write_bytes(asset)

    destination = root / "converted"
    result = subprocess.run([sys.executable, str(tool), str(source), str(destination)], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    assert (destination / "main.gd").read_text(encoding="utf-8") == original_script.decode("utf-16")
    assert (destination / "mod.json").read_text(encoding="utf-8") == original_json.decode("utf-16")
    assert (destination / "lang" / "es.json").read_bytes() == (source / "lang" / "es.json").read_bytes()
    assert (destination / "image.png").read_bytes() == asset
    assert (source / "main.gd").read_bytes() == original_script
    assert (source / "mod.json").read_bytes() == original_json
    if len(sys.argv) > 1:
        (destination / "project.godot").write_text('config_version=5\n', encoding="utf-8")
        run = subprocess.run([sys.argv[1], "--headless", "--path", str(destination), "--script", "res://main.gd"],
                             capture_output=True, text=True, timeout=20)
        assert run.returncode == 0 and "MOD_OK canción 😀" in run.stdout, run.stderr
    assert subprocess.run([sys.executable, str(tool), str(source), str(destination)], capture_output=True).returncode != 0
    assert subprocess.run([sys.executable, str(tool), str(source), str(source / "nested")], capture_output=True).returncode != 0
    (source / "bad.gd").write_bytes(b"\xff\xfe\x00\xd8")
    bad = root / "broken"
    assert subprocess.run([sys.executable, str(tool), str(source), str(bad)], capture_output=True).returncode != 0
    assert not bad.exists()
    (source / "bad.gd").unlink()
    (source / "bad.gd").write_bytes("UTF-32".encode("utf-32"))
    assert subprocess.run([sys.executable, str(tool), str(source), str(bad)], capture_output=True).returncode != 0
    assert not bad.exists()
    (source / "bad.gd").unlink()
    (source / "link").symlink_to(source / "main.gd")
    assert subprocess.run([sys.executable, str(tool), str(source), str(bad)], capture_output=True).returncode != 0
    assert not bad.exists()
print("PASS: UTF-16 mod conversion preserves originals and rejects invalid files")
