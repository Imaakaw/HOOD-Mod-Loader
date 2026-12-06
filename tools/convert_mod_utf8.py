#!/usr/bin/env python3
"""Create a separate copy of an unpacked mod with BOM-marked UTF-16 text as UTF-8."""

import argparse
import os
from pathlib import Path
import shutil
import sys
import tempfile

TEXT_EXTENSIONS = {
    ".gd", ".json", ".cfg", ".tscn", ".tres", ".gdshader", ".gdshaderinc",
    ".shader", ".txt", ".md", ".csv", ".xml",
}


def convert(source: Path, destination: Path) -> list[str]:
    if source.is_symlink() or destination.is_symlink():
        raise ValueError("El origen y el destino no pueden ser enlaces.")
    source = source.resolve(strict=True)
    destination = destination.resolve()
    if not source.is_dir():
        raise ValueError("La carpeta de origen no existe.")
    if destination.exists() or destination.is_relative_to(source) or source.is_relative_to(destination):
        raise ValueError("El destino debe ser una carpeta nueva fuera del origen.")
    if not destination.parent.is_dir():
        raise ValueError("La carpeta que contiene el destino no existe.")
    converted = []
    # Build the complete copy before publishing it. A failed decode leaves no partial destination.
    with tempfile.TemporaryDirectory(prefix=".hood-utf8-", dir=destination.parent) as temp:
        staging = Path(temp) / "mod"
        staging.mkdir()
        def fail_walk(error: OSError) -> None:
            raise error

        for current_name, dirs, files in os.walk(source, followlinks=False, onerror=fail_walk):
            current = Path(current_name)
            relative = current.relative_to(source)
            for name in dirs:
                entry = current / name
                if entry.is_symlink():
                    raise ValueError(f"No se admiten enlaces: {entry}")
                (staging / relative / name).mkdir()
            for name in files:
                entry = current / name
                if entry.is_symlink() or not entry.is_file():
                    raise ValueError(f"No se admite este archivo: {entry}")
                output = staging / relative / name
                if entry.suffix.lower() in TEXT_EXTENSIONS:
                    data = entry.read_bytes()
                    if data.startswith((b"\xff\xfe\x00\x00", b"\x00\x00\xfe\xff")):
                        raise ValueError(f"UTF-32 no es compatible: {entry}")
                    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
                        try:
                            text = data.decode("utf-16", errors="strict")
                        except UnicodeError as exc:
                            raise ValueError(f"UTF-16 inválido: {entry}") from exc
                        output.write_bytes(text.encode("utf-8"))
                        shutil.copystat(entry, output)
                        converted.append(str(relative / name))
                        continue
                shutil.copy2(entry, output)
        if destination.exists() or destination.is_symlink():
            raise ValueError("El destino ya existe.")
        staging.rename(destination)
    return converted


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("origen", type=Path, help="carpeta del mod descomprimido")
    parser.add_argument("destino", type=Path, help="ruta nueva para la copia corregida")
    args = parser.parse_args()
    try:
        changed = convert(args.origen, args.destino)
    except (OSError, ValueError) as exc:
        print(f"No se creó la copia: {exc}", file=sys.stderr)
        return 1
    for name in changed:
        print(f"Convertido: {name}")
    print(f"Copia creada: {args.destino} ({len(changed)} archivo(s) convertidos)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
