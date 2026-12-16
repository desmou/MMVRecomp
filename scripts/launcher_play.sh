#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 desmou
#
# Starts a game built by scripts/build.sh, with its saves in build/saves: scripts/launcher_play.cmd on Linux.
# For a source checkout; a release download has MegaManVRecomp for this.
# Options: --dx (plays Mega Man V DX)  --buster (plays with Mega Buster Restoration)
#          --flicker-fix-on|off  --slowdown-fix-on|off  --autosave-on|off  --rumble-on|off
#          --rumble-low|medium|high
# Anything else is passed to the game.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dx= buster= extra=()
for arg in "$@"; do
  case "$arg" in
    --dx) dx=DX ;;
    --buster) buster=Buster ;;
    --flicker-fix-on) export MMV_NO_SPRITE_FLICKER=1 ;;
    --flicker-fix-off) export MMV_NO_SPRITE_FLICKER=0 ;;
    --slowdown-fix-on) export MMV_NO_SLOWDOWN=1 ;;
    --slowdown-fix-off) export MMV_NO_SLOWDOWN=0 ;;
    --autosave-on) export MMV_AUTOSAVE=1 ;;
    --autosave-off) export MMV_AUTOSAVE=0 ;;
    --rumble-on) export MMV_RUMBLE=1 ;;
    --rumble-off) export MMV_RUMBLE=0 ;;
    --rumble-low|--rumble-medium|--rumble-high) export MMV_RUMBLE_STRENGTH="${arg#--rumble-}" ;;
    *) extra+=("$arg") ;;
  esac
done
game="$root/build/MegaManV$dx$buster"
if [ ! -x "$game" ]; then
  if [ -n "$buster" ] && [ -n "$dx" ]; then
    echo "Mega Man V DX with Mega Buster Restoration has not been built yet. Run scripts/build.sh with --buster-dx and switch_buster_dx_v201.ips first."
  elif [ -n "$buster" ]; then
    echo "Mega Man V with Mega Buster Restoration has not been built yet. Run scripts/build.sh with --buster and switch_buster_v201.ips first."
  elif [ -n "$dx" ]; then
    echo "Mega Man V DX has not been built yet. Run scripts/build.sh with --dx and the Mega Man World 5 DX patch first."
  else
    echo "The game has not been built yet. Run scripts/build.sh with your ROM first."
  fi
  exit 1
fi
mkdir -p "$root/build/saves"
exec "$game" --save-dir "$root/build/saves" ${extra[@]+"${extra[@]}"}
