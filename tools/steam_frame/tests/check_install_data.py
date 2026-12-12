#!/usr/bin/env python3
"""Exercise the release installer on a local DIABDAT.MPQ in an isolated directory."""

from pathlib import Path
import subprocess
import sys
import tempfile


def main():
    helper = Path(__file__).resolve().parents[2] / "frame-release/steam/install_data.py"
    archive = Path(sys.argv[1]).resolve(strict=True)
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        game = root / "GOG Games" / "Diablo"
        data = root / "data"
        placeholder = game / "dx" / "DIABDAT.MPQ"
        placeholder.parent.mkdir(parents=True)
        placeholder.touch()
        (game / "DIABDAT.MPQ").symlink_to(archive)
        command = [sys.executable, str(helper), str(data)]
        subprocess.run([*command, str(placeholder)], check=True)
        target = data / "DIABDAT.MPQ"
        assert target.stat().st_size == archive.stat().st_size
        subprocess.run(["cmp", str(archive), str(target)], check=True)
        inode = target.stat().st_ino
        subprocess.run([*command, str(target)], check=True)
        assert target.stat().st_ino == inode
        broken = root / "diabdat.mpq"
        with archive.open("rb") as source:
            broken.write_bytes(source.read(512))
        result = subprocess.run([*command, str(broken)], capture_output=True, text=True)
        assert result.returncode != 0 and "incomplete" in result.stderr
        assert target.stat().st_ino == inode and target.stat().st_size == archive.stat().st_size
        with target.open("r+b") as copy:
            copy.truncate(512)
        result = subprocess.run(command, capture_output=True, text=True)
        assert result.returncode != 0 and "incomplete" in result.stderr
        print("GOG placeholder, exact copy, in-place import and both truncation checks passed")


if __name__ == "__main__":
    main()
