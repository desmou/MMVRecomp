# Credits and licenses

| Component | How this project uses it | Upstream |
| --- | --- | --- |
| GB Recompiled by arcanite24 | The recompiler and the Game Boy runtime. The build fetches it at commit `9150f87` and applies `patches/gb-recompiled-runtime.patch`. GB Recompiled uses the MIT license. The lines the patch adds are this project's and use GPL-3.0-only; the upstream lines it quotes remain under the MIT license, whose notice is kept in `patches/LICENSE.gb-recompiled`. | [Source](https://github.com/arcanite24/gb-recompiled/tree/9150f87d82fa98abcb6ea22329170463f9702eb8) · [Included license](patches/LICENSE.gb-recompiled) |
| Dear ImGui | GB Recompiled vendors it for the settings menu. MIT license. | [Source](https://github.com/ocornut/imgui) |
| SDL2 2.32.10 | Windowing, input and audio. The build downloads the official MinGW development package, and the built game loads `SDL2.dll`. zlib license. | [SDL licensing](https://www.libsdl.org/license.php) |
| LLVM runtime libraries | A locally built game loads `libc++.dll`, `libunwind.dll` and `libwinpthread-1.dll` copied from your own compiler installation. | [llvm-mingw](https://github.com/mstorsjo/llvm-mingw) |
| Mega Man disassembly by iimarckus | Consulted while locating routines in the game. None of its text is included here. | [Source](https://github.com/iimarckus/megaman) |
| PyBoy | Used during development as the reference emulator for frame comparisons. Not included and not needed to build or play. | [Source](https://github.com/Baekalfen/PyBoy) |

This repository contains no game, no ROM and no code generated from one. Each third-party component retains its own license.
