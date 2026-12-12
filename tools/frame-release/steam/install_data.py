"""Import the player's MPQs before the Frame installer replaces any program files."""

import os
from pathlib import Path
import shutil
import struct
import sys
import tempfile


def check_archive(path):
    with path.open("rb") as archive:
        header = archive.read(32)
        size = os.fstat(archive.fileno()).st_size
    if len(header) != 32 or header[:4] != b"MPQ\x1a":
        raise ValueError(f"{path} is missing its MPQ header. Pick the full archive.")
    # The original archives use the version-zero header. A signature can follow the archive.
    header_size, archive_size, version = struct.unpack_from("<IIH", header, 4)
    if version == 0 and not 32 <= header_size <= archive_size <= size:
        raise ValueError(f"{path} is incomplete. Copy the full archive again.")


def resolve_source(path):
    name = path.name.lower()
    if name == "diabdat.mpq":
        # GOG also installs an empty dx/DIABDAT.MPQ under the real game folder.
        if path.parent.name.lower() == "dx" and path.is_file() and path.stat().st_size == 0:
            for filename in ("DIABDAT.MPQ", "diabdat.mpq"):
                real = path.parent.parent / filename
                if real.is_file() and real.stat().st_size:
                    print(f"Using {real} in place of the empty file in dx.")
                    path = real
                    break
    elif name not in ("spawn.mpq", "hellfire.mpq") and not (name.startswith("hf") and name.endswith(".mpq")):
        raise ValueError(f"{path.name} isn't a Diablo game archive.")
    check_archive(path)
    return path


def install(folder, files):
    sources = [resolve_source(path) for path in files]
    primary = folder / "DIABDAT.MPQ"
    if not primary.exists() and (folder / "diabdat.mpq").exists():
        primary = folder / "diabdat.mpq"
    if primary.exists() and not any(p.name.lower() == "diabdat.mpq" for p in sources):
        check_archive(primary)
    folder.mkdir(parents=True, exist_ok=True)
    for source in sources:
        name = source.name.lower()
        target = primary if name == "diabdat.mpq" else folder / name
        if target.exists() and source.samefile(target):
            continue
        print(f"Copying {source.name} ...")
        # A failed transfer must leave a previous working copy intact.
        with tempfile.TemporaryDirectory(dir=folder) as stage:
            copy = Path(stage) / target.name
            shutil.copyfile(source, copy)
            check_archive(copy)
            if copy.stat().st_size != source.stat().st_size:
                raise ValueError(f"Incomplete copy of {source}.")
            copy.replace(target)


if __name__ == "__main__":
    try:
        install(Path(sys.argv[1]), [Path(arg) for arg in sys.argv[2:]])
    except (OSError, ValueError) as error:
        sys.exit(f"install-diablovr: {error}")
