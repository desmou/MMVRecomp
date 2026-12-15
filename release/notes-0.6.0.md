# Mega Man V Recomp v0.6.0 — Rumble

This release adds **controller rumble**. The Game Boy has none, so it follows the sounds the game plays: your controller shakes when Mega Man is hit or destroyed, when he fires a charged shot, and when an enemy or a boss is destroyed. It works in Mega Man V, Mega Man V DX and both with Mega Buster Restoration.

> You need your own Mega Man V (USA) (SGB Enhanced) ROM: 524,288 bytes, CRC32 `72e6d21d`. The download contains no game data, no patch and no code generated from either. The launcher builds the game on your computer from your own copy.

## Download

| Platform | File |
|---|---|
| Windows x64 | `mega-man-v-0.6.0-windows-x64.zip` |

The checksum is in `SHA256SUMS`. Extract the zip into a writable folder with a short path, open **MegaManVRecomp**, click **Choose ROM…** and wait for the build. The first build needs an internet connection: it downloads about 210 MB of build tools and SDL2, and takes a few minutes. You need about 1.5 GB free.

The launcher is not signed, so Windows may show a SmartScreen prompt the first time you open it.

## What is new

- **Rumble.** Strongest first: a destroyed boss, Mega Man destroyed, Mega Man hit, a charged shot, and a light tap for a destroyed enemy. A weaker one does not cut a stronger one short. It changes nothing in the game, and controllers without rumble ignore it.
- **One switch, three places.** Rumble is on by default. Turn it off on the launcher's Enhancements page, with **Rumble** in the F10 menu during play, or with the Rumble setting in RecompLauncher; all three change the same setting.
- **From source.** `MMV_RUMBLE=0` or `1` overrides the setting for one run, `scripts\launcher_play.cmd` takes `--rumble-on` and `--rumble-off`, and `scripts\test.ps1` checks which rumbles each built game asks for on a test route, and on which frames.

## Updating from 0.5.0

Extract this download over your 0.5.0 folder, or update in RecompLauncher. The games you have are rebuilt once, from the ROMs the last build kept, so you are not asked for the files again. Your saves and settings are kept.

## Known limitations

- Rumble has not been felt on a controller during testing: the tests check which rumbles the game asks for and when, not the motors. How strong and how long each one is was chosen without trying it and may change in a later version.
- The rumble for a destroyed boss comes from reading the game's code; no boss was reached in testing. The others were all seen on test routes.
- The F10 menu's Rumble box has not been clicked by hand; the launcher's box and the environment variable have been tested.
- Mega Buster Restoration is tested on one route in each game; its shots have not been tried against enemies or bosses.
- Only Mega Buster Restoration 2.0.1 and Mega Man World 5 DX 1.6.2 are supported.
- Windows x64 only. Setup needs Windows PowerShell, so it is not expected to work through Proton or Wine; that is untested.
- Later stages have not been played through in any of the games, and the enhancements have not been tried in a boss fight or the final stages.
- Super Game Boy borders and palettes are not shown.

## Credits

Mega Man World 5: Mega Buster Restoration is by Tony Jih (tonyjih), with the Mega Buster Mk II icon and the fully charged shot palette by Kensuyjin33. Mega Man World 5 DX is by Kensu William and Marc Max, with kindlypatrick. This project is not affiliated with any of them or endorsed by them, and it does not distribute their patches. Thank you to them for the hacks.
