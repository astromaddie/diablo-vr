#!/usr/bin/env bash
# Installs Diablo VR on a Valve Steam Frame as an ordinary Steam library entry.
#
#   ./install-diablovr.sh                        on the Frame itself (a terminal or SSH)
#   ./install-diablovr.sh --frame steamos@frame.local
#                                                from a computer that can SSH to the Frame:
#                                                copies this folder over and runs it there
#   ./install-diablovr.sh --uninstall            takes the library entry and the program files
#                                                away again (your game data and saves stay)
#
# Options (they go after --frame <host> too):
#   --dir <folder>        where the program goes (default ~/Games/DiabloVR)
#   --title <name>        the name in the library (default "Diablo VR")
#   --data-dir <folder>   where your DIABDAT.MPQ, saves and settings live
#                         (default ~/.local/share/DiabloVR)
#   --data <file>         copy your own DIABDAT.MPQ (or hellfire.mpq, hfmusic.mpq, hfvoice.mpq,
#                         hfmonk.mpq, hfbard.mpq, hfbarb.mpq) into the data folder.
#                         A path on the Frame. Can be given more than once.
#
# What it does on the Frame:
#   - copies the game, its libraries and VR assets into the program folder
#   - makes the data folder and puts the default VR settings there (once; yours are kept)
#   - adds the title to the Steam library as a VR app, with artwork, at 72 Hz.
#     Steam restarts once for this, so don't run it while you're playing.
#
# Running it again upgrades the program files and keeps your game data, saves and settings.
# No game data is included. You need DIABDAT.MPQ from your own copy of Diablo.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
install_dir=""
title="Diablo VR"
data_dir=""
steam_root="$HOME/.local/share/Steam"

say() { printf '%s\n' "$*"; }
die() { printf 'install-diablovr: %s\n' "$*" >&2; exit 1; }

frame_target=""
uninstall=0
data_files=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --frame) frame_target="${2:-}"; [[ -n "$frame_target" ]] || die "--frame needs the headset's SSH address, like steamos@frame.local"; shift 2 ;;
        --dir) install_dir="${2:-}"; [[ -n "$install_dir" ]] || die "--dir needs a folder"; shift 2 ;;
        --title) title="${2:-}"; [[ -n "$title" ]] || die "--title needs a name"; shift 2 ;;
        --data-dir) data_dir="${2:-}"; [[ -n "$data_dir" ]] || die "--data-dir needs a folder"; shift 2 ;;
        --data) [[ -n "${2:-}" ]] || die "--data needs a file"; data_files+=("$2"); shift 2 ;;
        --uninstall) uninstall=1; shift ;;
        -h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
done

# ---- from a computer: run it on the Frame -------------------------------------
if [[ -n "$frame_target" ]]; then
    [[ "$frame_target" != -* ]] || die "invalid SSH destination"
    tmp=$(ssh -n "$frame_target" 'mktemp -d /tmp/diablovr-install.XXXXXXXX')
    [[ "$tmp" =~ ^/tmp/diablovr-install\.[[:alnum:]]+$ ]] || die "invalid staging directory"
    trap 'ssh -n "$frame_target" "rm -rf -- $tmp"' EXIT
    args=(--title "$title")
    [[ -z "$install_dir" ]] || args+=(--dir "$install_dir")
    [[ -z "$data_dir" ]] || args+=(--data-dir "$data_dir")
    for f in ${data_files[@]+"${data_files[@]}"}; do args+=(--data "$f"); done
    (( uninstall )) && args+=(--uninstall)
    say "Copying the installer to $frame_target ..."
    scp -q -r "$here"/{install-diablovr.sh,steam,package,vr-settings.env} "$frame_target:$tmp/"
    status=0
    ssh -t "$frame_target" "bash $tmp/install-diablovr.sh $(printf '%q ' "${args[@]}")" || status=$?
    exit $status
fi

default_data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/DiabloVR"
[[ -n "$install_dir" ]] || install_dir="$HOME/Games/DiabloVR"
[[ -n "$data_dir" ]] || data_dir="$default_data_dir"

# a folder given as ~/x or $HOME/x means the Frame's home
for v in install_dir data_dir; do
    p="${!v}"
    p="${p/#\~/$HOME}"
    p="${p/#\$HOME/$HOME}"
    [[ "$p" == /* ]] || die "--dir and --data-dir need full paths"
    printf -v "$v" '%s' "$p"
done

[[ "$(uname -m)" == "aarch64" && -d "$steam_root" ]] \
    || die "run this on the Steam Frame (or use --frame steamos@<headset> from a computer)"

game_running() { pgrep -f '[r]eaper SteamLaunch' >/dev/null 2>&1; }
install_dir=$(realpath -m -- "$install_dir")
data_dir=$(realpath -m -- "$data_dir")
[[ "$install_dir" == "$HOME/"* && "$install_dir" != "$HOME" && "$install_dir" != "$steam_root" ]] || die "choose a dedicated program folder inside your home"
[[ "$data_dir/" != "$install_dir/"* && "$install_dir/" != "$data_dir/"* ]] || die "keep the program and data folders separate"
if [[ -d "$install_dir" && -n "$(ls -A "$install_dir")" ]]; then
    [[ -f "$install_dir/devilutionx" && -f "$install_dir/BUILD-METADATA.json" && -f "$install_dir/start-vr.sh" ]] || die "choose an empty folder or an existing Diablo VR install"
fi
helper="$here/steam/steam_shortcut.py"

# ---- uninstall ----------------------------------------------------------------
if (( uninstall )); then
    game_running && die "a game is running; quit it first (Steam restarts to drop the entry)"
    [[ -f "$helper" ]] || die "no install found in $install_dir"
    [[ -f "$install_dir/start-vr.sh" ]] || die "no Diablo VR install in $install_dir"
    if [[ -f "$install_dir/.data-path" ]]; then
        IFS= read -r data_dir < "$install_dir/.data-path"
    fi
    appid="$(python3 "$helper" appid "$title" 2>/dev/null || true)"
    python3 "$helper" remove "$title"
    if [[ -n "$appid" ]]; then
        python3 - "$appid" <<'PY'
import glob, json, os, sys
app = sys.argv[1]
path = os.path.expanduser("~/.config/openvr/config/steamvr.vrsettings")
try:
    data = json.load(open(path))
    if data.pop("steam.app." + app, None) is not None:
        json.dump(data, open(path, "w"), indent=3)
except (OSError, ValueError):
    pass
for f in glob.glob(os.path.expanduser("~/.config/openvr/config/openxr/steam.app.%s_*_binding.json" % app)):
    os.remove(f)
PY
    fi
    # only a folder this installer made
    if [[ -f "$install_dir/start-vr.sh" && -f "$install_dir/devilutionx" ]]; then
        for item in devilutionx devilutionx.mpq lib assets mods vrassets LAUNCH-STEAM-FRAME.sh BUILD-METADATA.json steam start-vr.sh .data-path; do
            rm -rf -- "${install_dir:?}/$item"
        done
        rmdir "$install_dir" 2>/dev/null || true
    fi
    say "$title is gone from the library. Your game data, saves and settings are still in $data_dir."
    exit 0
fi

[[ -f "$here/package/devilutionx" ]] || die "no package/devilutionx next to this script"
game_running && die "a game is running; quit it first (Steam restarts once during the install)"
command -v python3 >/dev/null || die "python3 is needed"

for i in "${!data_files[@]}"; do
    p="${data_files[i]}"
    case "$p" in
        '~/'*) data_files[i]="$HOME/${p:2}" ;;
        '$HOME/'*) data_files[i]="$HOME/${p:6}" ;;
    esac
done
python3 "$here/steam/install_data.py" "$data_dir" "${data_files[@]}"

# ---- files --------------------------------------------------------------------
say "Installing to $install_dir ..."
mkdir -p "$install_dir"
# The program files are replaced as a set; the data folder is somewhere else and is never touched here.
for item in devilutionx devilutionx.mpq lib assets mods vrassets LAUNCH-STEAM-FRAME.sh BUILD-METADATA.json steam start-vr.sh; do
    rm -rf "${install_dir:?}/$item"
done
cp -a "$here/package/." "$install_dir/"
printf '%s\n' "$data_dir" > "$install_dir/.data-path"
mkdir -p "$install_dir/steam"
cp "$here/steam/steam_shortcut.py" "$install_dir/steam/"
cp -r "$here/steam/art" "$install_dir/steam/"
{
    echo '#!/usr/bin/env bash'
    echo '# What the library entry runs: the VR mode, with this install'"'"'s data folder.'
    if [[ "$data_dir" != "$default_data_dir" ]]; then
        printf 'export DIABLO_VR_DATA=%q\n' "$data_dir"
    fi
    echo 'exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/LAUNCH-STEAM-FRAME.sh" --vr "$@"'
} > "$install_dir/start-vr.sh"
chmod 755 "$install_dir/start-vr.sh" "$install_dir/devilutionx" "$install_dir/LAUNCH-STEAM-FRAME.sh"

# ---- your game data -------------------------------------------------------------
if [[ ! -e "$data_dir/vr-settings.env" && -f "$here/vr-settings.env" ]]; then
    cp "$here/vr-settings.env" "$data_dir/vr-settings.env"
    say "Put the default VR settings in $data_dir/vr-settings.env."
fi
if [[ -e "$data_dir/DIABDAT.MPQ" || -e "$data_dir/diabdat.mpq" ]]; then
    say "Found DIABDAT.MPQ in $data_dir."
    have_data=1
else
    have_data=0
fi

# ---- the library entry -----------------------------------------------------------
say "Adding $title to the Steam library (Steam restarts for a moment) ..."
python3 "$install_dir/steam/steam_shortcut.py" add "$title" "$install_dir/start-vr.sh" "$install_dir" \
    --vr --compat SteamLinuxRuntime_4-arm64 --icon "$install_dir/steam/art/icon.png" --art "$install_dir/steam/art" --refresh 72

echo
echo "Done. Start $title from your Steam library (not from a terminal, or the controllers"
echo "won't reach it). It opens in VR."
if (( ! have_data )); then
    cat <<EOT

One thing is missing: your own DIABDAT.MPQ, from your copy of Diablo (the GOG one
works; so does the 1996 CD). Put it in

  $data_dir

and keep the name. For Hellfire, put hellfire.mpq and the hf*.mpq files there too.
Or run this installer again with --data /path/to/DIABDAT.MPQ.
EOT
fi
cat <<EOT

Saves, settings and the log (run.log) are in $data_dir. VR settings you can edit by
hand are in vr-settings.env there. No game data is included in this download.
EOT
exit 0
