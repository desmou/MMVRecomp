#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 desmou
#
# Builds Mega Man V from your own ROM on Linux: what scripts/build.ps1 does on Windows, with the C and C++
# compilers, CMake, Ninja, Python 3 and SDL2 of the system, which a Linux system installs from its packages.
#   scripts/build.sh [--rom <path>] [--dx <patch>] [--buster <patch>] [--buster-dx <patch>] [--only <games>]
#                    [--data <folder>] [--clean] [--launcher] [--offline] [--print-build-id] [--check-tools]
# --rom takes the .gb file, or a .zip that holds it. Without it, the copy kept from the last build is used.
# --dx takes the Mega Man World 5 DX patch (mmw5dx_v1_6_2.bps, or the .zip it comes in) and also builds Mega Man
#  V DX, as MegaManVDX beside the game. Without it, DX is rebuilt when an earlier build made it. The patch is by
#  Kensu William and Marc Max and is not part of this project.
# --buster takes the Mega Buster Restoration patch for Mega Man V (switch_buster_v201.ips) and also builds the
#  game with it, as MegaManVBuster. --buster-dx takes the one for Mega Man V DX (switch_buster_dx_v201.ips) and
#  builds MegaManVDXBuster; it needs Mega Man V DX. Without them, each is rebuilt when an earlier build made it.
#  The patches are by Tony Jih and are not part of this project.
# --only base, dx, buster or dxbuster builds just that game; several can be given with commas between them.
# --offline downloads nothing: a source checkout then needs gb-recompiled fetched already. --fetch-tools is taken
#  for the Windows script's sake and changes nothing: on Linux the tools come from the system's packages.
# --data <folder> keeps everything the build writes in that one folder, not beside this project. --launcher
#  prints `progress <0..1> <text>` lines. --print-build-id prints the id of what this version builds, and stops.
# --check-tools only checks that the tools and libraries the build needs are installed.
# Options take their value as the next argument or after "=".
if [ -z "${BASH_VERSION:-}" ] || [ "${BASH_VERSINFO:-0}" -lt 4 ]; then
  echo "scripts/build.sh needs bash 4 or newer" >&2; exit 1
fi
set -euo pipefail
export LC_ALL=C

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rom= dx= buster= buster_dx= only= data= clean=0 launcher=0 offline=0 print_build_id=0 check_only=0
while [ $# -gt 0 ]; do
  option="$1" value=
  case "$option" in
    --*=*) value="${option#*=}"; option="${option%%=*}" ;;
  esac
  case "$option" in
    --rom|--dx|--buster|--buster-dx|--only|--data)
      if [[ "$1" != *=* ]]; then
        [ $# -ge 2 ] || { echo "$option needs a value" >&2; exit 2; }
        value="$2"; shift
      fi
      case "$option" in
        --rom) rom="$value" ;; --dx) dx="$value" ;; --buster) buster="$value" ;; --buster-dx) buster_dx="$value" ;;
        --only) only="$value" ;; --data) data="$value" ;;
      esac ;;
    --clean) clean=1 ;;
    --launcher) launcher=1 ;;
    --offline) offline=1 ;;
    --fetch-tools) ;;
    --print-build-id) print_build_id=1 ;;
    --check-tools) check_only=1 ;;
    -h|--help) sed -n '5,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1 (scripts/build.sh --help lists them)" >&2; exit 2 ;;
  esac
  shift
done

# For the launcher: a failure reported as one "error <reason>" line, a wrong file as "wrong-input <id> <reason>".
reported=0
step() { if [ "$launcher" = 1 ]; then printf 'progress %s %s\n' "$1" "$2"; else printf '%s\n' "$2"; fi; }
die() { reported=1; if [ "$launcher" = 1 ]; then printf 'error %s\n' "$*"; else printf '%s\n' "$*" >&2; fi; exit 1; }
# The launcher (and RecompLauncher) marks the player's file as wrong and shows the reason.
wrong() {
  reported=1
  if [ "$launcher" = 1 ]; then printf 'wrong-input %s %s\n' "$1" "$2"; exit 3; fi
  printf '%s\n' "$2" >&2; exit 1
}
on_exit() {
  local code=$?
  [ "$code" = 0 ] || [ "$reported" = 1 ] || die "The build stopped unexpectedly (exit $code). The lines above say where."
}
trap on_exit EXIT

trim() { local text="$1"; text="${text#"${text%%[![:space:]]*}"}"; printf '%s' "${text%"${text##*[![:space:]]}"}"; }
# Value of `key=value` in a pins-style text file; lines starting with # are comments.
kv() {
  local line name
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    [[ "$line" == *=* ]] || continue
    name="$(trim "${line%%=*}")"
    [ -n "$name" ] && [[ "$name" != *'#'* ]] || continue
    [ "$name" = "$2" ] && { trim "${line#*=}"; return 0; }
  done < "$1"
  return 0
}
sha256_of() { sha256sum "$1" | cut -d' ' -f1; }
sha1_of() { sha1sum "$1" | cut -d' ' -f1; }
size_of() { stat -c %s "$1"; }
# 114198 -> 114,198
grouped() { local n="$1" out=; while [ ${#n} -gt 3 ]; do out=",${n: -3}$out"; n="${n:0:${#n}-3}"; done; printf '%s%s' "$n" "$out"; }

# The games this build may make: all four, or the ones --only names.
declare -A want=([base]=1 [dx]=1 [buster]=1 [dxbuster]=1) named=()
if [ -n "$only" ]; then
  want=([base]=0 [dx]=0 [buster]=0 [dxbuster]=0)
  IFS=',' read -r -a list <<< "$only"
  for name in "${list[@]}"; do
    name="$(trim "$name")"
    [ -n "$name" ] || continue
    [ -n "${want[$name]+set}" ] || die "--only takes base, dx, buster or dxbuster."
    want[$name]=1; named[$name]=1
  done
fi
identity="$root/rom_identity.txt" dx_identity="$root/dx_identity.txt" buster_identity="$root/buster_identity.txt"
pins="$root/framework_pins.txt"
framework="$root/gb-recompiled"
patch="$root/patches/gb-recompiled-runtime.patch"
framework_pin="$(kv "$pins" gb-recompiled)"

# What a build is made from, apart from the ROM: the same id scripts/build.ps1 computes from the same files. The
# launcher compares it with the id in the build's stamp to tell whether a new version needs a rebuild. Bump
# "format" here and in build.ps1 when either changes what a build produces.
parts=("format=2" "framework=$framework_pin" "sdl2=$(kv "$pins" sdl2)")
for file in "$patch" "$root/src/mmv_enhancements.c" "$root/entry_points.txt" "$root/entry_points_dx.txt" "$dx_identity" \
            "$root/entry_points_buster.txt" "$root/entry_points_dxbuster.txt" "$buster_identity"; do
  parts+=("$(sha256_of "$file")")
done
id="$(IFS=' '; printf '%s' "${parts[*]}" | sha256sum | cut -c1-16)"
if [ "$print_build_id" = 1 ]; then printf '%s\n' "$id"; exit 0; fi

# The tools: the system's, from its packages. What is missing is listed with the command that installs it.
install_hint() {
  if command -v apt-get > /dev/null; then
    echo "  sudo apt install clang cmake ninja-build python3 libsdl2-dev pkg-config"
  elif command -v dnf > /dev/null; then
    echo "  sudo dnf install clang cmake ninja-build python3 SDL2-devel pkgconf"
  elif command -v pacman > /dev/null; then
    echo "  sudo pacman -S --needed clang cmake ninja python sdl2 pkgconf"
  elif command -v zypper > /dev/null; then
    echo "  sudo zypper install clang cmake ninja python3 SDL2-devel pkg-config"
  else
    echo "  a C and C++ compiler (clang or GCC), CMake 3.20 or newer, Ninja, Python 3 and the SDL2 development files"
  fi
}
# clang if there is one (as on Windows), else GCC. CC and CXX choose for themselves.
pick_compilers() {
  cc="${CC:-}" cxx="${CXX:-}"
  [ -z "$cc" ] || [ -z "$cxx" ] || return 0
  local version
  if command -v clang > /dev/null && command -v clang++ > /dev/null; then cc=clang cxx=clang++; return 0; fi
  version="$(compgen -c clang++- | grep -xE 'clang\+\+-[0-9]+' | sed 's/clang++-//' | sort -n | tail -n 1 || true)"
  if [ -n "$version" ] && command -v "clang-$version" > /dev/null; then cc="clang-$version" cxx="clang++-$version"; return 0; fi
  if command -v gcc > /dev/null && command -v g++ > /dev/null; then cc=gcc cxx=g++; return 0; fi
  cc= cxx=
}
check_tools() {
  local missing=() cmake_version
  [ "$(uname -s)" = Linux ] || die "This build script is for Linux. On Windows use scripts/build.ps1."
  if command -v cmake > /dev/null; then
    cmake_version="$(cmake --version | head -n 1 | grep -oE '[0-9]+\.[0-9]+' | head -n 1)"
    [ "$(printf '%s\n3.20\n' "$cmake_version" | sort -V | head -n 1)" = 3.20 ] || missing+=("CMake 3.20 or newer (this one is $cmake_version)")
  else
    missing+=("CMake (cmake)")
  fi
  command -v ninja > /dev/null || command -v ninja-build > /dev/null || missing+=("Ninja (ninja)")
  pick_compilers
  [ -n "$cc" ] || missing+=("a C and C++ compiler: clang (clang and clang++) or GCC (gcc and g++)")
  command -v python3 > /dev/null || missing+=("Python 3 (python3)")
  if ! { command -v pkg-config > /dev/null && pkg-config --exists sdl2; } && ! command -v sdl2-config > /dev/null; then
    missing+=("the SDL2 development files (libsdl2-dev, SDL2-devel or sdl2)")
  fi
  if [ ! -f "$framework/.mmv-prepared" ] && ! command -v git > /dev/null; then missing+=("git, to fetch gb-recompiled into a source checkout"); fi
  if [ ${#missing[@]} -gt 0 ]; then
    echo "The build needs these, which are not installed:"
    for item in "${missing[@]}"; do echo "  - $item"; done
    echo "Install them with your package manager, for example:"
    install_hint
    die "Install the missing tools, then build again. See 'Linux' in README.md."
  fi
  # Ninja under its Fedora name only: CMake calls "ninja".
  if ! command -v ninja > /dev/null; then
    mkdir -p "$work/bin"
    ln -sf "$(command -v ninja-build)" "$work/bin/ninja"
    export PATH="$work/bin:$PATH"
  fi
}

if [ -n "$data" ]; then
  # One folder for everything the build writes: RecompLauncher's {data}.
  data="$(realpath -m "$data")"
  out="$data/build" work="$data/cache/work" fw_build="$data/cache/gb-recompiled-build"
else
  out="$root/build" work="$root/work" fw_build="$framework/build"
fi
mkdir -p "$work"
if [ "$check_only" = 1 ]; then check_tools; echo "All the tools and libraries the build needs are installed (compilers: $cc and $cxx)."; exit 0; fi
stamp="$out/launcher-build.json" kept_rom="$out/MegaManV.gb"
dx_stamp="$out/launcher-build-dx.json" kept_dx="$out/MegaManVDX.gbc"
buster_stamp="$out/launcher-build-buster.json" kept_buster="$out/MegaManVBuster.gb"
dx_buster_stamp="$out/launcher-build-dxbuster.json" kept_dx_buster="$out/MegaManVDXBuster.gbc"

python_tool() {
  command -v python3 > /dev/null || die "Python 3 (python3) is needed to read a .zip or apply a patch. Install it with your package manager."
  python3 "$root/scripts/patch_rom.py" "$@"
}
is_zip() { [[ "${1,,}" == *.zip ]]; }
# Size and SHA-1 of a ROM, against the values given
rom_is() { [ "$(size_of "$1")" = "$2" ] && [ "$(sha1_of "$1")" = "$3" ]; }

# 1. ROM: the file given or the one inside a .zip, else the copy the last build kept
rom_size="$(kv "$identity" size)" rom_sha1="$(kv "$identity" sha1)"
if [ -z "$rom" ]; then
  if [ -f "$kept_rom" ]; then rom="$kept_rom"
  elif [ "$launcher" = 1 ]; then die "Choose your Mega Man V (USA) ROM to build the game."
  else
    rom="$(find "$root" "$(dirname "$root")" -maxdepth 1 -type f -name '*.gb' -print -quit 2> /dev/null || true)"
    [ -n "$rom" ] || die "No ROM given. Pass --rom <path to Mega Man V (USA).gb>."
  fi
fi
[ -f "$rom" ] && [ -r "$rom" ] || wrong game "That file could not be opened."
rom="$(realpath "$rom")"
rom_copy="$work/rom.gb"
if is_zip "$rom"; then
  # The file of the ROM's size that matches.
  code=0; python_tool from-zip "$rom" "$rom_size" sha1 "$rom_sha1" "$rom_copy" || code=$?
  case "$code" in
    0) ;;
    3) wrong game "That .zip does not hold Mega Man V (USA) (SGB Enhanced), CRC32 72e6d21d." ;;
    4) wrong game "That .zip could not be read." ;;
    *) die "Reading the .zip failed." ;;
  esac
else
  rom_is "$rom" "$rom_size" "$rom_sha1" ||
    wrong game "That file is not Mega Man V (USA) (SGB Enhanced): 524,288 bytes, CRC32 72e6d21d, SHA-1 $rom_sha1."
  cp -f "$rom" "$rom_copy"
fi

# 1b. Mega Man V DX: the player's patch applied to the ROM, else the patched ROM the last build kept.
dx_rom="$work/rom-dx.gbc" have_dx=0
dx_rom_size="$(kv "$dx_identity" rom_size)" dx_rom_sha1="$(kv "$dx_identity" rom_sha1)"
if [ -n "$dx" ] && [ $((want[dx] + want[dxbuster])) -gt 0 ]; then
  [ -f "$dx" ] && [ -r "$dx" ] || wrong dx "That file could not be opened."
  dx="$(realpath "$dx")"
  patch_size="$(kv "$dx_identity" patch_size)" patch_sha256="$(kv "$dx_identity" patch_sha256)"
  patch_name="the Mega Man World 5 DX 1.6.2 patch ($(kv "$dx_identity" patch_name), $(grouped "$patch_size") bytes)"
  bps="$dx"
  if is_zip "$dx"; then
    bps="$work/dx.bps"
    code=0; python_tool from-zip "$dx" "$patch_size" sha256 "$patch_sha256" "$bps" || code=$?
    case "$code" in
      0) ;;
      3) wrong dx "That .zip does not hold $patch_name." ;;
      4) wrong dx "That .zip could not be read." ;;
      *) die "Reading the .zip failed." ;;
    esac
  elif [ "$(size_of "$dx")" != "$patch_size" ] || [ "$(sha256_of "$dx")" != "$patch_sha256" ]; then
    wrong dx "That file is not $patch_name. Other versions of the patch are not supported."
  fi
  reason="$(python_tool bps "$bps" "$rom_copy" "$dx_rom" 2>&1)" || die "${reason:-Applying the DX patch failed.}"
  [ "$bps" = "$dx" ] || rm -f "$bps"
  rom_is "$dx_rom" "$dx_rom_size" "$dx_rom_sha1" || die "Applying the DX patch did not give Mega Man World 5 DX 1.6.2."
  have_dx=1
elif [ $((want[dx] + want[dxbuster])) -gt 0 ] && [ -f "$kept_dx" ] && rom_is "$kept_dx" "$dx_rom_size" "$dx_rom_sha1"; then
  cp -f "$kept_dx" "$dx_rom"
  have_dx=1
fi
if [ -n "${named[dx]+set}" ] && [ "$have_dx" = 0 ]; then
  die "Choose the Mega Man World 5 DX patch ($(kv "$dx_identity" patch_name)) to build Mega Man V DX."
fi
build_base="${want[base]}"
build_dx=$(( have_dx && want[dx] ))

# 1c. Mega Buster Restoration: the player's patches applied to the ROM and to the DX ROM, else the patched ROMs
#     the last build kept. Either patch is taken with either option: they are told apart by their SHA-256.
buster_rom_size="$(kv "$buster_identity" rom_size)" buster_rom_sha1="$(kv "$buster_identity" rom_sha1)"
dx_buster_rom_size="$(kv "$buster_identity" dx_rom_size)" dx_buster_rom_sha1="$(kv "$buster_identity" dx_rom_sha1)"
buster_patch_for_base= buster_patch_for_dx=
for pair in "buster:$buster" "busterdx:$buster_dx"; do
  given_id="${pair%%:*}" given="${pair#*:}"
  [ -n "$given" ] || continue
  if [ ! -f "$given" ] || [ ! -r "$given" ]; then wrong "$given_id" "That file could not be opened."; fi
  hash=
  [ "$(size_of "$given")" -gt 65536 ] || hash="$(sha256_of "$given")"
  if [ "$hash" = "$(kv "$buster_identity" patch_sha256)" ]; then buster_patch_for_base="$(realpath "$given")"
  elif [ "$hash" = "$(kv "$buster_identity" dx_patch_sha256)" ]; then buster_patch_for_dx="$(realpath "$given")"
  else
    wrong "$given_id" "That file is not a Mega Buster Restoration 2.0.1 patch: $(kv "$buster_identity" patch_name) for Mega Man V or $(kv "$buster_identity" dx_patch_name) for Mega Man V DX. Other versions are not supported."
  fi
done
buster_rom="$work/rom-buster.gb" build_buster=0
if [ "${want[buster]}" = 1 ] && [ -n "$buster_patch_for_base" ]; then
  reason="$(python_tool ips "$buster_patch_for_base" "$rom_copy" "$buster_rom" 2>&1)" || die "${reason:-Applying the Mega Buster patch failed.}"
  rom_is "$buster_rom" "$buster_rom_size" "$buster_rom_sha1" || die "Applying the Mega Buster patch did not give the expected ROM."
  build_buster=1
elif [ "${want[buster]}" = 1 ] && [ -f "$kept_buster" ] && rom_is "$kept_buster" "$buster_rom_size" "$buster_rom_sha1"; then
  cp -f "$kept_buster" "$buster_rom"
  build_buster=1
elif [ -n "${named[buster]+set}" ]; then
  die "Choose the Mega Buster Restoration patch for Mega Man V ($(kv "$buster_identity" patch_name)) to build it."
fi
dx_buster_rom="$work/rom-dxbuster.gbc" build_dx_buster=0
if [ "${want[dxbuster]}" = 1 ] && [ -n "$buster_patch_for_dx" ]; then
  [ "$have_dx" = 1 ] || wrong busterdx "$(kv "$buster_identity" dx_patch_name) is for Mega Man V DX. Add the Mega Man World 5 DX patch as well."
  reason="$(python_tool ips "$buster_patch_for_dx" "$dx_rom" "$dx_buster_rom" 2>&1)" ||
    die "${reason:-Applying the Mega Buster patch for Mega Man V DX failed.}"
  rom_is "$dx_buster_rom" "$dx_buster_rom_size" "$dx_buster_rom_sha1" ||
    die "Applying the Mega Buster patch for Mega Man V DX did not give the expected ROM."
  build_dx_buster=1
elif [ "${want[dxbuster]}" = 1 ] && [ -f "$kept_dx_buster" ] && rom_is "$kept_dx_buster" "$dx_buster_rom_size" "$dx_buster_rom_sha1"; then
  cp -f "$kept_dx_buster" "$dx_buster_rom"
  build_dx_buster=1
elif [ -n "${named[dxbuster]+set}" ]; then
  die "Choose the Mega Buster Restoration patch for Mega Man V DX ($(kv "$buster_identity" dx_patch_name)) to build it."
fi
# From here what is being built is unfinished until its stamp is written again.
[ "$build_base" = 0 ] || rm -f "$stamp"
[ "$build_dx" = 0 ] || rm -f "$dx_stamp"
[ "$build_buster" = 0 ] || rm -f "$buster_stamp"
[ "$build_dx_buster" = 0 ] || rm -f "$dx_buster_stamp"
if [ $((build_dx + build_buster + build_dx_buster)) -gt 0 ]; then step 0.02 "ROM and patches verified"; else step 0.02 "ROM verified"; fi

# 2. Build tools: the system's
check_tools
step 0.03 "Using $cc, $(cmake --version | head -n 1) and SDL2 $( (pkg-config --modversion sdl2 || sdl2-config --version) 2> /dev/null | head -n 1)"
tool_args=("-DCMAKE_C_COMPILER=$cc" "-DCMAKE_CXX_COMPILER=$cxx")

run_logged() {
  local log="$1" code=0
  shift
  "$@" > "$log" 2>&1 || code=$?
  if [ "$code" != 0 ]; then
    tail -n 30 "$log"
    die "$(basename "$1") failed (exit $code). Full log: $log"
  fi
}

# 3. Recompiler framework at the pinned commit, with this project's runtime patch.
#    A release download carries it already patched, marked by .mmv-prepared.
wanted="$framework_pin $(sha256_of "$patch")"
marker="$framework/.mmv-prepared"
if [ -f "$marker" ]; then
  [ "$(trim "$(tr -d '\r' < "$marker")")" = "$wanted" ] || die "The bundled gb-recompiled does not match this version. Extract the download again."
else
  if [ ! -d "$framework/.git" ]; then
    [ "$offline" = 0 ] || die "gb-recompiled is not in this folder, and --offline downloads nothing."
    step 0.37 "Fetching gb-recompiled"
    git clone -q https://github.com/arcanite24/gb-recompiled.git "$framework" || die "git clone failed."
  fi
  if [ "$(git -C "$framework" rev-parse HEAD)" != "$framework_pin" ]; then
    [ "$offline" = 1 ] || git -C "$framework" fetch -q origin
    git -C "$framework" checkout -q "$framework_pin" || die "Could not check out gb-recompiled $framework_pin."
    clean=1
  fi
  if ! git -C "$framework" apply --reverse --check "$patch" > "$work/git-apply.log" 2>&1; then
    git -C "$framework" apply --check "$patch" > "$work/git-apply.log" 2>&1 ||
      die "Runtime patch does not apply to gb-recompiled $framework_pin. See $work/git-apply.log"
    git -C "$framework" apply "$patch" > "$work/git-apply.log" 2>&1 || die "Applying the runtime patch failed. See $work/git-apply.log"
    step 0.39 "Applied runtime patch"
  fi
fi
# A recompiler built for another folder (the game folder was moved or copied) is built again: its build files and
# the runtime it copies name that folder. So is one built with other compilers.
cache="$fw_build/CMakeCache.txt"
if [ "$clean" = 0 ] && [ -f "$cache" ]; then
  source_dir="$(sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "$cache" | head -n 1)"
  compiler="$(sed -n 's/^CMAKE_CXX_COMPILER:[A-Z]*=//p' "$cache" | head -n 1)"
  if [ -z "$source_dir" ] || [ "$(realpath -m "$source_dir")" != "$(realpath -m "$framework")" ] ||
     [ "$(basename "$compiler")" != "$(basename "$cxx")" ]; then
    clean=1
  fi
fi
[ "$clean" = 0 ] || rm -rf "$fw_build"
# The runtime copied into each generated game is always this folder's.
export GBRECOMP_RUNTIME_DIR="$framework/runtime"
step 0.40 "Building the recompiler"
[ -f "$fw_build/build.ninja" ] || run_logged "$work/framework-configure.log" cmake -G Ninja -S "$framework" -B "$fw_build" "${tool_args[@]}"
run_logged "$work/framework-build.log" ninja -C "$fw_build"
gbrecomp="$fw_build/bin/gbrecomp"

# 4-6. Recompile a ROM to C, compile it and stage the playable game. The ROM is kept beside it, so a later version
#      can rebuild without asking for it again. The stamp is written last.
version="$(trim "$(tr -d '\r' < "$root/VERSION")")"
# build_game <recompile text> <compile text> <rom> <gen> <prefix> <entry files> <define> <program> <kept> <stamp> <sha1> <from> <to>
build_game() {
  local recompile="$1" compile="$2" game_rom="$3" gen="$work/$4" prefix="$5" entries="$6" define="$7"
  local program="$8" kept="$9" game_stamp="${10}" sha1="${11}" from="${12}" to="${13}" file line entry
  step "$from" "$recompile"
  rm -rf "$gen"
  local gen_args=("$game_rom" -o "$gen" --output-prefix "$prefix")
  for file in $entries; do
    while IFS= read -r line || [ -n "$line" ]; do
      entry="$(trim "${line%%#*}")"
      [ -z "$entry" ] || gen_args+=(--add-entry-point "$entry")
    done < "$root/$file"
  done
  run_logged "$work/$4-generate.log" "$gbrecomp" "${gen_args[@]}"
  {
    printf '\ntarget_sources(%s PRIVATE "%s")\n' "$prefix" "$root/src/mmv_enhancements.c"
    [ -z "$define" ] || printf 'target_compile_definitions(%s PRIVATE %s)\n' "$prefix" "$define"
  } >> "$gen/CMakeLists.txt"

  step "$(awk -v f="$from" -v t="$to" 'BEGIN { printf "%.3f", f + (t - f) * 0.12 }')" "$compile"
  run_logged "$work/$4-configure.log" cmake -G Ninja -S "$gen" -B "$gen/build" "${tool_args[@]}"
  run_logged "$work/$4-build.log" ninja -C "$gen/build"

  mkdir -p "$out"
  [ -n "$data" ] || mkdir -p "$out/saves"
  cp -f "$gen/build/$prefix" "$out/$program.part"
  mv -f "$out/$program.part" "$out/$program"
  cp -f "$game_rom" "$kept"
  chmod 644 "$kept"
  printf '{\n    "version":  "%s",\n    "build_id":  "%s",\n    "rom_sha1":  "%s",\n    "framework":  "%s"\n}\n' \
    "$version" "$id" "$sha1" "$framework_pin" > "$game_stamp"
}
# The Mega Buster games save where the game they are made from saves: the patch keeps the password, and with it
# what the automatic save stores.
games=()
[ "$build_base" = 0 ] || games+=("Recompiling the ROM to C|Compiling the game|$rom_copy|gen|mmv|entry_points.txt||MegaManV|$kept_rom|$stamp|$rom_sha1")
[ "$build_dx" = 0 ] || games+=("Recompiling Mega Man V DX to C|Compiling Mega Man V DX|$dx_rom|gen-dx|mmvdx|entry_points_dx.txt|MMV_DX=1|MegaManVDX|$kept_dx|$dx_stamp|$dx_rom_sha1")
[ "$build_buster" = 0 ] || games+=("Recompiling Mega Man V with the Mega Buster to C|Compiling Mega Man V with the Mega Buster|$buster_rom|gen-buster|mmvbuster|entry_points.txt entry_points_buster.txt||MegaManVBuster|$kept_buster|$buster_stamp|$buster_rom_sha1")
[ "$build_dx_buster" = 0 ] || games+=("Recompiling Mega Man V DX with the Mega Buster to C|Compiling Mega Man V DX with the Mega Buster|$dx_buster_rom|gen-dxbuster|mmvdxbuster|entry_points_dx.txt entry_points_dxbuster.txt|MMV_DX=1|MegaManVDXBuster|$kept_dx_buster|$dx_buster_stamp|$dx_buster_rom_sha1")
done_list=()
for ((i = 0; i < ${#games[@]}; i++)); do
  IFS='|' read -r -a game <<< "${games[$i]}"
  from="$(awk -v i=$i -v n=${#games[@]} 'BEGIN { printf "%.3f", 0.60 + 0.40 * i / n }')"
  to="$(awk -v i=$i -v n=${#games[@]} 'BEGIN { printf "%.3f", 0.60 + 0.40 * (i + 1) / n }')"
  build_game "${game[@]}" "$from" "$to"
  done_list+=("$out/${game[7]}")
done
rm -f "$rom_copy" "$dx_rom" "$buster_rom" "$dx_buster_rom"
step 1.0 "Done: $(IFS=','; printf '%s' "${done_list[*]}" | sed 's/,/, /g')"
