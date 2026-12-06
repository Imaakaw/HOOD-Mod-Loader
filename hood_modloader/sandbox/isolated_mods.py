"""Build a Windows Sandbox session from a verified HOOD mod generation."""

import argparse
import hashlib
import json
import ipaddress
from pathlib import Path
import re
import shutil
import subprocess
import os
import stat
import tempfile
import xml.etree.ElementTree as ET


TOOL_DIR = Path(__file__).absolute().parent
LOADER = TOOL_DIR.parent
OVERRIDE = '[autoload_prepend]\nHoodModLoader="*res://hood_modloader/mod_loader.gd"\n\n[autoload]\nHoodModLoaderLate="*res://hood_modloader/late.gd"\n'
MAX_JOIN_BYTES = 65536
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
    with manifest.open("rb") as handle:
        data = handle.read(8193)
    if len(data) > 8192:
        raise ValueError("Generation manifest is too large")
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
    return record.get("server_id")


def read_join(path, server_id):
    if checked(path).st_size > MAX_JOIN_BYTES:
        raise ValueError("Join request is too large")
    with path.open("rb") as handle:
        raw = handle.read(MAX_JOIN_BYTES + 1)
    if len(raw) > MAX_JOIN_BYTES:
        raise ValueError("Join request is too large")
    row = json.loads(raw)
    if not isinstance(row, dict) or not isinstance(server_id, str) or row.get("server_id") != server_id:
        raise ValueError("Join request is for a different server")
    address = row.get("address")
    if not isinstance(address, str):
        raise ValueError("Missing server IP address")
    ip = ipaddress.ip_address(address)
    if ip.is_loopback or ip.is_unspecified or ip.is_multicast or "%" in address:
        raise ValueError("Server address is not reachable as a Sandbox destination")
    if ip.version == 6 and ip.ipv4_mapped and (
        ip.ipv4_mapped.is_loopback or ip.ipv4_mapped.is_unspecified or ip.ipv4_mapped.is_multicast
    ):
        raise ValueError("Server address is not reachable as a Sandbox destination")
    port = row.get("port")
    if type(port) is not int or not 1 <= port <= 65535:
        raise ValueError("Invalid server port")
    return raw


def build(generation, output, *, network=False, automate=False, join_request=None):
    if automate and not network:
        raise ValueError("Automatic startup requires network access for Steam")
    if join_request is not None and not automate:
        raise ValueError("A join request requires automatic startup")
    generation = generation.absolute()
    output = output.absolute()
    check_tree_path(generation)
    check_tree_path(output)
    check_tree_path(LOADER)
    loader_path = LOADER.resolve()
    if output.resolve() == loader_path or loader_path in output.resolve().parents:
        raise ValueError("Output directory must be outside the loader directory")
    # A unique directory prevents old or unrelated files from being shared.
    session = Path(tempfile.mkdtemp(prefix="hood-sandbox-", dir=output))
    try:
        payload = session / "input"
        payload.mkdir()
        server_id = stage_mods(generation, payload / "mods")
        if join_request is not None:
            (payload / "join.json").write_bytes(read_join(join_request, server_id))
        copy_loader(LOADER, payload / "hood_modloader")
        # The personal installation can have other autoloads in override.cfg.
        (payload / "override.cfg").write_text(OVERRIDE, encoding="utf-8")
        for file, name in [("install_isolated_mods.ps1", "Install-HoodMods.ps1"),
                           ("start_hood_sandbox.ps1", "Start-HoodSandbox.ps1")]:
            checked(TOOL_DIR / file)
            shutil.copyfile(TOOL_DIR / file, payload / name)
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
    subprocess.Popen([str(sandbox), str(config_path)], close_fds=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation", type=Path, help="Folder containing manifest.json and verified mods")
    parser.add_argument("--output", type=Path, default=Path.cwd(), help="Existing local output directory")
    parser.add_argument("--network", action="store_true", help="Enable guest networking for Steam and multiplayer")
    parser.add_argument("--automate", action="store_true", help="Start the guest setup helper automatically")
    parser.add_argument("--launch", action="store_true", help="Start Windows Sandbox after creating the session")
    parser.add_argument("--join-request", type=Path, help="One-time server destination for the guest")
    args = parser.parse_args()
    try:
        config_path = build(args.generation, args.output, network=args.network, automate=args.automate,
                            join_request=args.join_request)
        if args.launch:
            try:
                launch(config_path)
            except (OSError, ValueError):
                shutil.rmtree(config_path.parent)
                raise
        print(config_path)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Could not build HOOD Sandbox session: {error}\n")


if __name__ == "__main__":
    main()
