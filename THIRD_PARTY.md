# Credits and licenses

| Component | How this project uses it | Upstream |
| --- | --- | --- |
| GB Recompiled by arcanite24 | The recompiler and the Game Boy runtime. The build fetches it at commit `9150f87` and applies `patches/gb-recompiled-runtime.patch`. GB Recompiled uses the MIT license. The lines the patch adds are this project's and use GPL-3.0-only; the upstream lines it quotes remain under the MIT license, whose notice is kept in `patches/LICENSE.gb-recompiled`. | [Source](https://github.com/arcanite24/gb-recompiled/tree/9150f87d82fa98abcb6ea22329170463f9702eb8) · [Included license](patches/LICENSE.gb-recompiled) |
| Command Mission Recomp launcher | The launcher's layout, palette, owner-drawn controls and icon script are adapted from it. GPL-3.0-only. The artwork here is drawn from shapes in `launcher/view.cpp`; no game art is used. | [Source](https://github.com/desmou/MMXCMRecomp) |
| Dear ImGui | GB Recompiled vendors it for the settings menu. MIT license. | [Source](https://github.com/ocornut/imgui) |
| SDL2 2.32.10 | Windowing, input and audio. The build downloads the official MinGW development package, and the built game loads `SDL2.dll`. zlib license. | [SDL licensing](https://www.libsdl.org/license.php) |
| LLVM runtime libraries | A locally built game loads `libc++.dll`, `libunwind.dll` and `libwinpthread-1.dll` copied from the compiler that built it. | [llvm-mingw](https://github.com/mstorsjo/llvm-mingw) |
| cmake-clang-v1 build-tool pack 1.0.14 | When no build tools are installed, setup downloads this MIT-licensed pack into the `toolchain` folder. It holds llvm-mingw, CMake, Ninja and other tools, each under its own license; the pack's `LICENSE.TXT` and `README.md` carry the publishers' notices. No download of this project contains it. | [Toolchain releases](https://github.com/RetroPortingToolKit/RetroPorting-Toolchains/releases) |
| Mega Man World 5 DX 1.6.2 by Kensu William (kensuyjin33, graphics) and Marc Max (marc_max, reverse engineering and hacking), with initial palettes for some stages by kindlypatrick | The optional Mega Man V DX game is built from their colorization patch, which each player downloads from the authors' page and supplies. The patch is their work and is not included, redistributed or downloaded by this project. `dx_identity.txt` holds only its size and checksums, and `entry_points_dx.txt` only addresses. This project is not affiliated with or endorsed by its authors. | [Mega Man World 5 DX](https://www.marcrobledo.com/game-boy/mega-man-world-5-dx/) |
| Mega Man World 5: Mega Buster Restoration 2.0.1 by Tony Jih (tonyjih), with the Mega Buster Mk II icon and the fully charged shot palette by Kensuyjin33 | The optional games with the Mega Buster are built from their patches, which each player downloads from the hack's releases page and supplies. The patches are their work and are not included, redistributed or downloaded by this project; the hack's repository states no license. `buster_identity.txt` holds only the patches' sizes and checksums, and `entry_points_buster.txt` and `entry_points_dxbuster.txt` only addresses. The hack's published source was read to learn which memory it uses; none of its text is included here. This project is not affiliated with or endorsed by its authors. | [Mega Man World 5: Mega Buster Restoration](https://github.com/tonyjih/Mega-Man-World-5-Mega-Buster-Restoration) |
| Mega Man disassembly by iimarckus | Consulted while locating routines in the game. None of its text is included here. | [Source](https://github.com/iimarckus/megaman) |
| PyBoy | Used during development as the reference emulator for frame comparisons. Not included and not needed to build or play. | [Source](https://github.com/Baekalfen/PyBoy) |

## Code included in the downloads

| Component | Shipped code and corresponding notices |
| --- | --- |
| This project | Each download contains the launcher, `MegaManVRecomp.exe`, and the complete source it was built from, at the commit named in its `SOURCE_REVISIONS` file. |
| GB Recompiled | The `gb-recompiled` folder holds the recompiler and runtime source at the pinned commit with this project's runtime patch already applied, and its MIT license. |
| llvm-mingw runtime | The launcher is statically linked with libc++, compiler-rt and the mingw-w64 runtime from llvm-mingw 20260616, under the Apache License 2.0 with LLVM exceptions and the mingw-w64 runtime licenses. [Source and licenses](https://github.com/mstorsjo/llvm-mingw) |

No download and no part of this repository contains the game, its ROM, the Mega Man World 5 DX patch, a Mega Buster Restoration patch, a patched ROM or code generated from any of them. Each third-party component retains its own license.
