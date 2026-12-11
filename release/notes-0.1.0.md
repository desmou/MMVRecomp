# Mega Man V Recomp v0.1.0

The first public version: **Mega Man V** for Game Boy as a native Windows program that you build from your own ROM, with four optional enhancements.

> You need your own Mega Man V (USA) (SGB Enhanced) ROM: 524,288 bytes, CRC32 `72e6d21d`. This release is source only. It contains no game data and no code generated from it.

## What is in it

- A build script that checks your ROM, fetches GB Recompiled at a pinned commit, translates the ROM to C and compiles it.
- **No sprite flicker**: every sprite on a scanline is drawn.
- **No slowdown**: the game no longer drops frames when a scene is busy.
- **Weapon quick-switch**: change weapon with Q / E or the controller shoulder buttons, without opening the menu.
- **Automatic save**: progress is saved as it changes, and the password screen is filled in for you.
- RecompLauncher support from a source checkout.

## Known limitations

- Windows x64 only. You need git, CMake, Ninja and clang installed.
- Tested through the opening, the password screen and the start of the first stage. Later stages have not been played through.
- The enhancements have not been tried in a boss fight or the final stages.
- Super Game Boy borders and palettes are not shown.

See the README for setup, controls and the full status list.
