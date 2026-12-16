#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 desmou
#
# Mega Man V Recomp for Linux. The Linux download holds this file as "MegaManVRecomp", beside the project's own
# files. It builds the game from the player's own ROM with scripts/build.sh and starts it: what MegaManVRecomp.exe
# does on Windows, from a terminal or the applications menu instead of a window, and with the same --prepare and
# --play command lines for RecompLauncher. Mega Man V DX (the Mega Man World 5 DX patch, by Kensu William and Marc
# Max) and Mega Buster Restoration (by Tony Jih) are built beside the game from patches the player supplies; neither
# is part of this project.
#
# Everything this program and the game write goes in one data folder: --data <folder>, else RECOMPLAUNCHER_DATA,
# else MMV_DATA_DIR, else a Data folder beside this program (a portable copy), else
# ${XDG_DATA_HOME:-~/.local/share}/MegaManVRecomp. It holds build, saves, settings, logs and cache, as the Windows
# launcher's data folder does.
if [ -z "${BASH_VERSION:-}" ] || [ "${BASH_VERSINFO:-0}" -lt 4 ]; then
  echo "MegaManVRecomp needs bash 4 or newer" >&2; exit 1
fi
set -euo pipefail
shopt -s lastpipe

app="Mega Man V Recomp"
id=MegaManVRecomp
self="$(realpath "${BASH_SOURCE[0]}")"
root="$(dirname "$self")"
me="$(basename "$0")"
# Exit codes, as the Windows launcher's; recomplauncher.json explains 64 to 68 to the player. 3 is also a wrong patch.
EXIT_FAILED=1 EXIT_USAGE=2 EXIT_WRONG_ROM=3 EXIT_NOT_BUILT=64 EXIT_NO_START=65 EXIT_NO_DX=67 EXIT_NO_BUSTER=68
BASE=0 DX=1 BUSTER=2 DXBUSTER=3
# The games this builds: Mega Man V and Mega Man V DX, each also with Mega Buster Restoration. A game's number is
# two bits, DX and BUSTER; keys are scripts/build.sh's names for --only.
keys=(base dx buster dxbuster)
titles=("Mega Man V" "Mega Man V DX" "Mega Man V with Mega Buster Restoration" "Mega Man V DX with Mega Buster Restoration")
programs=(MegaManV MegaManVDX MegaManVBuster MegaManVDXBuster)
stamps=(launcher-build.json launcher-build-dx.json launcher-build-buster.json launcher-build-dxbuster.json)
kept_names=(MegaManV.gb MegaManVDX.gbc MegaManVBuster.gb MegaManVDXBuster.gbc)

trim() { local text="$1"; text="${text#"${text%%[![:space:]]*}"}"; printf '%s' "${text%"${text##*[![:space:]]}"}"; }
# Value of `key=value` in a pins-style or settings file; what follows a # is a comment. Empty when it is not there.
kv() {
  local line name
  [ -f "$1" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    line="${line%%#*}"
    [[ "$line" == *=* ]] || continue
    name="$(trim "${line%%=*}")"
    [ "$name" = "$2" ] && { trim "${line#*=}"; return 0; }
  done < "$1"
  return 0
}
# Value of a "key": "value" pair in the small JSON stamp the build writes.
json_string() { [ -f "$1" ] && sed -nE "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"([^\"]*)\".*/\1/p" "$1" | head -n 1 || true; }
size_of() { stat -c %s "$1"; }
sha256_of() { sha256sum "$1" | cut -d' ' -f1; }
is_zip() { [[ "${1,,}" == *.zip ]]; }

missing_files() {
  local file
  for file in VERSION BUILD_ID rom_identity.txt dx_identity.txt buster_identity.txt scripts/build.sh scripts/patch_rom.py; do
    [ -f "$root/$file" ] || return 0
  done
  return 1
}
if missing_files; then
  echo "Files are missing beside the launcher. Extract the whole download into one folder and start it from there." >&2
  exit $EXIT_USAGE
fi
version="$(trim "$(tr -d '\r' < "$root/VERSION")")"
build_id="$(trim "$(tr -d '\r' < "$root/BUILD_ID")")"
expected_size="$(kv "$root/rom_identity.txt" size)" expected_sha1="$(kv "$root/rom_identity.txt" sha1)"
dx_patch_name="$(kv "$root/dx_identity.txt" patch_name)" dx_patch_size="$(kv "$root/dx_identity.txt" patch_size)"
dx_patch_sha256="$(kv "$root/dx_identity.txt" patch_sha256)"
buster_patch_name="$(kv "$root/buster_identity.txt" patch_name)" buster_patch_size="$(kv "$root/buster_identity.txt" patch_size)"
buster_patch_sha256="$(kv "$root/buster_identity.txt" patch_sha256)"
buster_dx_patch_name="$(kv "$root/buster_identity.txt" dx_patch_name)" buster_dx_patch_size="$(kv "$root/buster_identity.txt" dx_patch_size)"
buster_dx_patch_sha256="$(kv "$root/buster_identity.txt" dx_patch_sha256)"

# --data <folder> on any command line names the data folder, as on Windows.
data_given= rest=()
while [ $# -gt 0 ]; do
  case "$1" in
    --data) if [ $# -ge 2 ] && [ -z "$data_given" ]; then data_given="$2"; shift 2; continue; fi ;;
    --data=*) if [ -z "$data_given" ]; then data_given="${1#*=}"; shift; continue; fi ;;
  esac
  rest+=("$1"); shift
done
set -- ${rest[@]+"${rest[@]}"}
use_data() {
  data="$(realpath -m "$1")"
  build_dir="$data/build" saves_dir="$data/saves" logs_dir="$data/logs" log_file="$data/logs/build.log"
  game_prefs="$data/settings/runtime_prefs.ini" launcher_prefs="$data/settings/launcher.ini"
  # The game reads the same folder from MMV_DATA_DIR: its settings in settings/.
  export MMV_DATA_DIR="$data"
}
default_data="${XDG_DATA_HOME:-$HOME/.local/share}/$id"
if [ -n "$data_given" ]; then use_data "$data_given"
elif [ -n "${RECOMPLAUNCHER_DATA:-}" ]; then use_data "$RECOMPLAUNCHER_DATA"
elif [ -n "${MMV_DATA_DIR:-}" ]; then use_data "$MMV_DATA_DIR"
elif [ -d "$root/Data" ]; then use_data "$root/Data"
else use_data "$default_data"
fi

exe() { printf '%s' "$build_dir/${programs[$1]}"; }
stamp() { printf '%s' "$build_dir/${stamps[$1]}"; }
kept() { printf '%s' "$build_dir/${kept_names[$1]}"; }
built() { [ -f "$(exe "$1")" ] && [ -f "$(stamp "$1")" ]; }
# Built from what this version builds from: scripts/build.sh writes the id into the stamp.
current() { [ "$(json_string "$(stamp "$1")" build_id)" = "$build_id" ]; }
ready() { built "$1" && current "$1"; }
# The ROM the last build of a game kept beside it, for a rebuild that does not ask again.
remembered() { [ -f "$(kept "$1")" ]; }

# Empty when the file is the supported ROM; otherwise what is wrong with it. What a .zip holds is checked by the
# build, which takes the ROM out of it.
rom_problem() {
  [ -f "$1" ] && [ -r "$1" ] || { echo "That file could not be opened."; return; }
  is_zip "$1" && return
  if [ "$(size_of "$1")" != "$expected_size" ]; then
    echo "That file is not Mega Man V (USA). The ROM is exactly 524,288 bytes; a .7z or .rar must be extracted first."
  elif [ "$(sha1sum "$1" | cut -d' ' -f1)" != "$expected_sha1" ]; then
    echo "That file is not the supported ROM. Use Mega Man V (USA) (SGB Enhanced), CRC32 72e6d21d."
  fi
}
matches() { [ "$(size_of "$1")" = "$2" ] && [ "$(sha256_of "$1")" = "$3" ]; }
is_dx_patch() { matches "$1" "$dx_patch_size" "$dx_patch_sha256"; }
is_buster_patch() { matches "$1" "$buster_patch_size" "$buster_patch_sha256"; }
is_buster_dx_patch() { matches "$1" "$buster_dx_patch_size" "$buster_dx_patch_sha256"; }
patch_problem() {
  [ -f "$1" ] && [ -r "$1" ] || { echo "That file could not be opened."; return; }
  is_zip "$1" && return
  is_dx_patch "$1" ||
    echo "That file is not the Mega Man World 5 DX 1.6.2 patch, $dx_patch_name. Other versions of the patch are not supported."
}
buster_problem() {
  [ -f "$1" ] && [ -r "$1" ] || { echo "That file could not be opened."; return; }
  is_buster_patch "$1" || is_buster_dx_patch "$1" ||
    echo "That file is not a Mega Buster Restoration 2.0.1 patch: $buster_patch_name for Mega Man V or $buster_dx_patch_name for Mega Man V DX. Other versions are not supported."
}

# Settings. "No sprite flicker", "No slowdown" and Rumble live in the game's own preferences file, which its F10 menu
# also edits. Automatic save has no in-game switch, so the launcher keeps it and passes it on when it starts the game.
setting() { local value; value="$(kv "$1" "$2")"; if [ -z "$value" ]; then echo "$3"; elif [ "$value" != 0 ]; then echo 1; else echo 0; fi; }
text_setting() { local value; value="$(kv "$1" "$2")"; printf '%s' "${value:-$3}"; }
store_value() {
  local file="$1" key="$2" value="$3" line found=0
  mkdir -p "$(dirname "$file")"
  {
    if [ -f "$file" ]; then
      while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        if [[ "$line" == "$key="* ]]; then line="$key=$value"; found=1; fi
        printf '%s\n' "$line"
      done < "$file"
    fi
    [ "$found" = 1 ] || printf '%s=%s\n' "$key" "$value"
  } > "$file.new"
  mv -f "$file.new" "$file"
}
# Which game Play starts is the launcher's "dx" and "buster" settings.
wanted() { echo $(( $(setting "$launcher_prefs" dx 0) * DX | $(setting "$launcher_prefs" buster 0) * BUSTER )); }
choose() { store_value "$launcher_prefs" dx $(( ($1 & DX) != 0 )); store_value "$launcher_prefs" buster $(( ($1 & BUSTER) != 0 )); }

# Runs the build: progress lines go to report, the reason for a failure into last_message, every other line to said.
# The whole output is kept in the build log. Sets build_code.
run_build() {
  local report="$1" said="$2" line rest
  mkdir -p "$logs_dir"
  : > "$log_file"
  local command=(bash "$root/scripts/build.sh" --launcher --data "$data")
  if [ "$req_fetch" = 1 ]; then command+=(--fetch-tools); else command+=(--offline); fi
  [ -z "$req_rom" ] || command+=(--rom "$req_rom")
  [ -z "$req_dx" ] || command+=(--dx "$req_dx")
  [ -z "$req_buster" ] || command+=(--buster "$req_buster")
  [ -z "$req_buster_dx" ] || command+=(--buster-dx "$req_buster_dx")
  [ -z "$req_only" ] || command+=(--only "$req_only")
  last_message=
  # A failed build is an answer here, not an error that ends this program: its exit code is read below.
  local errexit=0
  [[ $- != *e* ]] || errexit=1
  set +e
  "${command[@]}" 2>&1 | while IFS= read -r line || [ -n "$line" ]; do
    # Blank lines dropped; a line's indent kept, as in the list of missing tools.
    line="${line%$'\r'}"
    [ -n "$(trim "$line")" ] || continue
    printf '%s\n' "$line" >> "$log_file"
    case "$line" in
      "progress "*) "$report" "${line#progress }" ;;
      "error "*) last_message="${line#error }" ;;
      "wrong-input "*) rest="${line#wrong-input }"; last_message="${rest#* }"; "$said" "$line" ;;
      *) "$said" "$line" ;;
    esac
  done
  build_code="${PIPESTATUS[0]}"
  [ "$errexit" = 0 ] || set -e
}
# For RecompLauncher: its own progress and wrong-input lines, unchanged.
report_raw() { printf 'progress %s\n' "$1"; }
said_raw() { printf '%s\n' "$1"; }
# For a terminal: the percentage and the step; a wrong file's reason without its prefix.
report_pretty() { printf '[%3d%%] %s\n' "$(awk -v f="${1%% *}" 'BEGIN { printf "%d", f * 100 }')" "${1#* }"; }
said_pretty() {
  case "$1" in
    "wrong-input "*) local rest="${1#wrong-input }"; printf '%s\n' "${rest#* }" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# The setup step: RecompLauncher runs it after every new version, with the ROM the player picked or, once the game has
# been built, with none. Also setup, add and rebuild below, with pretty=1.
prepare() {
  local pretty="$1" rebuild=0 option problem game
  shift
  req_rom= req_dx= req_buster= req_buster_dx= req_only= req_fetch=0
  for option in "$@"; do
    case "$option" in
      --game=*) req_rom="${option#--game=}" ;;
      --dx=*) req_dx="${option#--dx=}" ;;
      --buster=*) req_buster="${option#--buster=}" ;;
      --buster-dx=*) req_buster_dx="${option#--buster-dx=}" ;;
      --fetch-tools) req_fetch=1 ;;
      --rebuild) rebuild=1 ;;
      --*)
        echo "Usage: $me --prepare [--game=<path to ROM>] [--dx=<path to DX patch>] [--buster=<path to Mega Buster patch>] [--buster-dx=<path to Mega Buster patch for DX>] [--fetch-tools] [--rebuild]"
        return $EXIT_USAGE ;;
      *) [ -z "$req_rom" ] || { echo "Give one ROM." >&2; return $EXIT_USAGE; }; req_rom="$option" ;;
    esac
  done
  local say=said_raw report=report_raw
  [ "$pretty" = 0 ] || say=said_pretty report=report_pretty
  if [ -n "$req_rom" ]; then
    problem="$(rom_problem "$req_rom")"
    [ -z "$problem" ] || { "$say" "wrong-input game $problem"; return $EXIT_WRONG_ROM; }
    req_rom="$(realpath "$req_rom")"
  fi
  if [ -n "$req_dx" ]; then
    problem="$(patch_problem "$req_dx")"
    [ -z "$problem" ] || { "$say" "wrong-input dx $problem"; return $EXIT_WRONG_ROM; }
    req_dx="$(realpath "$req_dx")"
  fi
  # Either Mega Buster patch is taken with either option: the build tells them apart.
  local given=(0 0 0 0) pair file name
  [ -z "$req_dx" ] || given[DX]=1
  for pair in "buster" "buster_dx"; do
    if [ "$pair" = buster ]; then file="$req_buster" name=buster; else file="$req_buster_dx" name=busterdx; fi
    [ -n "$file" ] || continue
    problem="$(buster_problem "$file")"
    [ -z "$problem" ] || { "$say" "wrong-input $name $problem"; return $EXIT_WRONG_ROM; }
    if is_buster_patch "$file"; then game=$BUSTER; else game=$DXBUSTER; fi
    # The patch for Mega Man V DX is applied to the DX ROM, so that has to be there or on its way.
    if [ "$game" = "$DXBUSTER" ] && [ "${given[DX]}" = 0 ] && ! remembered $DX; then
      "$say" "wrong-input $name $buster_dx_patch_name is for Mega Man V DX. Add the Mega Man World 5 DX patch as well."
      return $EXIT_WRONG_ROM
    fi
    given[game]=1
  done
  [ -z "$req_buster" ] || req_buster="$(realpath "$req_buster")"
  [ -z "$req_buster_dx" ] || req_buster_dx="$(realpath "$req_buster_dx")"
  # A hack is built when its patch is given, and again after an update from the ROM it kept.
  local need=(0 0 0 0) first=(0 0 0 0) any=0
  for game in $BASE $DX $BUSTER $DXBUSTER; do
    built "$game" || first[game]=1
    if { [ "$game" = "$BASE" ] || [ "${given[game]}" = 1 ] || remembered "$game"; } && { [ "$rebuild" = 1 ] || ! ready "$game"; }; then
      need[game]=1
      req_only+="${req_only:+,}${keys[game]}"
      any=1
    fi
  done
  if [ "$any" = 0 ]; then "$report" "1 Already built"; return 0; fi
  if [ -z "$req_rom" ] && ! remembered $BASE; then
    echo "Choose your Mega Man V (USA) ROM to build the game."
    return $EXIT_FAILED
  fi
  run_build "$report" "$say"
  local code="$build_code"
  for game in $BASE $DX $BUSTER $DXBUSTER; do
    if [ "$code" = 0 ] && { ! built $BASE || { [ "${need[game]}" = 1 ] && ! ready "$game"; }; }; then code=$EXIT_FAILED; fi
  done
  if [ "$code" != 0 ] && [ "$code" != "$EXIT_WRONG_ROM" ]; then
    echo "${last_message:-The build failed. See $log_file}"
  fi
  # The player has just added a hack: Play starts it from now on. Later rebuilds leave the choice alone.
  for game in $DXBUSTER $DX $BUSTER; do
    [ "$code" = 0 ] && [ "${need[game]}" = 1 ] && [ "${first[game]}" = 1 ] && [ "${given[game]}" = 1 ] || continue
    choose "$game"
    break
  done
  return "$code"
}

# Starts the game in the data folder, with its saves in saves/ and what it prints in logs/game.log (the two runs
# before it in game.1.log and game.2.log). Replaces this program, so RecompLauncher follows the game itself.
start_game() {
  local game="$1"
  shift
  # An explicit MMV_AUTOSAVE from the caller wins over the launcher's setting.
  [ -n "${MMV_AUTOSAVE:-}" ] || export MMV_AUTOSAVE="$(setting "$launcher_prefs" autosave 1)"
  # RecompLauncher's Big Picture mode is for a controller and a TV: open in full screen.
  [ -n "${MMV_FULLSCREEN:-}" ] || [ "${RECOMPLAUNCHER_MODE:-}" != bigpicture ] || export MMV_FULLSCREEN=1
  # The window's class, so the desktop shows it under the applications menu's entry.
  export SDL_VIDEO_X11_WMCLASS="${SDL_VIDEO_X11_WMCLASS:-$id}" SDL_VIDEO_WAYLAND_WMCLASS="${SDL_VIDEO_WAYLAND_WMCLASS:-$id}"
  local program
  program="$(exe "$game")"
  [ -x "$program" ] || { echo "The game could not be started."; exit $EXIT_NO_START; }
  mkdir -p "$saves_dir" "$logs_dir"
  [ ! -f "$logs_dir/game.1.log" ] || mv -f "$logs_dir/game.1.log" "$logs_dir/game.2.log"
  [ ! -f "$logs_dir/game.log" ] || mv -f "$logs_dir/game.log" "$logs_dir/game.1.log"
  cd "$data"
  exec "$program" --save-dir saves "$@" > "$logs_dir/game.log" 2>&1
}

# Started from the applications menu, play has no terminal: what it has to say also goes to a desktop notification.
tell() {
  echo "$1"
  [ -t 1 ] || ! command -v notify-send > /dev/null || notify-send -a "$app" "$app" "$1" 2> /dev/null || true
}
# Play: starts the game and returns its exit code. pretty=1 (the play command) first rebuilds a game an earlier
# version built, from the ROM it kept, and tells; RecompLauncher (--play) runs setup itself after a new version.
play() {
  local pretty="$1" option game extra=()
  shift
  say_play() { if [ "$pretty" = 1 ]; then tell "$1"; else echo "$1"; fi; }
  if ! built $BASE; then
    if [ "$pretty" = 1 ]; then tell "The game is not set up yet. Run: $self setup /path/to/Mega-Man-V.gb"
    else echo "The game has not been built yet."
    fi
    exit $EXIT_NOT_BUILT
  fi
  game="$(wanted)"
  for option in "$@"; do
    case "$option" in
      --dx) game=$((game | DX)) ;;
      --original) game=$((game & ~DX)) ;;
      --buster) game=$((game | BUSTER)) ;;
      --no-buster) game=$((game & ~BUSTER)) ;;
      --fullscreen) export MMV_FULLSCREEN=1 ;;
      --windowed) export MMV_FULLSCREEN=0 ;;
      *) extra+=("$option") ;;
    esac
  done
  if [ "$pretty" = 1 ] && built "$game" && ! current "$game" && remembered $BASE; then
    tell "This version of $app needs a rebuild. Building the game again from the ROM it kept, which takes a few minutes; your saves are kept."
    local code=0
    prepare 1 || code=$?
    [ "$code" = 0 ] || { tell "The rebuild failed. See $log_file"; exit "$code"; }
  fi
  if (( game & DX )) && ! built $DX && ! built "$game"; then
    say_play "Mega Man V DX has not been built yet. Add the Mega Man World 5 DX patch in setup, or choose Mega Man V."
    exit $EXIT_NO_DX
  fi
  if ! built "$game"; then
    local name="$buster_patch_name"
    [ "$game" != "$DXBUSTER" ] || name="$buster_dx_patch_name"
    say_play "Mega Buster Restoration has not been built for ${titles[game & DX]} yet. Add its patch, $name, in setup, or turn the Mega Buster off."
    exit $EXIT_NO_BUSTER
  fi
  [ "$pretty" = 0 ] || echo "Starting ${titles[game]} (log: $logs_dir/game.log)"
  start_game "$game" ${extra[@]+"${extra[@]}"}
}

# A file for the add command: the DX patch (or a .zip, which the build looks in) or either Mega Buster patch.
add() {
  [ $# = 1 ] || { echo "Usage: $me add <$dx_patch_name, $buster_patch_name or $buster_dx_patch_name>" >&2; exit $EXIT_USAGE; }
  local file="$1"
  [ -f "$file" ] && [ -r "$file" ] || { echo "That file could not be opened." >&2; exit $EXIT_WRONG_ROM; }
  remembered $BASE || { echo "Set Mega Man V up from your ROM first: $me setup /path/to/Mega-Man-V.gb" >&2; exit $EXIT_FAILED; }
  if is_zip "$file" || is_dx_patch "$file"; then prepare 1 "--dx=$file"
  elif is_buster_patch "$file" || is_buster_dx_patch "$file"; then prepare 1 "--buster=$file"
  else
    echo "That file is not a patch this version supports: $dx_patch_name (Mega Man World 5 DX 1.6.2, or the .zip it comes in), $buster_patch_name or $buster_dx_patch_name (Mega Buster Restoration 2.0.1)." >&2
    exit $EXIT_WRONG_ROM
  fi
}

on_off() { [ "$1" = 1 ] && echo on || echo off; }
game_name() { case "$1" in 0) echo mmv ;; 1) echo dx ;; 2) echo buster ;; 3) echo dx-buster ;; esac; }
show_settings() {
  local rumble_text=off
  [ "$(setting "$game_prefs" enhance.rumble 1)" = 0 ] || rumble_text="$(text_setting "$game_prefs" enhance.rumble_strength medium)"
  local game; game="$(wanted)"
  printf '%-19s %-10s %s\n' "game" "$(game_name "$game")" "${titles[game]}: mmv, dx, buster or dx-buster"
  printf '%-19s %-10s %s\n' "flicker-fix" "$(on_off "$(setting "$game_prefs" enhance.no_sprite_flicker 1)")" "No sprite flicker"
  printf '%-19s %-10s %s\n' "slowdown-fix" "$(on_off "$(setting "$game_prefs" enhance.no_slowdown 1)")" "No slowdown"
  printf '%-19s %-10s %s\n' "autosave" "$(on_off "$(setting "$launcher_prefs" autosave 1)")" "Automatic save"
  printf '%-19s %-10s %s\n' "rumble" "$rumble_text" "Rumble: off, low, medium or high"
  echo "Change one with: $me set <name> <value>"
}
set_setting() {
  [ $# = 2 ] || { show_settings; exit $EXIT_USAGE; }
  local name="$1" value="$2" bit
  case "$name:$value" in
    flicker-fix:on|flicker-fix:off) bit=0; [ "$value" = off ] || bit=1; store_value "$game_prefs" enhance.no_sprite_flicker "$bit" ;;
    slowdown-fix:on|slowdown-fix:off) bit=0; [ "$value" = off ] || bit=1; store_value "$game_prefs" enhance.no_slowdown "$bit" ;;
    autosave:on|autosave:off) bit=0; [ "$value" = off ] || bit=1; store_value "$launcher_prefs" autosave "$bit" ;;
    rumble:off) store_value "$game_prefs" enhance.rumble 0 ;;
    rumble:on) store_value "$game_prefs" enhance.rumble 1 ;;
    rumble:low|rumble:medium|rumble:high) store_value "$game_prefs" enhance.rumble 1; store_value "$game_prefs" enhance.rumble_strength "$value" ;;
    game:mmv|game:dx|game:buster|game:dx-buster)
      local game
      case "$value" in mmv) game=$BASE ;; dx) game=$DX ;; buster) game=$BUSTER ;; dx-buster) game=$DXBUSTER ;; esac
      if ! built "$game"; then
        echo "${titles[game]} has not been built yet. Add its patch first: $me add <patch file>" >&2
        exit $EXIT_FAILED
      fi
      choose "$game" ;;
    *) echo "unknown setting or value: $name $value" >&2; show_settings >&2; exit $EXIT_USAGE ;;
  esac
  show_settings
}

# An argument of a desktop entry's Exec line: quoted, with \ " ` $ escaped, and every backslash doubled again for
# the entry's string escapes (Desktop Entry Specification, "The Exec key").
desktop_quote() { printf '"%s"' "$(printf '%s' "$1" | sed -e 's/\\/\\\\\\\\/g' -e 's/["`$]/\\\\&/g')"; }
shortcut() {
  local apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications" icons="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/256x256/apps"
  if [ "${1:-}" = --remove ]; then
    rm -f "$apps/$id.desktop" "$icons/$id.png"
    echo "Removed $app from the applications menu."
    return 0
  fi
  mkdir -p "$apps"
  local icon= exec_line
  if [ -f "$root/icon.png" ]; then mkdir -p "$icons"; cp -f "$root/icon.png" "$icons/$id.png"; icon="Icon=$id"; fi
  exec_line="$(desktop_quote "$self")"
  [ "$data" = "$(realpath -m "$default_data")" ] || [ "$data" = "$(realpath -m "$root/Data")" ] ||
    exec_line="env MMV_DATA_DIR=$(desktop_quote "$data") $exec_line"
  cat > "$apps/$id.desktop.new" << EOF
[Desktop Entry]
Type=Application
Name=$app
Comment=Mega Man V for Game Boy, built from your own ROM
Exec=$exec_line play
${icon}
Terminal=false
Categories=Game;ActionGame;
StartupWMClass=$id
EOF
  mv -f "$apps/$id.desktop.new" "$apps/$id.desktop"
  command -v update-desktop-database > /dev/null && update-desktop-database "$apps" 2> /dev/null || true
  echo "Added $app to the applications menu."
}

usage() {
  cat << EOF
$app $version for Linux (experimental)

  $me setup <ROM or .zip> [--portable] [--no-shortcut]
                    check your Mega Man V (USA) (SGB Enhanced) ROM and build the game from it
  $me add <patch>   add Mega Man V DX ($dx_patch_name, or its .zip) or Mega Buster Restoration
                    ($buster_patch_name or $buster_dx_patch_name), and play it from now on
  $me [play] [--dx|--original] [--buster|--no-buster] [--fullscreen|--windowed]
                    start the game (the default); the options choose for one run
  $me settings      show the settings;  $me set <name> <value> changes one
  $me rebuild       build the games again from the ROM and patches the last build kept
  $me verify        run the headless route tests against the built games
  $me check         check that the build's tools and libraries are installed
  $me folders       show where the game, saves, settings and logs are
  $me shortcut      add the game to the applications menu ($me shortcut --remove takes it away)

--portable keeps the game, saves and settings in a Data folder beside this program instead of $default_data.
For RecompLauncher: $me --prepare [--game=<ROM>] [--dx=<patch>] [--buster=<patch>] [--buster-dx=<patch>] [--rebuild]
and $me --play [...], as on Windows. During play, F10 or Escape opens the game's settings and key remapping.
EOF
}

command="${1:-play}"
[ $# -eq 0 ] || shift
case "$command" in
  --prepare) code=0; prepare 0 "$@" || code=$?; exit "$code" ;;
  --play) play 0 "$@" ;;
  setup)
    rom= portable=0 make_shortcut=1
    for arg in "$@"; do
      case "$arg" in
        --portable) portable=1 ;;
        --no-shortcut) make_shortcut=0 ;;
        -*) echo "unknown option $arg" >&2; exit $EXIT_USAGE ;;
        *) [ -z "$rom" ] || { echo "Give one ROM." >&2; exit $EXIT_USAGE; }; rom="$arg" ;;
      esac
    done
    [ -n "$rom" ] || { usage >&2; exit $EXIT_USAGE; }
    if [ "$portable" = 1 ]; then mkdir -p "$root/Data"; use_data "$root/Data"; fi
    echo "Setting $app up in $data (log: $log_file)"
    code=0; prepare 1 "--game=$rom" || code=$?
    [ "$code" = 0 ] || exit "$code"
    [ "$make_shortcut" = 0 ] || shortcut
    echo "Ready. Start the game from the applications menu, or with: $self" ;;
  add) code=0; add "$@" || code=$?; exit "$code" ;;
  play|--dx|--original|--buster|--no-buster|--fullscreen|--windowed)
    [ "$command" = play ] || set -- "$command" "$@"
    play 1 "$@" ;;
  rebuild)
    remembered $BASE || { echo "There is nothing to rebuild yet. Run setup first." >&2; exit $EXIT_FAILED; }
    code=0; prepare 1 --rebuild || code=$?; exit "$code" ;;
  verify)
    built $BASE || { echo "The game is not set up yet." >&2; exit $EXIT_NOT_BUILT; }
    exec bash "$root/scripts/test.sh" --build "$build_dir" --work "$data/cache/test" ;;
  check) exec bash "$root/scripts/build.sh" --check-tools --data "$data" ;;
  settings) show_settings ;;
  set) set_setting "$@" ;;
  folders)
    echo "Data:      $data"
    echo "Game:      $build_dir"
    echo "Saves:     $saves_dir"
    echo "Settings:  $data/settings"
    echo "Logs:      $logs_dir" ;;
  shortcut) shortcut "$@" ;;
  -h|--help|help) usage ;;
  *) echo "unknown command $command" >&2; usage >&2; exit $EXIT_USAGE ;;
esac
