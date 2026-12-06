"""Repository entry point for the Windows Sandbox launcher shipped with the loader."""
from pathlib import Path
import runpy

if __name__ == "__main__":
    runpy.run_path(
        str(Path(__file__).resolve().parents[1] / "hood_modloader/sandbox/isolated_mods.py"),
        run_name="__main__",
    )
