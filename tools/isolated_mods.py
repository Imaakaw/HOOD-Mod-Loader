"""Build a Windows Sandbox session from a verified HOOD mod generation."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import os
import stat
import tempfile
import xml.etree.ElementTree as ET


REPO = Path(__file__).resolve().parent.parent
GUEST_INPUT = r"C:\HoodInput"
MAX_ZIP = 16 * 1024 * 1024
MAX_TOTAL = 4 * MAX_ZIP


def checked(path, *, directory=False):
    info = path.lstat()
    kind = stat.S_ISDIR if directory else stat.S_ISREG
    if not kind(info.st_mode) or getattr(info, "st_file_attributes", 0) & 0x400:
        raise ValueError(f"Expected an ordinary {'directory' if directory else 'file'}: {path}")
    return info


def check_tree_path(path):
    for part in (*reversed(path.parents), path):
        checked(part, directory=True)


def copy_loader(source, destination):
    checked(source, directory=True)
    destination.mkdir()
    for entry in source.iterdir():
        if stat.S_ISDIR(entry.lstat().st_mode):
            copy_loader(entry, destination / entry.name)
        else:
            checked(entry)
            shutil.copyfile(entry, destination / entry.name)


def stage_mods(source, destination):
    manifest = source / "manifest.json"
    if checked(manifest).st_size > 8192:
        raise ValueError("Generation manifest is too large")
    data = manifest.read_bytes()
    if hashlib.sha256(data).hexdigest() != source.name:
        raise ValueError("Generation manifest does not match its SHA-256")
    record = json.loads(data)
    if not isinstance(record, dict) or record.get("schema_version") != 1:
        raise ValueError("Unsupported generation manifest")
    packages = record.get("packages")
    if not isinstance(packages, list) or not 1 <= len(packages) <= 16:
        raise ValueError("Invalid package count")
    source_mods = source / "mods"
    checked(source_mods, directory=True)
    destination.mkdir()
    total = 0
    names = set()
    for row in packages:
        if not isinstance(row, dict):
            raise ValueError("Invalid mod entry")
        digest, size = row.get("sha256"), row.get("size")
        if not isinstance(digest, str) or not re.fullmatch("[0-9a-f]{64}", digest):
            raise ValueError("Invalid mod SHA-256")
        if type(size) is not int or not 1 <= size <= MAX_ZIP:
            raise ValueError("Invalid mod ZIP size")
        name = digest + ".zip"
        total += size
        if total > MAX_TOTAL or name in names:
            raise ValueError("Package list exceeds limits or includes duplicates")
        names.add(name)
        archive = source_mods / name
        if checked(archive).st_size != size:
            raise ValueError(f"Mod ZIP size changed: {name}")
        with archive.open("rb") as handle:
            payload = handle.read(size + 1)
        if len(payload) != size or hashlib.sha256(payload).hexdigest() != digest:
            raise ValueError(f"Mod ZIP contents changed: {name}")
        (destination / name).write_bytes(payload)
    if {file.name for file in source_mods.iterdir()} != names:
        raise ValueError("Unexpected files in the generation")


def build(generation, output, *, network=False, automate=False):
    if automate and not network:
        raise ValueError("Automatic startup requires network access for Steam")
    generation = generation.absolute()
    output = output.absolute()
    check_tree_path(generation)
    check_tree_path(output)
    # A unique directory prevents old or unrelated files from being shared.
    session = Path(tempfile.mkdtemp(prefix="hood-sandbox-", dir=output))
    try:
        payload = session / "input"
        payload.mkdir()
        stage_mods(generation, payload / "mods")
        copy_loader(REPO / "hood_modloader", payload / "hood_modloader")
        for file, name in [(REPO / "override.cfg", "override.cfg"),
                           (REPO / "tools/install_isolated_mods.ps1", "Install-HoodMods.ps1"),
                           (REPO / "tools/start_hood_sandbox.ps1", "Start-HoodSandbox.ps1")]:
            checked(file)
            shutil.copyfile(file, payload / name)
        config = ET.Element("Configuration")
        for label in ("ClipboardRedirection", "PrinterRedirection", "AudioInput", "VideoInput"):
            ET.SubElement(config, label).text = "Disable"
        ET.SubElement(config, "Networking").text = "Enable" if network else "Disable"
        mapping = ET.SubElement(ET.SubElement(config, "MappedFolders"), "MappedFolder")
        ET.SubElement(mapping, "HostFolder").text = str(payload)
        ET.SubElement(mapping, "SandboxFolder").text = GUEST_INPUT
        ET.SubElement(mapping, "ReadOnly").text = "true"
        if automate:
            command = ET.SubElement(config, "LogonCommand")
            ET.SubElement(command, "Command").text = (
                r"powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\HoodInput\Start-HoodSandbox.ps1"
            )
        config_path = session / "HOOD.wsb"
        ET.ElementTree(config).write(config_path, encoding="utf-8", xml_declaration=True)
        return config_path
    except BaseException:
        shutil.rmtree(session)
        raise


def _on_windows():
    return os.name == "nt"


def launch(config_path):
    if not _on_windows():
        raise ValueError("Windows Sandbox can only be launched on Windows")
    windows_dir = os.environ.get("SystemRoot")
    if not windows_dir:
        raise ValueError("Windows installation directory is unavailable")
    sandbox = Path(windows_dir) / "System32" / "WindowsSandbox.exe"
    checked(sandbox)
    subprocess.Popen([str(sandbox), str(config_path)], close_fds=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation", type=Path, help="Folder containing manifest.json and verified mods")
    parser.add_argument("--output", type=Path, default=Path.cwd(), help="Existing local output directory")
    parser.add_argument("--network", action="store_true", help="Enable guest networking for Steam and multiplayer")
    parser.add_argument("--automate", action="store_true", help="Start the guest setup helper automatically")
    parser.add_argument("--launch", action="store_true", help="Start Windows Sandbox after creating the session")
    args = parser.parse_args()
    try:
        config_path = build(args.generation, args.output, network=args.network, automate=args.automate)
        if args.launch:
            launch(config_path)
        print(config_path)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Could not build HOOD Sandbox session: {error}\n")


if __name__ == "__main__":
    main()
