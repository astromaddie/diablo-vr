#!/usr/bin/env bash
# Makes the Steam Frame install zip from a built package.
#
#   tools/frame-release/make-release.sh <version> [out-dir]
#
# Needs build-frame/package/DiabloVR (VR=ON tools/steam_frame/build.sh game package). Writes
# DiabloVR-v<version>-SteamFrame-install.zip and SHA256SUMS to out-dir (default build-frame/release).
# Fails if the package holds anything but the port's own files (no DIABDAT.MPQ, Hellfire or other
# game archives, saves or Vulkan drivers).
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
version="${1:?usage: make-release.sh <version> [out-dir]}"
out="${2:-$repo/build-frame/release}"
pkg="${PACKAGE_DIR:-$repo/build-frame/package/DiabloVR}"
name="DiabloVR-v$version-SteamFrame"

[[ -x "$pkg/devilutionx" && -f "$pkg/BUILD-METADATA.json" ]] || { echo "no package in $pkg: run tools/steam_frame/build.sh game package (VR=ON)" >&2; exit 1; }
[[ -d "$pkg/vrassets" ]] || { echo "$pkg is not a VR package (build with VR=ON)" >&2; exit 1; }
python3 "$repo/tools/steam_frame/check_package_allowlist.py" "$pkg" --vr
python3 "$repo/tools/steam_frame/check_linux_abi.py" "$pkg"

stage="$(mktemp -d "${TMPDIR:-/tmp}/diablovr-release.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
root="$stage/$name"
mkdir -p "$root"
rsync -a --exclude '.DS_Store' --exclude '._*' "$pkg/" "$root/package/"
cp "$repo/tools/frame-release/install-diablovr.sh" "$root/"
rsync -a --exclude '.DS_Store' --exclude '._*' "$repo/tools/frame-release/steam/" "$root/steam/"
cp "$repo/tools/steam_frame/vr-settings.env" "$root/"
cp -R "$repo/tools/frame-release/licenses" "$root/"
cp "$repo/LICENSE.md" "$root/LICENSE.md"
src="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("source",{}).get("revision",""))' "$pkg/BUILD-METADATA.json" 2>/dev/null || true)"
cat > "$root/README.txt" <<EOT
Diablo VR $version for Steam Frame
==================================

DevilutionX with a VR mode, running natively on the Steam Frame. You need
DIABDAT.MPQ from your own copy of Diablo. No game data is in here.

Install on the Frame from a terminal or over SSH:

    bash install-diablovr.sh --data /path/to/DIABDAT.MPQ

or from a computer that can SSH to the headset (put DIABDAT.MPQ on the
Frame first, then point --data at it there):

    bash install-diablovr.sh --frame steamos@frame.local

Without --data the installer tells you where to put DIABDAT.MPQ:
~/.local/share/DiabloVR on the Frame. Hellfire's hellfire.mpq and hf*.mpq go
in the same folder.

Steam restarts once while it adds Diablo VR to the library. Start it from the
library, not from a terminal, or the controllers won't reach it. Saves,
settings and the log live in ~/.local/share/DiabloVR. VR settings you can
edit by hand are in vr-settings.env there.

bash install-diablovr.sh --uninstall takes it back out (your data and saves stay).

Source https://github.com/astromaddie/diablo-vr${src:+/tree/$src}
See licenses/ for SDL 2.32.8 and DXVK 3.1.1. The Frame changes to DXVK are in tools/steam_frame/patches.
Sustainable Use License, see LICENSE.md.
EOT

# Content check: no game data in the zip but the port's own devilutionx.mpq
bad="$(cd "$root" && find . -type f \( -iname '*.mpq' ! -name devilutionx.mpq -o -iname '*.mpq.*' -o -iname '*.sv' -o -iname '*.hsv' -o -iname 'diablo.ini' -o -iname 'hellfire.ini' -o -iname '*.smk' -o -iname '*.cel' \) -print)"
[[ -z "$bad" ]] || { echo "game data or user files in the package:" >&2; echo "$bad" >&2; exit 1; }

mkdir -p "$out"
rm -f "$out/$name-install.zip" "$out/SHA256SUMS"
(cd "$stage" && zip -q -r -X "$out/$name-install.zip" "$name")
(cd "$out" && shasum -a 256 "$name-install.zip" > SHA256SUMS)
ls -l "$out"
cat "$out/SHA256SUMS"
