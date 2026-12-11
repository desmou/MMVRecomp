# Mega Man V Recomp

[![Version 0.1.0](https://img.shields.io/badge/version-0.1.0-blue)](release/notes-0.1.0.md)
[![GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)

**Mega Man V** for Game Boy runs natively on Windows using a copy you build from your own ROM, with optional enhancements: no sprite flicker, no slowdown, weapon quick-switch and automatic save. It is built on [GB Recompiled](https://github.com/arcanite24/gb-recompiled). [0.1.0 release notes](release/notes-0.1.0.md)

> **Mega Man V (USA) ROM required.** Use `Mega Man V (USA) (SGB Enhanced).gb`, 524,288 bytes, CRC32 `72e6d21d`, SHA-1 `9a7da0e4d3f49e4a0b94e85cd64e28a687d81260`. This repository contains no game data and no code generated from it. The build runs on your computer from your own copy.

This is an early version. The opening and the start of the first stage are tested; the rest of the game is not yet. See [Status](#status).

## What you need

- A 64-bit Intel or AMD PC running Windows 10 or later.
- [Git](https://git-scm.com/), [CMake](https://cmake.org/), [Ninja](https://ninja-build.org/) and clang with the MinGW target, all on your PATH. [llvm-mingw](https://github.com/mstorsjo/llvm-mingw) provides clang.
- An internet connection for the first build, which fetches GB Recompiled and SDL2.

## Build

```powershell
git clone https://github.com/desmou/MMVRecomp.git
cd MMVRecomp
powershell -ExecutionPolicy Bypass -File scripts\build.ps1 -Rom "C:\path\to\Mega Man V (USA) (SGB Enhanced).gb"
```

The script checks the ROM, fetches GB Recompiled and SDL2 at the versions in `framework_pins.txt`, applies this project's runtime patch, translates the ROM to C, compiles it, and writes the game to `build\MegaManV.exe`. Without `-Rom` it uses the first `.gb` file in this folder or its parent. A full build takes about a minute.

The executable embeds the ROM, so do not share the `build` or `work` folders.

**Using RecompLauncher.** In RecompLauncher, enable **Settings → Developers → Developer tools**, then choose **Add a build** and select your clone of this repository. In Easy Setup, choose your ROM and start the build. The game page offers the three enhancement settings. The build tools above are still needed. This has been tested by running the setup and start steps directly, not inside RecompLauncher.

## Play

Run `scripts\launcher_play.cmd`. It starts `build\MegaManV.exe` and keeps saves in `build\saves`. If you start the executable directly, saves go beside it.

| Action | Key |
| --- | --- |
| D-pad | Arrow keys or W/A/S/D |
| A (jump) | Z or J |
| B (shoot) | X or K |
| Start | Enter |
| Select | Backspace or Right Shift |
| Previous / next weapon | Q / E |
| Fast forward | Tab |
| Quick save / quick load | F5 / F8 |
| Settings and key remapping | F10 or Escape |

Controllers work without setup. The shoulder buttons switch weapons.

## Enhancements

| Enhancement | What it does | Turn it off |
| --- | --- | --- |
| No sprite flicker | Draws every sprite on a scanline, not only the first ten the hardware allows. | Settings (F10) |
| No slowdown | When the game is still working on a frame as the screen finishes drawing, hardware time is held until it is done, so the frame is not dropped. Loading between scenes is also shorter. | Settings (F10) |
| Weapon quick-switch | Previous / next weapon selects the next weapon you own without opening the menu. It works whenever the game would let you open the weapon menu. | Do not press it |
| Automatic save | Progress is written to `MegaManV.autosave` in the save folder as it changes. To continue, choose **PASS WORD** on the title screen: the grid is already filled in, so press Start. | Set `MMV_AUTOSAVE=0` |

Automatic save stores exactly what a password stores: bosses beaten, items and P-chips. It does not store your position inside a stage; use save states (F5 / F8) for that. If a new game overwrites a save with more bosses beaten, the old one is kept as `MegaManV.autosave.bak`.

With both settings off and `MMV_AUTOSAVE=0`, the game behaves exactly as the unmodified recompilation.

## Test

```powershell
powershell -ExecutionPolicy Bypass -File scripts\test.ps1
```

The script runs four headless checks and compares frame hashes:

1. **Original behaviour.** Intro, title, opening scenes and the start of the first stage with every enhancement off. 13 of these 14 frames are pixel-identical to PyBoy; the other is the same picture one frame apart, during a scene transition.
2. **Sprite limit.** The same route with all but one sprite per line drawn by the new code path. The frames must not change.
3. **No slowdown.** The same route with slowdown removal on. Each recorded frame was matched to a PyBoy frame from slightly later in the original timeline.
4. **Save and weapons.** A saved game pre-fills the password screen, the game accepts it, and quick-switch then selects each of five owned weapons in turn.

## Status

- All four test routes run entirely in recompiled code, with no interpreter fallback.
- Audio plays. It has not been compared against a reference.
- Only the opening, the password screen and the start of the first stage have been exercised. Later stages may reach code the static scan missed; the runtime then falls back to its interpreter, and `--report-interpreter-hotspots` lists the addresses to add to `entry_points.txt`.
- No scene with more than ten sprites on a line, and no slowdown during action, has been captured yet, so those two enhancements are verified by construction and on loading screens, not in a busy fight.
- Quick-switch has not been tried during a boss fight or in the final stages.
- The settings checkboxes and the new key and controller bindings compile and load but have not been exercised by hand.
- RecompLauncher setup has been tested by running its setup and start steps directly. It has not been tested inside RecompLauncher.
- Windows x64 only.
- Super Game Boy borders and palettes are not shown. The game runs as on an original Game Boy.

## How the enhancements work

`patches/gb-recompiled-runtime.patch` adds to the runtime: the two display and timing options, two bindable actions, and three hooks (on HALT, on a jump to a reserved trap address, and once per frame). `src/mmv_enhancements.c` uses them. At the game's per-frame wait it swaps the return address for the trap address, then pushes a chain of return addresses so the game runs its own weapon-change, HUD and password routines before resuming. No game code or data is stored in this repository; the file contains only addresses.

Environment variables, mainly for testing: `MMV_NO_SPRITE_FLICKER`, `MMV_NO_SLOWDOWN` and `MMV_AUTOSAVE` take `0` or `1`; `MMV_DEBUG=1` logs each distinct wait site the game reaches.

## Layout

| Path | Contents |
| --- | --- |
| `scripts/build.ps1` | Builds the game from a ROM |
| `scripts/test.ps1` | Frame-hash regression tests |
| `src/mmv_enhancements.c` | Weapon quick-switch and automatic save |
| `patches/` | Runtime patch applied to GB Recompiled at build time, with the upstream license |
| `tests/` | Input routes, expected frame hashes and a sample save |
| `recomplauncher.json`, `scripts/launcher_*` | RecompLauncher profile, with its setup and start steps |
| `release/` | Release notes |
| `entry_points.txt` | Extra code entry points for the analyzer |
| `framework_pins.txt` | Pinned gb-recompiled commit and SDL2 version |
| `rom_identity.txt` | Checksums of the supported ROM |
| `gb-recompiled/`, `deps/`, `work/`, `build/` | Fetched and generated locally; not tracked |

## License and credits

Copyright © 2026 desmou. This project's own files, including the lines its runtime patch adds, are licensed under the GNU General Public License, version 3 only ([LICENSE](LICENSE)). If you distribute a modified version, you must publish its source under the same license. [THIRD_PARTY.md](THIRD_PARTY.md) lists the components it builds on, which keep their own licenses.

Game Boy and Mega Man are trademarks of their owners. This project is not affiliated with Nintendo or Capcom.
