# Runtime patch

`gb-recompiled-runtime.patch` is applied by `scripts/build.ps1` to GB Recompiled at the commit in `framework_pins.txt`. It adds the sprite-limit and slowdown options, the weapon-switch actions and the hooks that `src/mmv_enhancements.c` uses. It also lets a launcher name one folder for the game's settings and saves (`MMV_DATA_DIR`, or RecompLauncher's `RECOMPLAUNCHER_DATA`) and how the window opens (`MMV_FULLSCREEN`).

The lines this patch adds are licensed under GPL-3.0-only, like the rest of this project. The surrounding lines it quotes come from GB Recompiled, copyright arcanite24, under the MIT license in `LICENSE.gb-recompiled`.

To change it, edit the files in the `gb-recompiled` checkout and export again:

```powershell
git -C gb-recompiled diff > patches\gb-recompiled-runtime.patch
```
