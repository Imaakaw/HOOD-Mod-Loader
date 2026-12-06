"""Exercise passive sampling against an owned, short-lived process."""

import csv
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading

pwsh = sys.argv[1]
tool = Path(__file__).resolve().parents[2] / "tools" / "measure_game_memory.ps1"
env = dict(os.environ, DOTNET_SYSTEM_GLOBALIZATION_INVARIANT="1")
with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    output = root / "captura con espacios.csv"
    process = subprocess.Popen(
        [sys.executable, "-c", "import time; data=bytearray(12000000); time.sleep(20)"],
    )
    try:
        cmd = [pwsh, "-NoProfile", "-NonInteractive", "-File", str(tool),
               "-ProcessId", str(process.pid), "-OutputPath", str(output),
               "-IntervalSeconds", "1", "-DurationSeconds", "3"]
        result = subprocess.run(cmd, env=env, text=True, capture_output=True, timeout=12)
        assert result.returncode == 0, result.stdout + result.stderr
        with output.open(encoding="utf-8", newline="") as file:
            rows = list(csv.DictReader(file))
        assert len(rows) >= 3, rows
        assert all(int(row["pid"]) == process.pid for row in rows)
        assert [int(row["elapsed_ms"]) for row in rows] == sorted(int(row["elapsed_ms"]) for row in rows)
        assert all(int(row["private_bytes"]) > 0 and int(row["working_set_bytes"]) > 0 for row in rows)
        assert process.poll() is None
        saved = output.read_bytes()
        again = subprocess.run(cmd, env=env, text=True, capture_output=True, timeout=12)
        assert again.returncode != 0
        assert output.read_bytes() == saved
        missing = subprocess.run(
            [pwsh, "-NoProfile", "-NonInteractive", "-File", str(tool),
             "-ProcessId", "2147483647", "-OutputPath", str(root / "missing.csv")],
            env=env, text=True, capture_output=True, timeout=12,
        )
        assert missing.returncode != 0
        assert not (root / "missing.csv").exists()
        short_output = root / "process-exited.csv"
        short = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(1.2)"])
        reaper = threading.Thread(target=short.wait, daemon=True)
        reaper.start()
        try:
            completed = subprocess.run(
                [pwsh, "-NoProfile", "-NonInteractive", "-File", str(tool),
                 "-ProcessId", str(short.pid), "-OutputPath", str(short_output),
                 "-IntervalSeconds", "1", "-DurationSeconds", "5"],
                env=env, text=True, capture_output=True, timeout=10,
            )
            assert completed.returncode == 0, completed.stdout + completed.stderr
            assert "process exited" in completed.stdout.lower()
            with short_output.open(encoding="utf-8", newline="") as file:
                assert len(list(csv.DictReader(file))) >= 1
        finally:
            if short.poll() is None:
                short.terminate()
            reaper.join(timeout=5)
    finally:
        process.terminate()
        process.wait(timeout=5)
print("PASS: passive sampling, timestamps, live process, and no overwrite")
