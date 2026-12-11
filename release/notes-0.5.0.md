# Mega Man V Recomp v0.5.0 — Mega Buster Restoration

This release adds an option to play with **[Mega Man World 5: Mega Buster Restoration](https://github.com/tonyjih/Mega-Man-World-5-Mega-Buster-Restoration)**, a hack by **Tony Jih** (tonyjih) that restores the hidden Mega Buster as the Mega Buster Mk II, a second main weapon beside the Mega Arm. The Mega Buster Mk II icon and the fully charged shot palette are by **Kensuyjin33**. It works with Mega Man V and with Mega Man V DX. The patches are not included: you download them from the hack's releases page and the launcher builds the game from them on your computer.

> You need your own Mega Man V (USA) (SGB Enhanced) ROM: 524,288 bytes, CRC32 `72e6d21d`. The download contains no game data, no patch and no code generated from either. The launcher builds the game on your computer from your own copy.

## Download

| Platform | File |
|---|---|
| Windows x64 | `mega-man-v-0.5.0-windows-x64.zip` |

The checksum is in `SHA256SUMS`. Extract the zip into a writable folder with a short path, open **MegaManVRecomp**, click **Choose ROM…** and wait for the build. The first build needs an internet connection: it downloads about 210 MB of build tools and SDL2, and takes a few minutes. You need about 1.5 GB free.

The launcher is not signed, so Windows may show a SmartScreen prompt the first time you open it.

## Add Mega Buster Restoration

1. Download version 2.0.1 from the hack's releases page, linked above: `switch_buster_v201.ips` is for Mega Man V and `switch_buster_dx_v201.ips` for Mega Man V DX.
2. Build Mega Man V first. For the DX patch, add Mega Man V DX too.
3. On the launcher's new **Hacks** page, tick **Mega Buster Restoration** and choose the `.ips` file the dialog names. The build takes about a minute.

**Play** then starts the game with the hack. In the game, buy the **Mega Buster Mk II** in Dr. Light's Laboratory for 120 P-Chips, then press Select on the pause menu to switch between the Mega Arm and the Mega Buster. The HUD shows `P` for the Mega Arm and `M2` for the Mega Buster.

In RecompLauncher, choose the `.ips` files for the two **Mega Buster Restoration patch** entries under Add-ons in setup, then turn **Mega Buster** on or off on the game's page.

## What is new

- **Mega Buster Restoration.** Mega Man V and Mega Man V DX can each be built with the hack, from your ROM and the patch. Only version 2.0.1 of the patches is accepted; any other file is refused with the reason, and what is already built is left alone.
- **A Hacks page.** The launcher's Mega Man V DX switch moved there from Enhancements, beside the new one, with the credits for both hacks and a button that opens the instructions for getting the patches. The two boxes together choose which game Play starts.
- **The enhancements work with it.** Weapon quick-switch goes through the special weapons and back to whichever of the Mega Arm and the Mega Buster is selected. No sprite flicker, No slowdown and Automatic save apply as before.
- **Shared progress.** The game with the hack uses the same automatic save as the game it is added to, so you can turn the hack on and off and keep your bosses, items and P-Chips. The purchase of the Mega Buster Mk II is saved too. Save states are separate for each game.
- **No patch needed twice.** The build keeps the patched ROMs, so a new version rebuilds these games without asking for the patches again.
- **Without a window.** `--prepare --buster=<patch> --buster-dx=<patch>` adds the hack, and `--play --buster` or `--play --no-buster` chooses for one run. Exit code 68 means Mega Buster Restoration was asked for and has not been built for that game.
- **From source.** `scripts\build.ps1 -Buster <patch> -BusterDx <patch>` builds the games, `scripts\launcher_play.cmd --buster` starts them, and `scripts\test.ps1` runs three more checks for each one that is built.

## Updating from 0.4.0

Extract this download over your 0.4.0 folder, or update in RecompLauncher. The games you have are rebuilt once, from the ROMs the last build kept, so you are not asked for the files again. Your saves and settings are kept.

## Known limitations

- Mega Buster Restoration is tested on one route in each game: buying the Mega Buster Mk II, switching to it, plain and charged shots at the start of the first stage, quick-switch and the automatic save. Its shots have not been tried against enemies or bosses, and the rest of the game has not been played with it.
- Only Mega Buster Restoration 2.0.1 and Mega Man World 5 DX 1.6.2 are supported.
- The hack's patch for Mega Man V DX is from May 2026 and its notes do not say which version of Mega Man World 5 DX it was made for; 1.6.2 is from July 2026. Every routine the patch moves or replaces is the same in 1.6.2, and the patched game matches the PyBoy emulator on the tested route, but that is as far as it has been checked.
- The Add-ons entries and the Mega Buster setting for RecompLauncher pass its schema and are tested by running the setup and play steps the way RecompLauncher runs them, not inside RecompLauncher.
- Windows x64 only. Setup needs Windows PowerShell, so it is not expected to work through Proton or Wine; that is untested.
- Later stages have not been played through in any of the games, and the enhancements have not been tried in a boss fight or the final stages.
- Super Game Boy borders and palettes are not shown.

## Credits

Mega Man World 5: Mega Buster Restoration is by Tony Jih (tonyjih), with the Mega Buster Mk II icon and the fully charged shot palette by Kensuyjin33. Mega Man World 5 DX is by Kensu William and Marc Max, with kindlypatrick. This project is not affiliated with any of them or endorsed by them, and it does not distribute their patches. Thank you to them for the hacks.
