# Mega Man V Recomp v0.3.0 — RecompLauncher

This release makes the game work with [RecompLauncher](https://recomplauncher.com): it can install the download, ask for your ROM, build the game, start it and show its settings. Outside RecompLauncher the launcher works as before.

> You need your own Mega Man V (USA) (SGB Enhanced) ROM: 524,288 bytes, CRC32 `72e6d21d`. The download contains no game data and no code generated from it. The launcher builds the game on your computer from your own copy.

## Download

| Platform | File |
|---|---|
| Windows x64 | `mega-man-v-0.3.0-windows-x64.zip` |

The checksum is in `SHA256SUMS`. Extract the zip into a writable folder with a short path, open **MegaManVRecomp**, click **Choose ROM…** and wait for the build. The first build needs an internet connection: it downloads about 210 MB of build tools and SDL2, and takes a few minutes. You need about 1.5 GB free.

The launcher is not signed, so Windows may show a SmartScreen prompt the first time you open it.

## What is new

- **RecompLauncher support.** `recomplauncher.json` now follows RecompLauncher's developer guide. The launcher is the one program for setup and play: `--prepare` builds without a window, and `--play` starts the game and waits for it.
- **One data folder.** Under RecompLauncher, the build, saves, settings, logs and downloaded build tools all go in the game's `recompdata` folder, and nothing is written to `%APPDATA%`. `--data <folder>` or `MMV_DATA_DIR` does the same anywhere else.
- **Settings on the game's page.** No sprite flicker, No slowdown and Automatic save edit the same files as the launcher's own switches and the F10 menu. Window mode is new: Automatic opens in full screen in Big Picture mode.
- **No rebuild unless one is needed.** Setup stops at once with "Already built" when the game was built from what this version builds from. When a new version does need a rebuild, it uses the copy of your ROM kept in the build folder and does not ask for the file again.
- **Zipped ROMs.** Choose the `.gb` file or a `.zip` that holds it.
- **A wrong file is named as such.** Setup says why the file is not the right ROM before it downloads anything.
- **Game log.** With a data folder, what the game prints goes to `logs\game.log`, with the two runs before it kept.
- A build or download that was cut short no longer passes for a finished one on the next try.

## Updating from 0.2.0

Extract this download over your 0.2.0 folder, or to a new one. The game must be rebuilt once, and the launcher asks for your ROM again because 0.2.0 did not keep a copy. Your saves in `build\saves` are kept.

**If you set 0.2.0 up in RecompLauncher:** saves have moved from `build\saves` to `recompdata\saves`. RecompLauncher's save backups carry them across. Your enhancement switches go back to On; set them again on the game's page.

## Known limitations

- Windows x64 only. Setup needs Windows PowerShell, so it is not expected to work through Proton or Wine; that is untested.
- RecompLauncher support is tested by running the setup and play steps the way RecompLauncher runs them, not inside RecompLauncher.
- Tested through the opening, the password screen and the start of the first stage. Later stages have not been played through.
- The enhancements have not been tried in a boss fight or the final stages.
- Super Game Boy borders and palettes are not shown.
