# Mega Man V Recomp

[![Latest release](https://img.shields.io/github/v/release/desmou/MMVRecomp?include_prereleases&label=release&color=blue)](https://github.com/desmou/MMVRecomp/releases)
[![GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)

<a href="https://recomplauncher.com"><picture><source media="(prefers-color-scheme: dark)" srcset="https://recomplauncher.com/assets/press/launcher/badge-light.svg"><img alt="Get it on RecompLauncher" src="https://recomplauncher.com/assets/press/launcher/badge-dark.svg" height="48"></picture></a>

**Mega Man V** for Game Boy runs natively on Windows, and experimentally on Linux, using a copy you build from your own ROM, with optional enhancements: no sprite flicker, no slowdown, weapon quick-switch, automatic save and controller rumble. It is built on [GB Recompiled](https://github.com/arcanite24/gb-recompiled). It can also play **Mega Man V DX**, the full-color version made by the [Mega Man World 5 DX](https://www.marcrobledo.com/game-boy/mega-man-world-5-dx/) patch by Kensu William and Marc Max; see [Mega Man V DX](#mega-man-v-dx). Either game can also be played with [Mega Buster Restoration](https://github.com/tonyjih/Mega-Man-World-5-Mega-Buster-Restoration) by Tony Jih, which restores the Mega Buster as a second main weapon; see [Mega Buster Restoration](#mega-buster-restoration). [Download the latest release](https://github.com/desmou/MMVRecomp/releases) · [0.6.1 release notes](release/notes-0.6.1.md)

> **Mega Man V (USA) ROM required.** Use `Mega Man V (USA) (SGB Enhanced).gb`, 524,288 bytes, CRC32 `72e6d21d`, SHA-1 `9a7da0e4d3f49e4a0b94e85cd64e28a687d81260`. The download contains no game data, no patch and no code generated from either. The launcher builds the game on your computer from your own copy.

This is an early version. The opening and the start of the first stage are tested; the rest of the game is not yet. See [Status](#status).

## What you need

A 64-bit Intel or AMD PC running Windows 10 or later, a writable folder with about 1.5 GB free, and an internet connection for the first build.

On Linux (experimental): a 64-bit Intel or AMD PC, about 1.5 GB free, and your distribution's packages of a C and C++ compiler (clang or GCC), CMake 3.20 or newer, Ninja, Python 3 and the SDL2 development files. See [Linux](#linux-experimental).

## Set it up

1. Extract the download into a writable folder with a short path, such as `C:\Games`.
2. Open **MegaManVRecomp** and click **Choose ROM…**. The launcher checks that the file is the USA release. A `.zip` that holds the ROM works too.
3. Wait for the build. The first one downloads about 210 MB of build tools and SDL2, and takes a few minutes. Later builds take about a minute.
4. Click **Play**.

After that, open **MegaManVRecomp** and click **Play**. The launcher has five pages:

| Page | What it holds |
| --- | --- |
| Home | The current state and the build's progress. |
| Enhancements | Switches for No sprite flicker, No slowdown, Automatic save and Rumble. |
| Hacks | Mega Man V DX and Mega Buster Restoration: tick one to add it from its patch. The two boxes choose the game Play starts. |
| Controls | The default keyboard and controller bindings. |
| Build & saves | Choose a different ROM, rebuild, open the build log, open the saves folder. |

Saves are in `build\saves`. If a build fails, **Build & saves → Open build log** shows why.

The launcher is not signed, so Windows may show a SmartScreen prompt the first time you open it.

The built game embeds your ROM, and the `build` folder keeps a copy of it for later rebuilds, so do not share the `build` or `work` folders.

### Linux (experimental)

The Linux download, `mega-man-v-<version>-linux-x64.tar.gz`, builds the game with your system's compiler and SDL2. Install them first:

| Distribution | Command |
| --- | --- |
| Ubuntu, Debian, Linux Mint | `sudo apt install clang cmake ninja-build python3 libsdl2-dev pkg-config` |
| Fedora | `sudo dnf install clang cmake ninja-build python3 SDL2-devel pkgconf` |
| Arch, Manjaro | `sudo pacman -S --needed clang cmake ninja python sdl2 pkgconf` |
| openSUSE | `sudo zypper install clang cmake ninja python3 SDL2-devel pkg-config` |

GCC (`gcc` and `g++`) works in place of clang. Then unpack the archive and, in the unpacked folder, run:

```sh
./MegaManVRecomp setup "/path/to/Mega Man V (USA) (SGB Enhanced).gb"
```

Setup checks the ROM (a `.zip` that holds it works too), names any missing package with the command that installs it, builds the game in a few minutes and adds **Mega Man V Recomp** to the applications menu. It downloads nothing. After that, start the game from the menu or with `./MegaManVRecomp`. The Linux launcher has no window yet; its commands do what the Windows launcher's pages do:

| Command | What it does |
| --- | --- |
| `./MegaManVRecomp` or `./MegaManVRecomp play` | Starts the chosen game. `--dx`, `--original`, `--buster`, `--no-buster`, `--fullscreen` and `--windowed` choose for one run. After an update it first rebuilds the games from the ROMs the last build kept. |
| `./MegaManVRecomp add <patch>` | Adds [Mega Man V DX](#mega-man-v-dx) from `mmw5dx_v1_6_2.bps` (or the `.zip` it comes in), or [Mega Buster Restoration](#mega-buster-restoration) from `switch_buster_v201.ips` or `switch_buster_dx_v201.ips`, and plays it from now on. |
| `./MegaManVRecomp settings` | Shows which game Play starts and the No sprite flicker, No slowdown, Automatic save and Rumble settings. |
| `./MegaManVRecomp set <name> <value>` | Changes one: `game` (`mmv`, `dx`, `buster` or `dx-buster`), `flicker-fix`, `slowdown-fix` or `autosave` (`on` or `off`), `rumble` (`off`, `low`, `medium` or `high`). |
| `./MegaManVRecomp rebuild` | Builds the games again from the ROMs the last build kept. |
| `./MegaManVRecomp verify` | Runs the [tests](#test) headless against the games you built. |
| `./MegaManVRecomp check` | Checks that the build's tools and libraries are installed. |
| `./MegaManVRecomp folders` | Shows where the game, saves, settings and logs are. |
| `./MegaManVRecomp shortcut` | Adds the game to the applications menu again; `--remove` takes it away. |

Everything is kept in `~/.local/share/MegaManVRecomp`, laid out as [one data folder](#one-data-folder); `setup --portable` keeps it in a `Data` folder beside the launcher instead. During play, F10 opens the game's settings and key remapping, as on Windows. The automatic save is the same file on both systems, so a `MegaManV.autosave` from Windows can be copied into the `saves` folder.

### Hacks

The launcher can build two fan-made hacks of Mega Man V from your ROM and play them. Neither is part of this project or in the download: you get each patch from its authors, and the launcher applies it on your computer. Both are on the launcher's **Hacks** page, where **Where to get the patches** opens this section.

| Hack | By | Patch you supply |
| --- | --- | --- |
| [Mega Man World 5 DX](https://www.marcrobledo.com/game-boy/mega-man-world-5-dx/) 1.6.2 | Kensu William and Marc Max | `mmw5dx_v1_6_2.bps` |
| [Mega Man World 5: Mega Buster Restoration](https://github.com/tonyjih/Mega-Man-World-5-Mega-Buster-Restoration) 2.0.1 | Tony Jih (tonyjih), with the Mega Buster Mk II icon and fully charged shot palette by Kensuyjin33 | `switch_buster_v201.ips` for Mega Man V, `switch_buster_dx_v201.ips` for Mega Man V DX |

The two can be combined, which makes four games: Mega Man V and Mega Man V DX, each with or without the Mega Buster. Each one you add is built once, in about a minute, and switching between games that are built rebuilds nothing.

#### Mega Man V DX

[Mega Man World 5 DX](https://www.marcrobledo.com/game-boy/mega-man-world-5-dx/) is a fan-made hack that turns Mega Man V into a full-color Game Boy Color game. It is the work of **Kensu William** (kensuyjin33, graphics) and **Marc Max** (marc_max, reverse engineering and hacking), with initial palettes for some stages by kindlypatrick. This project can build it from their patch and play it beside the original game.

Their patch is not part of this project and is not in the download. To add Mega Man V DX:

1. Download version 1.6.2 from the authors' page, linked above. You get `mmw5dx_v1_6_2.zip`, which holds `mmw5dx_v1_6_2.bps`.
2. Build Mega Man V first, as described above.
3. On the launcher's **Hacks** page, tick **Mega Man V DX (color)** and choose the `.bps` file, or the `.zip` as downloaded. The launcher checks the file, applies it to the copy of your ROM it kept, and builds a second game. That takes about a minute.

**Play** then starts Mega Man V DX. Untick the box to play the original again, and tick it to go back; neither rebuilds anything.

- Only version 1.6.2 of the patch is supported: 114,198 bytes, SHA-256 `c06c1fb718825693ab630f978e45b1deb7587c9b3f298db42b0efb88e2f7b56f`. Any other file is refused, because the enhancements rely on where the game's routines are.
- Mega Man V DX has its own automatic save, `MegaManVDX.autosave`, and its own save states. The two games share the F10 settings and key bindings.
- All four enhancements work in Mega Man V DX. Its authors rewrote parts of the game to remove the original's slowdown; **No slowdown** here still shortens loading between scenes.
- The `build` folder keeps the patched ROM as `MegaManVDX.gbc`, so later rebuilds do not ask for the patch again. Like the rest of that folder, do not share it.

#### Mega Buster Restoration

[Mega Man World 5: Mega Buster Restoration](https://github.com/tonyjih/Mega-Man-World-5-Mega-Buster-Restoration) is a fan-made hack by **Tony Jih** (tonyjih). It restores a hidden, mostly complete Mega Buster system left inside the game, as the Mega Buster Mk II, a second main weapon beside the Mega Arm. The Mega Buster Mk II icon and the fully charged shot palette are by **Kensuyjin33**. This project can build Mega Man V and Mega Man V DX with it.

The patches are not part of this project and are not in the download. To add the hack:

1. Download version 2.0.1 from the [hack's releases page](https://github.com/tonyjih/Mega-Man-World-5-Mega-Buster-Restoration/releases): `switch_buster_v201.ips` is for Mega Man V and `switch_buster_dx_v201.ips` for Mega Man V DX. Take both if you play both.
2. Build Mega Man V first. For the DX patch, add [Mega Man V DX](#mega-man-v-dx) too.
3. On the launcher's **Hacks** page, tick **Mega Buster Restoration** and choose the `.ips` file the dialog names: the one for Mega Man V DX when that box is ticked, else the one for Mega Man V. The launcher checks the file, applies it and builds the game with it. That takes about a minute.

**Play** then starts the game with the hack. Untick the box to play without it. When you tick a combination that has not been built, the launcher asks for the patch it needs.

In the game, buy the **Mega Buster Mk II** in Dr. Light's Laboratory for 120 P-Chips; Select on the stage select screen takes you there. After that, press Select on the pause menu to switch between the Mega Arm and the Mega Buster. The pause menu and the HUD show `P` for the Mega Arm and `M2` for the Mega Buster.

- Only version 2.0.1 is supported: `switch_buster_v201.ips`, 1,254 bytes, SHA-256 `67be8bffca75ac94a5e9a45c66b9736ab6c7b9952915219b1d63a6dd4da42d79`, and `switch_buster_dx_v201.ips`, 1,574 bytes, SHA-256 `85cb5c8876b01a760676c9584e68202ddf86fd5c4bf99604aa25a4df0fb916a0`. Any other file is refused.
- The patch for Mega Man V DX is from May 2026 and its notes do not say which version of Mega Man World 5 DX it was made for; version 1.6.2, the one this project builds, is from July 2026. Every routine the patch moves or replaces was compared with 1.6.2 and is the same there, and the patched game plays here as it does in the PyBoy emulator as far as the tests go; see [Status](#status). The patch leaves the DX ROM's global checksum out of date. Game Boy hardware does not check it and neither does this project.
- The game with the hack uses the automatic save of the game it is added to, `MegaManV.autosave` or `MegaManVDX.autosave`. The hack keeps the password format and stores the purchase in a part of it the game does not otherwise use, so you can turn the hack on and off and keep your progress; without the hack the Mega Buster Mk II is simply not offered. Which of the two weapons is selected is not saved: a continued game starts with the Mega Arm.
- Weapon quick-switch works with it: after the last special weapon it returns to whichever of the Mega Arm and the Mega Buster is selected. The other enhancements apply as well.
- Save states are separate for each of the four games.
- The `build` folder keeps the patched ROMs as `MegaManVBuster.gb` and `MegaManVDXBuster.gbc`, so later rebuilds do not ask for the patches again. Do not share them.

### RecompLauncher

Every download has a `recomplauncher.json` beside **MegaManVRecomp**, so [RecompLauncher](https://recomplauncher.com) can install the game, ask for your ROM, build it and start it. The game's page there has the enhancement switches and the window mode. Setup has one tick, **Download the build tools**: leave it on unless CMake, Ninja and clang are already on your PATH.

To add [Mega Man V DX](#mega-man-v-dx) there, choose `mmw5dx_v1_6_2.bps` for **Mega Man World 5 DX patch** under Add-ons in setup. **Version** on the game's page then switches between Mega Man V and Mega Man V DX.

To add [Mega Buster Restoration](#mega-buster-restoration) there, choose `switch_buster_v201.ips` and `switch_buster_dx_v201.ips` for the two **Mega Buster Restoration patch** entries under Add-ons in setup, or only the one for the game you play. **Mega Buster** on the game's page then turns the hack on and off. If it is on for a Version whose patch was not added, Play says which file is missing.

Under RecompLauncher everything the game and its setup write goes in the game's `recompdata` folder, described in [One data folder](#one-data-folder). **Clear build tools** on the game's page frees about 1 GB; the game still plays, and the tools are downloaded again when a new version needs a rebuild.

To try it before the project is listed, enable **Settings → Developers → Developer tools** in RecompLauncher, choose **Add a build** and select the extracted folder.

On Linux RecompLauncher runs the Linux launcher, `MegaManVRecomp`, with the same setup and play steps. It builds with your system's tools, so install the packages listed under [Linux](#linux-experimental) first; the **Download the build tools** tick is for Windows only.

This has been tested by running the setup and play steps with the arguments and environment RecompLauncher gives them, not inside RecompLauncher.

### Without a window

```text
MegaManVRecomp.exe --prepare [--game=<ROM or .zip>] [--dx=<patch or .zip>] [--buster=<patch>] [--buster-dx=<patch>] [--fetch-tools] [--rebuild]
MegaManVRecomp.exe --play [--dx|--original] [--buster|--no-buster] [--fullscreen|--windowed] [options for the game]
```

`--prepare` builds with no window and prints `progress <0..1> <text>` lines. When the game is already built from this version it prints `progress 1 Already built` and stops. Without `--game` it builds from the ROM the last build kept. It downloads the build tools and SDL2 only with `--fetch-tools`. A file that is not the right ROM gets `wrong-input game <reason>` and exit code 3.

`--dx` also builds Mega Man V DX from the Mega Man World 5 DX 1.6.2 patch, and makes it the game `--play` starts. A file that is not that patch gets `wrong-input dx <reason>` and exit code 3, and what is already built is left alone. Once Mega Man V DX has been built, a new version rebuilds it along with the game, from the patched ROM the build kept.

`--buster` and `--buster-dx` build the game with Mega Buster Restoration 2.0.1 from its patch for Mega Man V and its patch for Mega Man V DX. Either file is accepted with either option; the DX one needs Mega Man V DX, from `--dx` or an earlier build. A file that is neither patch gets `wrong-input buster <reason>` or `wrong-input busterdx <reason>` and exit code 3. What was just added becomes the game `--play` starts, and later versions rebuild it from the patched ROM the build kept.

On Linux the same command lines work with `./MegaManVRecomp`; `--fetch-tools` changes nothing there.

`--play` starts the game, waits for it and returns its exit code. It starts the game chosen in the launcher, which is the `dx` and `buster` lines in `launcher.ini`; `--dx`, `--original`, `--buster` and `--no-buster` choose for one run. Its own codes are 64 (not built yet), 65 (the game could not be started), 66 (the folder's name has letters the PC cannot pass on to the game), 67 (Mega Man V DX was asked for and has not been built) and 68 (Mega Buster Restoration was asked for and has not been built for that game). When `RECOMPLAUNCHER_MODE` is `bigpicture` the game opens in full screen unless `--windowed` says otherwise.

### One data folder

`--data <folder>` on any of the launcher's command lines, or the `RECOMPLAUNCHER_DATA` or `MMV_DATA_DIR` environment variable, names one folder for everything the launcher and the game write:

| In the data folder | Contents |
| --- | --- |
| `build` | The built game, the copy of your ROM it was built from, and `launcher-build.json`. With Mega Man V DX: `MegaManVDX.exe`, `MegaManVDX.gbc` and `launcher-build-dx.json` too. With Mega Buster Restoration: `MegaManVBuster.exe` and `MegaManVDXBuster.exe`, each with its patched ROM and its `launcher-build-*.json` |
| `saves` | `MegaManV.autosave`, `MegaManVDX.autosave` and save states |
| `settings` | `runtime_prefs.ini` (the game's F10 settings and key bindings) and `launcher.ini` (Automatic save, and which game Play starts) |
| `logs` | `build.log` from the last build; `game.log` from the last run, with the two before it |
| `cache` | Downloaded build tools, SDL2 and build files. Safe to delete |

Without one, the launcher keeps the 0.2.0 layout: `build`, `work`, `deps` and `toolchain` beside it, saves in `build\saves`, and the settings in `%APPDATA%\MegaManVRecomp`.

The Linux launcher always uses one: `--data`, `RECOMPLAUNCHER_DATA` or `MMV_DATA_DIR` if given, else a `Data` folder beside it, else `~/.local/share/MegaManVRecomp` (in `$XDG_DATA_HOME` when that is set). Its `cache` holds only build files: the tools are the system's.

## Build from source

You need [Git](https://git-scm.com/). CMake, Ninja and clang with the MinGW target are used from your PATH if present; with `-FetchTools` the script downloads a pinned build-tool pack into `toolchain\` instead.

```powershell
git clone https://github.com/desmou/MMVRecomp.git
cd MMVRecomp
powershell -ExecutionPolicy Bypass -File scripts\build.ps1 -FetchTools -Rom "C:\path\to\Mega Man V (USA) (SGB Enhanced).gb"
```

The script checks the ROM, fetches GB Recompiled and SDL2 at the versions in `framework_pins.txt`, applies this project's runtime patch, translates the ROM to C, compiles it, and writes the game to `build\MegaManV.exe`. Every download is checked against a pinned SHA-256. `-Rom` takes the `.gb` file or a `.zip` that holds it. Without `-Rom` the script uses the copy the last build kept, else the first `.gb` file in this folder or its parent.

Start the game with `scripts\launcher_play.cmd`, which keeps saves in `build\saves`. If you start `build\MegaManV.exe` directly, saves go beside it.

To build [Mega Man V DX](#mega-man-v-dx) as well, add `-Dx` with the patch you downloaded from its authors, as the `.bps` file or the `.zip`:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build.ps1 -Dx "C:\path\to\mmw5dx_v1_6_2.bps"
```

The script checks the patch against `dx_identity.txt`, applies it to your ROM, checks the result, and writes the game to `build\MegaManVDX.exe`. Later runs rebuild it without `-Dx`, from the patched ROM kept in `build`. Start it with `scripts\launcher_play.cmd --dx`.

To build either game with [Mega Buster Restoration](#mega-buster-restoration), add `-Buster` with the patch for Mega Man V, `-BusterDx` with the one for Mega Man V DX, or both:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build.ps1 -Buster "C:\path\to\switch_buster_v201.ips" -BusterDx "C:\path\to\switch_buster_dx_v201.ips"
```

The script checks the patches against `buster_identity.txt`, applies them, checks the results, and writes `build\MegaManVBuster.exe` and `build\MegaManVDXBuster.exe`. Later runs rebuild them without the options. Start them with `scripts\launcher_play.cmd --buster` and `scripts\launcher_play.cmd --dx --buster`.

`-Only` builds some of the four games: `base`, `dx`, `buster` or `dxbuster`, with commas between several.

On Linux, install the packages listed under [Linux](#linux-experimental) and Git, then:

```sh
git clone https://github.com/desmou/MMVRecomp.git
cd MMVRecomp
scripts/build.sh --rom "/path/to/Mega Man V (USA) (SGB Enhanced).gb"
scripts/launcher_play.sh
```

`scripts/build.sh` takes `--rom`, `--dx`, `--buster`, `--buster-dx`, `--only`, `--data` and `--clean` as `build.ps1` takes `-Rom`, `-Dx` and the others, checks the same files and writes the same build id, and writes `build/MegaManV` and the other games without `.exe`. It uses clang when it is installed, else GCC; `CC` and `CXX` choose for themselves. `--check-tools` only checks the tools. `scripts/launcher_play.sh` takes the options of `launcher_play.cmd`.

`scripts\package.ps1` compiles the launcher and writes the two release downloads and `SHA256SUMS` to `dist\`: the Windows zip, and from the same files the Linux archive, which `scripts/package_linux.py` makes with the Linux launcher in place of the Windows one. It needs Python 3 as well.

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
| Rumble | A controller with rumble shakes when Mega Man is hit or destroyed, when he fires a charged shot or hits a boss, and when an enemy or a boss is destroyed. A hit that takes more life shakes harder and longer. Strength: Low, Medium or High. | Launcher, or F10 during play |

Automatic save stores exactly what a password stores: bosses beaten, items and P-chips. It does not store your position inside a stage; use save states (F5 / F8) for that. If a new game overwrites a save with more bosses beaten, the old one is kept as `MegaManV.autosave.bak`.

Rumble follows what the game does: the sounds it plays, Mega Man's life and the boss's energy bar. It changes nothing in the game. Controllers without rumble, and the keyboard, ignore it.

| Event | Rumble |
| --- | --- |
| Boss destroyed | Strong, 1.2 s |
| Mega Man destroyed | Strong, 0.6 s |
| Mega Man hit | Medium, 0.15 to 0.25 s: longer and stronger the more life the hit took |
| Charged shot | Light, 0.1 s |
| Boss hit | A very light tap |
| Enemy destroyed | A very light tap, at most one every 0.2 s |

These are the Medium strength; Low is 60 percent of it and High 130 percent. A weaker rumble does not cut a stronger one short. The table is the same as in the [Mega Man 7 recompilation](https://github.com/desmou/MM7Recomp).

With No sprite flicker, No slowdown and Automatic save off, the game behaves exactly as the unmodified recompilation.

The launcher's No sprite flicker, No slowdown and Rumble switches, and the rumble strength, edit the game's own preferences file, `%APPDATA%\MegaManVRecomp\runtime\runtime_prefs.ini`, which the F10 menu also edits. The launcher keeps the Automatic save switch in `%APPDATA%\MegaManVRecomp\launcher.ini` and passes it to the game when it starts it. With [one data folder](#one-data-folder), and always on Linux, both files are in its `settings` folder instead, and RecompLauncher's switches edit the same two files.

## Test

```powershell
powershell -ExecutionPolicy Bypass -File scripts\test.ps1
```

On Linux, `scripts/test.sh` runs the same checks against the same expected results, each run in a data folder of its own so no saved setting can change the result. In a download, `./MegaManVRecomp verify` runs them against the games you built.

The script runs five headless checks. The first four compare frame hashes:

1. **Original behaviour.** Intro, title, opening scenes and the start of the first stage with every enhancement off. 13 of these 14 frames are pixel-identical to PyBoy; the other is the same picture one frame apart, during a scene transition.
2. **Sprite limit.** The same route with all but one sprite per line drawn by the new code path. The frames must not change.
3. **No slowdown.** The same route with slowdown removal on. Each recorded frame was matched to a PyBoy frame from slightly later in the original timeline.
4. **Save and weapons.** A saved game pre-fills the password screen, the game accepts it, and quick-switch then selects each of five owned weapons in turn.
5. **Rumble.** A saved game is loaded, Mega Man fires a charged shot, then walks into the first enemies until he has lost every life. The rumbles the game asks for, their frames, their lengths and the strength of each motor must match a list, at Medium, High and Low strength. No controller is needed: each one is logged. PyBoy requests the same sounds at the same frames, and the hits take the same life there. A second route fires at enemies and destroys one; PyBoy drifts a few frames from it after the first hit, so it is compared only with earlier runs.

When Mega Man V DX is built, the same five checks run on it with routes of its own, because its title screen takes one press fewer. Of the 19 frames in its first check, 12 are pixel-identical to PyBoy running the patched ROM as a Game Boy Color game, compared as 15-bit colors; the other 7 are the same pictures one frame later here than there. Without it, the script says that Mega Man V DX was skipped.

When a game with Mega Buster Restoration is built, four checks run on it:

1. **Original behaviour** and **Save and weapons** from above, against the frames expected of the game without the hack. They must match exactly: the hack changes nothing on these routes until the Mega Buster Mk II is bought.
2. **Mega Buster Mk II.** A saved game is loaded, the Mega Buster Mk II is bought in Dr. Light's Laboratory, Select on the pause menu switches to it, it fires plain and charged shots, and quick-switch goes through the special weapons and back to it. The automatic save must then hold the purchase. The 14 frames up to the charged shots are pixel-identical to PyBoy running the patched ROM, 7 of them one frame later here than there; quick-switch does not exist there, so the last 7 frames are only compared with earlier runs.

3. **Rumble**, against the lists for the game without the hack: the hack does not change these sounds, and its own plain and charged shots use the same ones as the Mega Arm.

The same four run for Mega Man V DX with the hack, with the same result against PyBoy.

## Status

- All four test routes run entirely in recompiled code, with no interpreter fallback. So do the four for Mega Man V DX and the three for each game with Mega Buster Restoration.
- Audio plays. It has not been compared against a reference.
- Only the opening, the password screen and the start of the first stage have been exercised. Later stages may reach code the static scan missed; the runtime then falls back to its interpreter, and `--report-interpreter-hotspots` lists the addresses to add to `entry_points.txt`.
- No scene with more than ten sprites on a line, and no slowdown during action, has been captured yet, so those two enhancements are verified by construction and on loading screens, not in a busy fight.
- Quick-switch has not been tried during a boss fight or in the final stages.
- Rumble has not been felt on a controller: the tests only check which rumbles the game asks for, when, and for how long. No boss was reached in a test run, so the rumbles for a boss hit and a destroyed boss come only from reading the game's code. Neither was several enemies destroyed at once, so the limit of one tap every 0.2 s is untested. How strong and long each one is was chosen without trying it, and may need tuning.
- The settings checkboxes and the new key and controller bindings compile and load but have not been exercised by hand.
- The launcher's build, rebuild, settings and Play steps are tested, including on a folder with no build tools installed. Its file dialog is the standard Windows one and was not driven by the tests.
- `recomplauncher.json` passes RecompLauncher's schema. The setup and play steps are tested with the arguments and environment RecompLauncher gives them: a wrong file, a zipped ROM, a build that is already current, a rebuild without the ROM after a new version, a setup that was cancelled halfway, and the settings files. None of it has been tested inside RecompLauncher.
- With a data folder, the game reads its settings from that folder; this is tested. Writing them there from the F10 menu uses the same path and has not been exercised by hand.
- Mega Man V DX is tested as far as the original: the opening, the title, the password screen and the start of the first stage. Only version 1.6.2 of the patch has been tried. The Game Boy Color startup program is not emulated, so the blank screen before the hack's first picture is a different color from PyBoy's.
- Adding Mega Man V DX is tested in the launcher's window, including a wrong file and the file dialog, and through `--prepare --dx`. The Add-ons entry and the Version setting in `recomplauncher.json` pass RecompLauncher's schema and have not been tried inside RecompLauncher.
- Mega Buster Restoration is tested on one route in each game: buying the Mega Buster Mk II, switching to it, plain and charged shots at the start of the first stage, quick-switch, and the automatic save. Its shots have not been tried against enemies or bosses, and the rest of the game has not been played with it. Only version 2.0.1 of the patches has been tried.
- The patch for Mega Man V DX is applied to Mega Man World 5 DX 1.6.2. Its author does not say which DX version it was made for; what was checked is described under [Mega Buster Restoration](#mega-buster-restoration).
- A save with the Mega Buster Mk II bought was loaded in both games without the hack and played through Dr. Light's Laboratory, the start of the first stage and the pause menu. The password grid shows one more dot; every other compared frame was the same as with a save without the purchase, and the purchase was still in the save afterwards.
- Adding Mega Buster Restoration is tested in the launcher's window and through `--prepare --buster` and `--buster-dx`. Its two Add-ons entries and the Mega Buster setting in `recomplauncher.json` pass RecompLauncher's schema and have not been tried inside RecompLauncher.
- Linux is experimental. It has been tested in WSL 2 on Windows 11 with Ubuntu 24.04, clang 18, GCC 13 and SDL2 2.30: setup from the ROM and from a zipped ROM, a wrong file, adding each hack, the settings commands, RecompLauncher's setup and play steps with the arguments and environment it gives them, a rebuild after an update, a short run in a window, and every test above in all four games, which give the same frames and rumbles as on Windows. It has not been tried on a Linux PC, another distribution or a Steam Deck, with a controller, or with its sound checked by ear. It has no window of its own yet.
- The Windows launcher's setup needs Windows PowerShell, so it is not expected to work through Proton or Wine; on Linux, use the Linux download.
- Super Game Boy borders and palettes are not shown. Mega Man V runs as on an original Game Boy, and Mega Man V DX as on a Game Boy Color.

## How the enhancements work

`patches/gb-recompiled-runtime.patch` adds to the runtime: the two display and timing options, a Rumble switch and strength with a function that drives the controller's motors, two bindable actions, and three hooks (on HALT, on a jump to a reserved trap address, and once per frame). `src/mmv_enhancements.c` uses them. At the game's per-frame wait it swaps the return address for the trap address, then pushes a chain of return addresses so the game runs its own weapon-change, HUD and password routines before resuming. No game code or data is stored in this repository; the file contains only addresses.

Mega Man World 5 DX 1.6.2 keeps every routine these hooks use at the address it has in the original, so the same file serves both games. Mega Man V DX is compiled with `MMV_DX` defined, which only changes the name of its save file. This is why one exact version of the patch is pinned in `dx_identity.txt`.

Mega Buster Restoration 2.0.1 does not change any of those routines either, in Mega Man V or in Mega Man V DX, so the games with it are compiled from the same file with no change. Quick-switch runs the game's own weapon-change routine, which is how it comes back to the Mega Buster when that is selected. The hack's purchase flag is one of the bytes a password stores, so the automatic save keeps it without knowing about it.

For rumble, the same file reads the game's sound queue at that wait: the game queues every sound it asks for during a frame and plays them right after the wait, so each sound is seen once. A hit's sound comes in the frame the life drops, so the life lost since the last frame is the hit's damage. During a boss fight the boss's energy bar is its life, so the bar falling is a hit on the boss.

Environment variables, mainly for testing: `MMV_NO_SPRITE_FLICKER`, `MMV_NO_SLOWDOWN`, `MMV_AUTOSAVE` and `MMV_RUMBLE` take `0` or `1`, `MMV_RUMBLE_STRENGTH` takes `low`, `medium` or `high`; `MMV_DEBUG=1` logs each distinct wait site the game reaches and each rumble, with the motor strengths sent to the controller.

## Layout

| Path | Contents |
| --- | --- |
| `scripts/build.ps1` | Builds the game from a ROM |
| `scripts/test.ps1` | Frame-hash regression tests |
| `scripts/package.ps1` | Builds the launcher and the two release downloads |
| `scripts/build.sh`, `scripts/test.sh`, `scripts/launcher_play.sh` | The Linux versions of `build.ps1`, `test.ps1` and `launcher_play.cmd` |
| `scripts/patch_rom.py` | For `build.sh`: takes the ROM or a patch out of a `.zip`, and applies the BPS and IPS patches |
| `scripts/package_linux.py` | Makes the Linux download from the files `package.ps1` staged |
| `launcher/launcher_linux.sh` | The Linux launcher, `MegaManVRecomp` in the Linux download |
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
| `dx_identity.txt` | Checksums of the supported Mega Man World 5 DX patch and of the ROM it makes |
| `entry_points_dx.txt` | Extra code entry points for Mega Man V DX |
| `buster_identity.txt` | Checksums of the supported Mega Buster Restoration patches and of the ROMs they make |
| `entry_points_buster.txt`, `entry_points_dxbuster.txt` | Extra code entry points for the two games with Mega Buster Restoration |
| `gb-recompiled/`, `deps/`, `toolchain/`, `work/`, `build/`, `dist/` | Fetched and generated locally; not tracked |

## License and credits

Copyright © 2026 desmou. This project's own files, including the lines its runtime patch adds, are licensed under the GNU General Public License, version 3 only ([LICENSE](LICENSE)). If you distribute a modified version, you must publish its source under the same license. [THIRD_PARTY.md](THIRD_PARTY.md) lists the components it builds on, which keep their own licenses.

[Mega Man World 5 DX](https://www.marcrobledo.com/game-boy/mega-man-world-5-dx/) is by Kensu William (kensuyjin33, graphics) and Marc Max (marc_max, reverse engineering and hacking), with initial palettes for some stages by kindlypatrick. It is their work. Nothing of it is included here: you download their patch from their page. This project is not affiliated with them or endorsed by them.

[Mega Man World 5: Mega Buster Restoration](https://github.com/tonyjih/Mega-Man-World-5-Mega-Buster-Restoration) is by Tony Jih (tonyjih), with the Mega Buster Mk II icon and the fully charged shot palette by Kensuyjin33. It is their work. Nothing of it is included here: you download the patches from the hack's releases page. This project is not affiliated with them or endorsed by them.

Game Boy, Game Boy Color and Mega Man are trademarks of their owners. This project is not affiliated with Nintendo or Capcom.
