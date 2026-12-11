# Mega Man V Recomp v0.4.0 — Mega Man V DX

This release adds an option to play **Mega Man V DX**: the game in full color, made by the [Mega Man World 5 DX](https://www.marcrobledo.com/game-boy/mega-man-world-5-dx/) hack. Mega Man World 5 DX is the work of **Kensu William** (kensuyjin33, graphics) and **Marc Max** (marc_max, reverse engineering and hacking), with initial palettes for some stages by kindlypatrick. Their patch is not included: you download it from their page and the launcher builds the game from it on your computer.

> You need your own Mega Man V (USA) (SGB Enhanced) ROM: 524,288 bytes, CRC32 `72e6d21d`. The download contains no game data, no patch and no code generated from either. The launcher builds the game on your computer from your own copy.

## Download

| Platform | File |
|---|---|
| Windows x64 | `mega-man-v-0.4.0-windows-x64.zip` |

The checksum is in `SHA256SUMS`. Extract the zip into a writable folder with a short path, open **MegaManVRecomp**, click **Choose ROM…** and wait for the build. The first build needs an internet connection: it downloads about 210 MB of build tools and SDL2, and takes a few minutes. You need about 1.5 GB free.

The launcher is not signed, so Windows may show a SmartScreen prompt the first time you open it.

## Add Mega Man V DX

1. Download Mega Man World 5 DX 1.6.2 from its authors' page, linked above. You get `mmw5dx_v1_6_2.zip`, which holds `mmw5dx_v1_6_2.bps`.
2. Build Mega Man V first.
3. On the launcher's **Enhancements** page, tick **Mega Man V DX (color)** and choose the `.bps` file, or the `.zip` as downloaded. The build takes about a minute.

**Play** then starts Mega Man V DX. Untick the box to play the original; switching does not rebuild anything.

In RecompLauncher, choose the `.bps` file for **Mega Man World 5 DX patch** under Add-ons in setup, then pick the game with **Version** on the game's page.

## What is new

- **Mega Man V DX.** A second game is built beside the first from your ROM and the patch. Only version 1.6.2 of the patch is accepted; any other file is refused with the reason, and what is already built is left alone.
- **The enhancements work in it.** No sprite flicker, No slowdown, weapon quick-switch and Automatic save all apply to Mega Man V DX.
- **Separate saves.** Mega Man V DX saves to `MegaManVDX.autosave` and has its own save states, so the two games do not overwrite each other. They share the F10 settings and key bindings.
- **No patch needed twice.** The build keeps the patched ROM, so a new version rebuilds Mega Man V DX without asking for the patch again.
- **Without a window.** `--prepare --dx=<patch>` adds Mega Man V DX, and `--play --dx` or `--play --original` chooses the game for one run. Exit code 67 means Mega Man V DX was asked for and has not been built.
- **From source.** `scripts\build.ps1 -Dx <patch>` builds it, `scripts\launcher_play.cmd --dx` starts it, and `scripts\test.ps1` runs four more checks when it is built.
- Fixed: without a data folder, `--play` with the game's `--log-file` option made the game stop at once.

## Updating from 0.3.0

Extract this download over your 0.3.0 folder, or update in RecompLauncher. The game is rebuilt once, from the copy of your ROM the last build kept, so you are not asked for the file again. Your saves and settings are kept.

## Known limitations

- Mega Man V DX is tested through the opening, the title, the password screen and the start of the first stage, like the original. Later stages have not been played through in either game.
- Only Mega Man World 5 DX 1.6.2 is supported.
- The Add-ons entry and the Version setting for RecompLauncher pass its schema and are tested by running the setup and play steps the way RecompLauncher runs them, not inside RecompLauncher.
- Windows x64 only. Setup needs Windows PowerShell, so it is not expected to work through Proton or Wine; that is untested.
- The enhancements have not been tried in a boss fight or the final stages.
- Super Game Boy borders and palettes are not shown.

## Credits

Mega Man World 5 DX is by Kensu William and Marc Max, with kindlypatrick. This project is not affiliated with them or endorsed by them, and it does not distribute their patch. Thank you to them for the hack.
