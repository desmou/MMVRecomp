# Mega Man V Recomp v0.6.1 — Linux

This release adds an **experimental Linux version**. It builds Mega Man V, Mega Man V DX and both with Mega Buster Restoration on your Linux PC from your own ROM and patches, with the same enhancements and settings as on Windows. On Windows nothing changes, and nothing is rebuilt.

> You need your own Mega Man V (USA) (SGB Enhanced) ROM: 524,288 bytes, CRC32 `72e6d21d`. The downloads contain no game data, no patch and no code generated from either. The launcher builds the game on your computer from your own copy.

## Download

| Platform | File |
|---|---|
| Windows x64 | `mega-man-v-0.6.1-windows-x64.zip` |
| Linux x64 (experimental) | `mega-man-v-0.6.1-linux-x64.tar.gz` |

The checksums are in `SHA256SUMS`.

**Windows.** Extract the zip into a writable folder with a short path, open **MegaManVRecomp**, click **Choose ROM…** and wait for the build. The first build needs an internet connection: it downloads about 210 MB of build tools and SDL2, and takes a few minutes. You need about 1.5 GB free. The launcher is not signed, so Windows may show a SmartScreen prompt the first time you open it.

**Linux.** The game is built with your distribution's compiler and SDL2. Install them first, for example on Ubuntu or Debian:

```sh
sudo apt install clang cmake ninja-build python3 libsdl2-dev pkg-config
```

On Fedora: `sudo dnf install clang cmake ninja-build python3 SDL2-devel pkgconf`. On Arch: `sudo pacman -S --needed clang cmake ninja python sdl2 pkgconf`. GCC works in place of clang. Then unpack the archive and, in the unpacked folder, run:

```sh
./MegaManVRecomp setup "/path/to/Mega Man V (USA) (SGB Enhanced).gb"
```

Setup checks the ROM, names any missing package with the command that installs it, builds the game in a few minutes and adds **Mega Man V Recomp** to the applications menu. It downloads nothing. You need about 1.5 GB free.

## What is new

- **Linux (experimental).** `MegaManVRecomp` is a launcher for the terminal: `setup` builds the game from your ROM, `add` adds Mega Man V DX or Mega Buster Restoration from its patch, `play` (or the applications menu) starts the chosen game, and `settings` and `set` change what the Windows launcher's Enhancements and Hacks pages change. The games are the ones Windows builds: on every test route, in all four games, each compared frame and each rumble matches the results the Windows build is checked against.
- **RecompLauncher on Linux.** `recomplauncher.json` lists the Linux launcher beside the Windows one, with the same setup and play steps. On Linux, install the packages above first; the **Download the build tools** tick is for Windows only.
- **From source.** `scripts/build.sh`, `scripts/test.sh` and `scripts/launcher_play.sh` are the Linux versions of `build.ps1`, `test.ps1` and `launcher_play.cmd`, and take the same options. `scripts/package.ps1` writes both downloads.

## Updating from 0.6.0

On Windows, extract this download over your 0.6.0 folder, or update in RecompLauncher. The games are built from the same source as in 0.6.0, so nothing is rebuilt. Your saves and settings are kept.

The automatic save is the same file on both systems: copy `MegaManV.autosave` (or `MegaManVDX.autosave`) into the `saves` folder that `./MegaManVRecomp folders` names to carry your progress over to Linux.

## Known limitations

- The Linux version has been tested in WSL 2 on Windows 11, with Ubuntu 24.04, clang 18, GCC 13 and SDL2 2.30. It has not been tried on a Linux PC, another distribution or a Steam Deck, with a controller, or with its sound checked by ear.
- It has no window of its own yet: it is set up from a terminal, and then started from the applications menu or the terminal.
- It needs a compiler and the SDL2 development files from your distribution's packages. SteamOS, whose system is read-only, does not come with them.
- Through RecompLauncher on Linux, setup and play have been tested with the arguments and environment RecompLauncher gives them, not inside RecompLauncher.
- Rumble has not been felt on a controller during testing, and the rumbles for a boss hit and a destroyed boss come from reading the game's code.
- Mega Buster Restoration is tested on one route in each game; its shots have not been tried against enemies or bosses.
- Only Mega Buster Restoration 2.0.1 and Mega Man World 5 DX 1.6.2 are supported.
- The Windows launcher is not expected to work through Proton or Wine; on Linux, use the Linux download.
- Later stages have not been played through in any of the games, and the enhancements have not been tried in a boss fight or the final stages.
- Super Game Boy borders and palettes are not shown.

## Credits

Mega Man World 5: Mega Buster Restoration is by Tony Jih (tonyjih), with the Mega Buster Mk II icon and the fully charged shot palette by Kensuyjin33. Mega Man World 5 DX is by Kensu William and Marc Max, with kindlypatrick. This project is not affiliated with any of them or endorsed by them, and it does not distribute their patches. Thank you to them for the hacks.
