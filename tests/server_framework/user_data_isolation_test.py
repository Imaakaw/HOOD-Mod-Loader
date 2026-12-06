"""Exercise Godot user:// selection before autoloads with synthetic projects."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

if sys.platform not in ("linux", "win32"):
    print("SKIP: Godot user directory fixture requires Linux or Windows")
    sys.exit(0)

godot = sys.argv[1]
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    project = root / "project"
    project.mkdir()
    (project / "project.godot").write_text(
        '[application]\nconfig/name="HOOD profile fixture"\n'
        'run/main_scene="res://main.tscn"\n[autoload]\nProbe="*res://probe.gd"\n',
        encoding="utf-8",
    )
    (project / "main.tscn").write_text(
        '[gd_scene format=3]\n[node name="Main" type="Node"]\n', encoding="utf-8"
    )
    (project / "probe.gd").write_text(
        '''extends Node
func _ready():
	var marker := OS.get_environment("HOOD_PROFILE_MARKER")
	var file := FileAccess.open("user://marker.txt", FileAccess.WRITE)
	assert(file != null)
	file.store_string(marker)
	file.close()
	print("DATA_DIR=" + OS.get_user_data_dir())
	get_tree().quit(0)
''',
        encoding="utf-8",
    )
    # Godot's Linux and Windows data path lookups use these environment variables.
    env = {**os.environ, "XDG_DATA_HOME": str(root / "data"), "APPDATA": str(root / "data")}
    cmd = [godot, "--headless", "--path", str(project), "--quit-after", "300"]
    dirs = []
    for name in ["personal", "server_a", "server_b"]:
        (project / "override.cfg").write_text(
            '[application]\nconfig/use_custom_user_dir=true\n'
            'config/custom_user_dir_name="hood_fixture_' + name + '"\n',
            encoding="utf-8",
        )
        result = subprocess.run(
            cmd, env={**env, "HOOD_PROFILE_MARKER": name}, text=True, capture_output=True, timeout=15
        )
        if result.returncode != 0 or "SCRIPT ERROR" in result.stderr or "DATA_DIR=" not in result.stdout:
            raise AssertionError(result.stdout + result.stderr)
        actual = Path(result.stdout.split("DATA_DIR=", 1)[1].splitlines()[0]).resolve()
        assert actual == (root / "data" / ("hood_fixture_" + name)).resolve(), actual
        dirs.append(actual)
    assert len(set(dirs)) == 3
    for folder, marker in zip(dirs, ["personal", "server_a", "server_b"]):
        assert (folder / "marker.txt").read_text(encoding="utf-8") == marker
    print("PASS: Godot selects separate user directories before autoloads")
