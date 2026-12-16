#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 desmou
#
# Headless regression tests on Linux: what scripts/test.ps1 does on Windows, with the same routes and the same
# expected results. Each replays an input script and compares frame hashes, or the rumbles the game asks for.
#   scripts/test.sh [--record] [--build <folder>] [--work <folder>]
# --record rewrites the expected results from the current build. --build names the folder that holds the built
# games (build/ in this project unless given); --work the folder the runs write in (work/ unless given).
# Each run gets a data folder of its own, so no player's settings can change the result.
if [ -z "${BASH_VERSION:-}" ] || [ "${BASH_VERSINFO:-0}" -lt 4 ]; then
  echo "scripts/test.sh needs bash 4 or newer" >&2; exit 1
fi
set -euo pipefail
export LC_ALL=C

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
record=0 build="$root/build" work="$root/work"
while [ $# -gt 0 ]; do
  case "$1" in
    --record) record=1 ;;
    --build) build="${2:?--build needs a folder}"; shift ;;
    --build=*) build="${1#*=}" ;;
    --work) work="${2:?--work needs a folder}"; shift ;;
    --work=*) work="${1#*=}" ;;
    *) echo "unknown option $1. Use scripts/test.sh [--record] [--build <folder>] [--work <folder>]" >&2; exit 2 ;;
  esac
  shift
done
build="$(realpath -m "$build")" work="$(realpath -m "$work")"
exe="$build/MegaManV" dx_exe="$build/MegaManVDX" buster_exe="$build/MegaManVBuster" dx_buster_exe="$build/MegaManVDXBuster"
[ -x "$exe" ] || { echo "Build first: scripts/build.sh (no game in $build)" >&2; exit 1; }
tests="$root/tests"
failed=0
# The one line of an input or actions file, as test.ps1 reads it (trimmed).
line_of() { tr -d '\r\n' < "$tests/$1"; }

# Runs a game headless in a fresh folder. run_game <dir> <game> <environment...> -- <game's arguments...>
run_game() {
  local dir="$1" game="$2" environment=()
  shift 2
  while [ "$1" != -- ]; do environment+=("$1"); shift; done
  shift
  local code=0
  (cd "$dir" && env -u RECOMPLAUNCHER_DATA MMV_DATA_DIR="$dir/data" "${environment[@]}" SDL_AUDIODRIVER=dummy \
     "$game" "$@" > "$dir/run.log" 2>&1) || code=$?
  [ "$code" = 0 ] || { echo "game exited with code $code. See $dir/run.log" >&2; return 1; }
}

# route <name> <input> <frames file> <save to start from or -> <game> <save name> <fixed 0|1> <saved after or -> [VAR=value...]
# fixed: the expected frames belong to another game's test, so --record leaves them alone.
# saved after: what the automatic save must hold when the run ends (its second line).
route() {
  local name="$1" input="$2" frames_file="$3" autosave="$4" game="$5" save_name="$6" fixed="$7" saved_after="$8"
  shift 8
  local dir="$work/test-$name" frames=() expected=() last=0 line f h
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    [[ "$line" =~ ^([0-9]+)=([0-9A-Fa-f]+)$ ]] || continue
    frames+=("${BASH_REMATCH[1]}"); expected+=("${BASH_REMATCH[2]^^}")
    (( BASH_REMATCH[1] > last )) && last="${BASH_REMATCH[1]}"
  done < "$tests/$frames_file"
  rm -rf "$dir"; mkdir -p "$dir"
  [ "$autosave" = - ] || cp "$tests/$autosave" "$dir/$save_name"
  run_game "$dir" "$game" "$@" -- --headless --no-audio --limit-frames "$last" --input "$(line_of "$input")" \
    --dump-frames "$(IFS=,; printf '%s' "${frames[*]}")" --screenshot-prefix t --save-dir "$dir" --report-interpreter-hotspots ||
    { echo "FAIL $name"; failed=$((failed + 1)); return 0; }
  declare -A actual=()
  while IFS= read -r line; do
    [[ "$line" =~ Frame\ ([0-9]+)\ hash:\ ([0-9A-F]+) ]] && actual[${BASH_REMATCH[1]}]="${BASH_REMATCH[2]}"
  done < "$dir/run.log"
  if [ "$record" = 1 ] && [ "$fixed" = 0 ]; then
    { grep -E '^#' "$tests/$frames_file" | tr -d '\r' || true
      for f in "${frames[@]}"; do printf '%s=%s\n' "$f" "${actual[$f]:-}"; done; } > "$dir/frames.new"
    mv -f "$dir/frames.new" "$tests/$frames_file"
    echo "RECORDED $name (${#frames[@]} frames)"
    return 0
  fi
  local bad=0
  for ((i = 0; i < ${#frames[@]}; i++)); do
    f="${frames[$i]}" h="${actual[${frames[$i]}]:-}"
    [ "$h" = "${expected[$i]}" ] || { bad=$((bad + 1)); echo "  $name frame $f expected ${expected[$i]} got ${h:-nothing}"; }
  done
  line="$(grep -m 1 '^\[INTERP\] Summary' "$dir/run.log" || true)"
  [ -z "$line" ] || echo "  $name $line"
  if [ "$saved_after" != - ]; then
    local kept=
    [ -f "$dir/$save_name" ] && kept="$(sed -n '2p' "$dir/$save_name" | tr -d '\r')"
    [ "$kept" = "$saved_after" ] || { bad=$((bad + 1)); echo "  $name automatic save holds '$kept', expected '$saved_after'"; }
  fi
  if [ "$bad" -gt 0 ]; then failed=$((failed + 1)); echo "FAIL $name ($bad of ${#frames[@]} frames differ)"
  else echo "PASS $name (${#frames[@]} frames)"
  fi
}

# Rumble: replays a route and compares the rumbles the game asked for, with their frames, lengths and motor
# strengths, against the expected list. No controller is needed: they are logged.
# rumble <name> <input> <expected file> <game> <save name> <fixed 0|1> [last frame] [strength]
rumble() {
  local name="$1" input="$2" expected_file="$3" game="$4" save_name="$5" fixed="$6" last="${7:-4300}" strength="${8:-medium}"
  local dir="$work/test-$name" expected actual
  rm -rf "$dir"; mkdir -p "$dir"
  cp "$tests/route2.autosave" "$dir/$save_name"
  expected="$(tr -d '\r' < "$tests/$expected_file" | grep -E '^[0-9]' || true)"
  run_game "$dir" "$game" MMV_NO_SLOWDOWN=0 MMV_AUTOSAVE=1 MMV_NO_SPRITE_FLICKER=0 MMV_RUMBLE=1 MMV_RUMBLE_STRENGTH="$strength" MMV_DEBUG=1 \
    -- --headless --no-audio --limit-frames "$last" --input "$(line_of "$input")" --save-dir "$dir" ||
    { echo "FAIL $name"; failed=$((failed + 1)); return 0; }
  actual="$(sed -nE 's/^\[MMV\] rumble ([^ ]+) frame=([0-9]+) ms=([0-9]+) low=([[:alnum:]_]+) high=([[:alnum:]_]+).*/\2 \1 \3 \4 \5/p' "$dir/run.log")"
  local count=0
  [ -z "$actual" ] || count="$(printf '%s\n' "$actual" | wc -l)"
  if [ "$record" = 1 ] && [ "$fixed" = 0 ]; then
    { grep -E '^#' "$tests/$expected_file" | tr -d '\r' || true; [ -z "$actual" ] || printf '%s\n' "$actual"; } > "$dir/expected.new"
    mv -f "$dir/expected.new" "$tests/$expected_file"
    echo "RECORDED $name ($count rumbles)"
    return 0
  fi
  if [ "$actual" = "$expected" ]; then echo "PASS $name ($count rumbles)"; return 0; fi
  failed=$((failed + 1))
  echo "  $name expected: $(printf '%s' "$expected" | paste -sd, | sed 's/,/, /g')"
  echo "  $name got:      $(printf '%s' "$actual" | paste -sd, | sed 's/,/, /g')"
  echo "FAIL $name"
}

# Every case sets all three switches, so a saved setting cannot change the result.
plain=(MMV_NO_SLOWDOWN=0 MMV_AUTOSAVE=0 MMV_NO_SPRITE_FLICKER=0)
weapons=(MMV_NO_SLOWDOWN=1 MMV_AUTOSAVE=1 MMV_NO_SPRITE_FLICKER=1)
bought=0300000000000100000000030000
# 1. Unmodified behaviour: hashes come from a build pixel-checked against PyBoy.
route original route1.input route1.frames - "$exe" MegaManV.autosave 0 - "${plain[@]}"
# 2. Sprite-limit removal must not change a scene that never exceeds the limit, even when all but one sprite per
#    line go through the extra-sprite path.
route sprites route1.input route1.frames - "$exe" MegaManV.autosave 0 - MMV_NO_SLOWDOWN=0 MMV_AUTOSAVE=0 MMV_NO_SPRITE_FLICKER=1 MMV_TEST_SPRITE_SELECT_LIMIT=1
# 3. Slowdown removal: same route, frames arrive sooner.
route no-slowdown route1.input route1-noslowdown.frames - "$exe" MegaManV.autosave 0 - MMV_NO_SLOWDOWN=1 MMV_AUTOSAVE=0 MMV_NO_SPRITE_FLICKER=1
# 4. Automatic save pre-fills the password screen; then every owned weapon is selected in turn with quick-switch.
route save-and-weapons route2.input route2.frames route2.autosave "$exe" MegaManV.autosave 0 - "${weapons[@]}" MMV_TEST_ACTIONS="$(line_of route2.actions)"
# 5. Rumble: a charged shot, then three hits, each followed by Mega Man being destroyed. The frames are those at
#    which PyBoy requests the same sounds. Then a route that destroys enemies, compared only with earlier runs,
#    and the first route at the High and Low strengths.
rumble rumble rumble.input rumble.expected "$exe" MegaManV.autosave 0
rumble rumble-enemies rumble-enemies.input rumble-enemies.expected "$exe" MegaManV.autosave 0 3700
rumble rumble-high rumble.input rumble-high.expected "$exe" MegaManV.autosave 0 4300 high
rumble rumble-low rumble.input rumble-low.expected "$exe" MegaManV.autosave 0 4300 low

# Mega Man V DX, when it has been built (scripts/build.sh --dx <patch>): the same checks on its own routes. Its
# saved progress is in MegaManVDX.autosave.
if [ -x "$dx_exe" ]; then
  route dx-original dx-route1.input dx-route1.frames - "$dx_exe" MegaManVDX.autosave 0 - "${plain[@]}"
  route dx-sprites dx-route1.input dx-route1.frames - "$dx_exe" MegaManVDX.autosave 0 - MMV_NO_SLOWDOWN=0 MMV_AUTOSAVE=0 MMV_NO_SPRITE_FLICKER=1 MMV_TEST_SPRITE_SELECT_LIMIT=1
  route dx-no-slowdown dx-route1.input dx-route1-noslowdown.frames - "$dx_exe" MegaManVDX.autosave 0 - MMV_NO_SLOWDOWN=1 MMV_AUTOSAVE=0 MMV_NO_SPRITE_FLICKER=1
  route dx-save-and-weapons dx-route2.input dx-route2.frames route2.autosave "$dx_exe" MegaManVDX.autosave 0 - "${weapons[@]}" MMV_TEST_ACTIONS="$(line_of dx-route2.actions)"
  rumble dx-rumble dx-rumble.input dx-rumble.expected "$dx_exe" MegaManVDX.autosave 0
else
  echo "SKIP Mega Man V DX: not built. Build it with scripts/build.sh --dx <patch>."
fi

# Mega Buster Restoration, when it has been built (scripts/build.sh --buster <patch>). Until the Mega Buster Mk II
# is bought the game must play exactly as it does without the patch, so the first checks use the unpatched game's
# results. The third buys the Mk II in Dr. Light's lab, switches to it on the pause screen, fires it, and goes
# round the weapons with quick-switch. The automatic save must then hold the purchase: 3 P-chips left and the Mk II
# flag set.
if [ -x "$buster_exe" ]; then
  route buster-original route1.input route1.frames - "$buster_exe" MegaManV.autosave 1 - "${plain[@]}"
  route buster-save-and-weapons route2.input route2.frames route2.autosave "$buster_exe" MegaManV.autosave 1 - "${weapons[@]}" MMV_TEST_ACTIONS="$(line_of route2.actions)"
  route buster-mk2 buster-route.input buster-route.frames route2.autosave "$buster_exe" MegaManV.autosave 0 "$bought" MMV_NO_SLOWDOWN=0 MMV_AUTOSAVE=1 MMV_NO_SPRITE_FLICKER=0 MMV_TEST_ACTIONS="$(line_of buster-route.actions)"
  rumble buster-rumble rumble.input rumble.expected "$buster_exe" MegaManV.autosave 1
  rumble buster-rumble-enemies rumble-enemies.input rumble-enemies.expected "$buster_exe" MegaManV.autosave 1 3700
else
  echo "SKIP Mega Buster Restoration: not built. Build it with scripts/build.sh --buster <patch>."
fi
if [ -x "$dx_buster_exe" ]; then
  route dx-buster-original dx-route1.input dx-route1.frames - "$dx_buster_exe" MegaManVDX.autosave 1 - "${plain[@]}"
  route dx-buster-save-and-weapons dx-route2.input dx-route2.frames route2.autosave "$dx_buster_exe" MegaManVDX.autosave 1 - "${weapons[@]}" MMV_TEST_ACTIONS="$(line_of dx-route2.actions)"
  route dx-buster-mk2 dx-buster-route.input dx-buster-route.frames route2.autosave "$dx_buster_exe" MegaManVDX.autosave 0 "$bought" MMV_NO_SLOWDOWN=0 MMV_AUTOSAVE=1 MMV_NO_SPRITE_FLICKER=0 MMV_TEST_ACTIONS="$(line_of dx-buster-route.actions)"
  rumble dx-buster-rumble dx-rumble.input dx-rumble.expected "$dx_buster_exe" MegaManVDX.autosave 1
else
  echo "SKIP Mega Buster Restoration for Mega Man V DX: not built. Build it with scripts/build.sh --buster-dx <patch>."
fi

if [ "$failed" -gt 0 ]; then echo "$failed test(s) failed." >&2; exit 1; fi
[ "$record" = 1 ] || echo "All tests passed."
