# Mega Man V Recomp v0.6.0 — Rumble

This release adds **controller rumble**. The Game Boy has none, so it follows what the game does: your controller shakes when Mega Man is hit or destroyed, when he fires a charged shot or hits a boss, and when an enemy or a boss is destroyed. It works in Mega Man V, Mega Man V DX and both with Mega Buster Restoration.

> You need your own Mega Man V (USA) (SGB Enhanced) ROM: 524,288 bytes, CRC32 `72e6d21d`. The download contains no game data, no patch and no code generated from either. The launcher builds the game on your computer from your own copy.

## Download

| Platform | File |
|---|---|
| Windows x64 | `mega-man-v-0.6.0-windows-x64.zip` |

The checksum is in `SHA256SUMS`. Extract the zip into a writable folder with a short path, open **MegaManVRecomp**, click **Choose ROM…** and wait for the build. The first build needs an internet connection: it downloads about 210 MB of build tools and SDL2, and takes a few minutes. You need about 1.5 GB free.

The launcher is not signed, so Windows may show a SmartScreen prompt the first time you open it.

## What is new

- **Rumble.** These are the Medium strength; Low is 60 percent of it and High 130 percent. A weaker rumble does not cut a stronger one short. It changes nothing in the game, and controllers without rumble ignore it.

  | Event | Rumble |
  |---|---|
  | Boss destroyed | Strong, 1.2 s |
  | Mega Man destroyed | Strong, 0.6 s |
  | Mega Man hit | Medium, 0.15 to 0.25 s: longer and stronger the more life the hit took |
  | Charged shot | Light, 0.1 s |
  | Boss hit | A very light tap |
  | Enemy destroyed | A very light tap, at most one every 0.2 s |

- **The same table as Mega Man 7.** The [Mega Man 7 recompilation](https://github.com/desmou/MM7Recomp) uses these rumbles too.
- **One switch, three places.** Rumble is on, at Medium, by default. Turn it off or choose Low, Medium or High on the launcher's Enhancements page, in the F10 menu during play, or in RecompLauncher's settings; all three change the same settings. Changing the strength in the F10 menu gives a short sample rumble.
- **From source.** `MMV_RUMBLE=0` or `1` and `MMV_RUMBLE_STRENGTH=low`, `medium` or `high` override the settings for one run, `scripts\launcher_play.cmd` takes `--rumble-on`, `--rumble-off`, `--rumble-low`, `--rumble-medium` and `--rumble-high`, and `scripts\test.ps1` checks which rumbles each built game asks for on two test routes, on which frames, for how long and how strongly, at each strength.

## Updating from 0.5.0

Extract this download over your 0.5.0 folder, or update in RecompLauncher. The games you have are rebuilt once, from the ROMs the last build kept, so you are not asked for the files again. Your saves and settings are kept.

## Fixed

- A game folder that was moved or copied, with its `recompdata` folder, now builds again. Before, the build failed if the old folder was gone, or compiled against the old folder's runtime if it was still there.

## Known limitations

- Rumble has not been felt on a controller during testing: the tests check which rumbles the game asks for, when and for how long, not the motors. How strong and how long each one is was chosen without trying it and may change in a later version.
- The rumbles for a boss hit and a destroyed boss come from reading the game's code; no boss was reached in testing. The others were all seen on test routes, but never several enemies destroyed at once, so the limit on enemy taps is untested.
- The F10 menu's Rumble box and strength choice have not been clicked by hand, so its sample rumble is untested; the launcher's choices and the environment variables have been tested.
- Mega Buster Restoration is tested on one route in each game; its shots have not been tried against enemies or bosses.
- Only Mega Buster Restoration 2.0.1 and Mega Man World 5 DX 1.6.2 are supported.
- Windows x64 only. Setup needs Windows PowerShell, so it is not expected to work through Proton or Wine; that is untested.
- Later stages have not been played through in any of the games, and the enhancements have not been tried in a boss fight or the final stages.
- Super Game Boy borders and palettes are not shown.

## Credits

Mega Man World 5: Mega Buster Restoration is by Tony Jih (tonyjih), with the Mega Buster Mk II icon and the fully charged shot palette by Kensuyjin33. Mega Man World 5 DX is by Kensu William and Marc Max, with kindlypatrick. This project is not affiliated with any of them or endorsed by them, and it does not distribute their patches. Thank you to them for the hacks.
