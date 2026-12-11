# Mega Man V Recomp v0.2.0 — Launcher

This release adds a launcher. You no longer need to install build tools or use a command line.

> You need your own Mega Man V (USA) (SGB Enhanced) ROM: 524,288 bytes, CRC32 `72e6d21d`. The download contains no game data and no code generated from it. The launcher builds the game on your computer from your own copy.

## Download

| Platform | File |
|---|---|
| Windows x64 | `mega-man-v-0.2.0-windows-x64.zip` |

The checksum is in `SHA256SUMS`. Extract the zip into a writable folder with a short path, open **MegaManVRecomp**, click **Choose ROM…** and wait for the build. The first build needs an internet connection: it downloads about 210 MB of build tools and SDL2, and takes a few minutes. You need about 1.5 GB free.

The launcher is not signed, so Windows may show a SmartScreen prompt the first time you open it.

## What is new

- **Launcher.** It checks your ROM, builds the game with a progress bar, and starts it. It has pages for the enhancement switches, the default controls, and rebuilding, the build log and your saves folder. It shares its look with the Command Mission Recomp launcher.
- **Build tools are fetched for you.** When CMake, Ninja and clang are not installed, setup downloads a pinned build-tool pack into the game's own `toolchain` folder. Git is no longer needed.
- **Checked downloads.** The build tools and SDL2 are verified against pinned SHA-256 checksums.
- The download carries GB Recompiled's source with this project's patch already applied.

## Updating from 0.1.0

0.1.0 was source only. Extract this download to a new folder and build again. To keep your progress, copy `MegaManV.autosave` into the new `build\saves` folder after the first build.

## Known limitations

- Windows x64 only.
- Tested through the opening, the password screen and the start of the first stage. Later stages have not been played through.
- The enhancements have not been tried in a boss fight or the final stages.
- Super Game Boy borders and palettes are not shown.
