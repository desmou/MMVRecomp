# Mega Man V Recomp

[![Latest release](https://img.shields.io/github/v/release/desmou/MMVRecomp?include_prereleases&label=release&color=blue)](https://github.com/desmou/MMVRecomp/releases)
[![GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)

<a href="https://recomplauncher.com"><picture><source media="(prefers-color-scheme: dark)" srcset="https://recomplauncher.com/assets/press/launcher/badge-light.svg"><img alt="Get it on RecompLauncher" src="https://recomplauncher.com/assets/press/launcher/badge-dark.svg" height="48"></picture></a>

**Mega Man V** for Game Boy runs natively on Windows using a copy you build from your own ROM, with optional enhancements: no sprite flicker, no slowdown, weapon quick-switch and automatic save. It is built on [GB Recompiled](https://github.com/arcanite24/gb-recompiled). [Download the latest release](https://github.com/desmou/MMVRecomp/releases) · [0.3.0 release notes](release/notes-0.3.0.md)

> **Mega Man V (USA) ROM required.** Use `Mega Man V (USA) (SGB Enhanced).gb`, 524,288 bytes, CRC32 `72e6d21d`, SHA-1 `9a7da0e4d3f49e4a0b94e85cd64e28a687d81260`. The download contains no game data and no code generated from it. The launcher builds the game on your computer from your own copy.

This is an early version. The opening and the start of the first stage are tested; the rest of the game is not yet. See [Status](#status).

## What you need

A 64-bit Intel or AMD PC running Windows 10 or later, a writable folder with about 1.5 GB free, and an internet connection for the first build.

## Set it up

1. Extract the download into a writable folder with a short path, such as `C:\Games`.
2. Open **MegaManVRecomp** and click **Choose ROM…**. The launcher checks that the file is the USA release. A `.zip` that holds the ROM works too.
3. Wait for the build. The first one downloads about 210 MB of build tools and SDL2, and takes a few minutes. Later builds take about a minute.
4. Click **Play**.

After that, open **MegaManVRecomp** and click **Play**. The launcher has four pages:

| Page | What it holds |
| --- | --- |
| Home | The current state and the build's progress. |
| Enhancements | Switches for No sprite flicker, No slowdown and Automatic save. |
| Controls | The default keyboard and controller bindings. |
| Build & saves | Choose a different ROM, rebuild, open the build log, open the saves folder. |

Saves are in `build\saves`. If a build fails, **Build & saves → Open build log** shows why.

The launcher is not signed, so Windows may show a SmartScreen prompt the first time you open it.

The built game embeds your ROM, and the `build` folder keeps a copy of it for later rebuilds, so do not share the `build` or `work` folders.

### RecompLauncher

Every download has a `recomplauncher.json` beside **MegaManVRecomp**, so [RecompLauncher](https://recomplauncher.com) can install the game, ask for your ROM, build it and start it. The game's page there has the enhancement switches and the window mode. Setup has one tick, **Download the build tools**: leave it on unless CMake, Ninja and clang are already on your PATH.

Under RecompLauncher everything the game and its setup write goes in the game's `recompdata` folder, described in [One data folder](#one-data-folder). **Clear build tools** on the game's page frees about 1 GB; the game still plays, and the tools are downloaded again when a new version needs a rebuild.

To try it before the project is listed, enable **Settings → Developers → Developer tools** in RecompLauncher, choose **Add a build** and select the extracted folder.

This has been tested by running the setup and play steps with the arguments and environment RecompLauncher gives them, not inside RecompLauncher.

### Without a window

```text
MegaManVRecomp.exe --prepare [--game=<ROM or .zip>] [--fetch-tools] [--rebuild]
MegaManVRecomp.exe --play [--fullscreen|--windowed] [options for the game]
```

`--prepare` builds with no window and prints `progress <0..1> <text>` lines. When the game is already built from this version it prints `progress 1 Already built` and stops. Without `--game` it builds from the ROM the last build kept. It downloads the build tools and SDL2 only with `--fetch-tools`. A file that is not the right ROM gets `wrong-input game <reason>` and exit code 3.

`--play` starts the game, waits for it and returns its exit code. Its own codes are 64 (not built yet), 65 (the game could not be started) and 66 (the folder's name has letters the PC cannot pass on to the game). When `RECOMPLAUNCHER_MODE` is `bigpicture` the game opens in full screen unless `--windowed` says otherwise.

### One data folder

`--data <folder>` on any of the launcher's command lines, or the `RECOMPLAUNCHER_DATA` or `MMV_DATA_DIR` environment variable, names one folder for everything the launcher and the game write:

| In the data folder | Contents |
| --- | --- |
| `build` | The built game, the copy of your ROM it was built from, and `launcher-build.json` |
| `saves` | `MegaManV.autosave` and save states |
| `settings` | `runtime_prefs.ini` (the game's F10 settings and key bindings) and `launcher.ini` (Automatic save) |
| `logs` | `build.log` from the last build; `game.log` from the last run, with the two before it |
| `cache` | Downloaded build tools, SDL2 and build files. Safe to delete |

Without one, the launcher keeps the 0.2.0 layout: `build`, `work`, `deps` and `toolchain` beside it, saves in `build\saves`, and the settings in `%APPDATA%\MegaManVRecomp`.

## Build from source

You need [Git](https://git-scm.com/). CMake, Ninja and clang with the MinGW target are used from your PATH if present; with `-FetchTools` the script downloads a pinned build-tool pack into `toolchain\` instead.

```powershell
git clone https://github.com/desmou/MMVRecomp.git
cd MMVRecomp
powershell -ExecutionPolicy Bypass -File scripts\build.ps1 -FetchTools -Rom "C:\path\to\Mega Man V (USA) (SGB Enhanced).gb"
```

The script checks the ROM, fetches GB Recompiled and SDL2 at the versions in `framework_pins.txt`, applies this project's runtime patch, translates the ROM to C, compiles it, and writes the game to `build\MegaManV.exe`. Every download is checked against a pinned SHA-256. `-Rom` takes the `.gb` file or a `.zip` that holds it. Without `-Rom` the script uses the copy the last build kept, else the first `.gb` file in this folder or its parent.

Start the game with `scripts\launcher_play.cmd`, which keeps saves in `build\saves`. If you start `build\MegaManV.exe` directly, saves go beside it.

`scripts\package.ps1` compiles the launcher and writes the release download and `SHA256SUMS` to `dist\`.

## Play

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
| No sprite flicker | Draws every sprite on a scanline, not only the first ten the hardware allows. | Launcher, or F10 during play |
| No slowdown | When the game is still working on a frame as the screen finishes drawing, hardware time is held until it is done, so the frame is not dropped. Loading between scenes is also shorter. | Launcher, or F10 during play |
| Weapon quick-switch | Previous / next weapon selects the next weapon you own without opening the menu. It works whenever the game would let you open the weapon menu. | Do not press it |
| Automatic save | Progress is written to `MegaManV.autosave` in the save folder as it changes. To continue, choose **PASS WORD** on the title screen: the grid is already filled in, so press Start. | Launcher, or set `MMV_AUTOSAVE=0` |

Automatic save stores exactly what a password stores: bosses beaten, items and P-chips. It does not store your position inside a stage; use save states (F5 / F8) for that. If a new game overwrites a save with more bosses beaten, the old one is kept as `MegaManV.autosave.bak`.

With all three off, the game behaves exactly as the unmodified recompilation.

The launcher's first two switches edit the game's own preferences file, `%APPDATA%\MegaManVRecomp\runtime\runtime_prefs.ini`, which the F10 menu also edits. The launcher keeps the Automatic save switch in `%APPDATA%\MegaManVRecomp\launcher.ini` and passes it to the game when it starts it. With [one data folder](#one-data-folder), both files are in its `settings` folder instead, and RecompLauncher's switches edit the same two files.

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
- The launcher's build, rebuild, settings and Play steps are tested, including on a folder with no build tools installed. Its file dialog is the standard Windows one and was not driven by the tests.
- `recomplauncher.json` passes RecompLauncher's schema. The setup and play steps are tested with the arguments and environment RecompLauncher gives them: a wrong file, a zipped ROM, a build that is already current, a rebuild without the ROM after a new version, a setup that was cancelled halfway, and the settings files. None of it has been tested inside RecompLauncher.
- With a data folder, the game reads its settings from that folder; this is tested. Writing them there from the F10 menu uses the same path and has not been exercised by hand.
- Windows x64 only. Setup needs Windows PowerShell, so it is not expected to work through Proton or Wine on Linux; that is untested.
- Super Game Boy borders and palettes are not shown. The game runs as on an original Game Boy.

## How the enhancements work

`patches/gb-recompiled-runtime.patch` adds to the runtime: the two display and timing options, two bindable actions, and three hooks (on HALT, on a jump to a reserved trap address, and once per frame). `src/mmv_enhancements.c` uses them. At the game's per-frame wait it swaps the return address for the trap address, then pushes a chain of return addresses so the game runs its own weapon-change, HUD and password routines before resuming. No game code or data is stored in this repository; the file contains only addresses.

Environment variables, mainly for testing: `MMV_NO_SPRITE_FLICKER`, `MMV_NO_SLOWDOWN` and `MMV_AUTOSAVE` take `0` or `1`; `MMV_DEBUG=1` logs each distinct wait site the game reaches.

## Layout

| Path | Contents |
| --- | --- |
| `scripts/build.ps1` | Builds the game from a ROM |
| `scripts/test.ps1` | Frame-hash regression tests |
| `scripts/package.ps1` | Builds the launcher and the release download |
| `launcher/` | The launcher's source, manifest, icon and icon script |
| `src/mmv_enhancements.c` | Weapon quick-switch and automatic save |
| `patches/` | Runtime patch applied to GB Recompiled at build time, with the upstream license |
| `tests/` | Input routes, expected frame hashes and a sample save |
| `recomplauncher.json` | RecompLauncher profile; its setup and play steps are the launcher's `--prepare` and `--play` |
| `scripts/launcher_play.cmd` | Starts a game built from a source checkout |
| `release/` | Release notes |
| `entry_points.txt` | Extra code entry points for the analyzer |
| `framework_pins.txt` | Pinned gb-recompiled commit and SDL2 version |
| `rom_identity.txt` | Checksums of the supported ROM |
| `gb-recompiled/`, `deps/`, `toolchain/`, `work/`, `build/`, `dist/` | Fetched and generated locally; not tracked |

## License and credits

Copyright © 2026 desmou. This project's own files, including the lines its runtime patch adds, are licensed under the GNU General Public License, version 3 only ([LICENSE](LICENSE)). If you distribute a modified version, you must publish its source under the same license. [THIRD_PARTY.md](THIRD_PARTY.md) lists the components it builds on, which keep their own licenses.

Game Boy and Mega Man are trademarks of their owners. This project is not affiliated with Nintendo or Capcom.
