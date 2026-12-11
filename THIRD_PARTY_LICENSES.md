# Third-Party Licenses & Upstream Attributions

The project is licensed under the [MIT License](LICENSE). The table below lists every upstream it integrates, ports from, or references, with the license and how it may be used. Copyright holders are taken from each project's LICENSE file (checked 2026-12-05); see [NOTICE](NOTICE).

## 1. May be included or fetched on demand (permissive)

| Component | Repository | License | Use |
|---|---|---|---|
| karto-engine | [wufulin/karto-engine](https://github.com/wufulin/karto-engine) | MIT | Karto's own four-platform unified engine repository (pinned commit, D-016), built on `droidplay-core` & `nxnative` |
| droidplay-core | [enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core) | MIT | Upstream Android / Vulkan engine lineage inherited by `karto-engine` |
| nxnative | [seedds/nxnative](https://github.com/seedds/nxnative) | MIT | Upstream of droidplay-core & `karto-engine` (Phase E0b merged up to `61b000a36`) |
| Ryujinx (shader translation libs, v1.3.2) | [Ryujinx/Ryujinx](https://github.com/Ryujinx/Ryujinx) | MIT | `Ryujinx.Graphics.Shader`, `Ryujinx.Common`, `Spv.Generator` used by `dmsh_xlate` via `karto-engine` |
| libopus (1.5.2) | [xiph/opus](https://github.com/xiph/opus) | BSD-3-Clause | Native host `hwopus` audio decoder across macOS / iOS / Android / Windows (via `karto-engine`) |
| dav1d (1.5.4) | [videolan/dav1d](https://code.videolan.org/videolan/dav1d) | BSD-2-Clause | Software AV1 movie decoder for `hle_movie_av1.c` (via `karto-engine`) |
| libvpx (v1.17.0) | [webmproject/libvpx](https://chromium.googlesource.com/webm/libvpx) | BSD-3-Clause (+ PATENTS) | VP9 movie decoder for `hle_movie.c` (via `karto-engine`) |
| stb_vorbis (1.22) | [nothings/stb](https://github.com/nothings/stb) | MIT OR Public Domain | Ogg Vorbis audio decoder for WebM movies (via `karto-engine`) |
| lzham_codec (`d379b1f`) | [richgel999/lzham_codec](https://github.com/richgel999/lzham_codec) | Public Domain | Decompressor for LZHAM-compressed `.DATNX` shader archives in `dm/gfx/tools/` (via `karto-engine`) |
| smol-v | [aras-p/smol-v](https://github.com/aras-p/smol-v) | Public Domain | Compact SPIR-V decoder/encoder in `dm/gfx/tools/smolv/` (via `karto-engine`) |
| SPIRV-Cross (`41c2648c`, core + MSL subset) | [KhronosGroup/SPIRV-Cross](https://github.com/KhronosGroup/SPIRV-Cross) | Apache-2.0 OR MIT (**elected: MIT**) | Runtime SPIR-V → MSL fallback on Apple Vulkan layer (`dm/gfx/vk/vk_spirv.cpp`, via `karto-engine`; all 18 vendored files audited as `Apache-2.0 OR MIT` or `MIT`, used under MIT) |
| Vulkan-Headers (1.4.363) | [KhronosGroup/Vulkan-Headers](https://github.com/KhronosGroup/Vulkan-Headers) | Apache-2.0 OR MIT (**elected: MIT**) | Vulkan C API headers (via `karto-engine`, used under MIT) |
| NX2Apple | [LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple) | MIT | Launcher base, `engine.py` patch queue, Apple patches (BC→ASTC, `DMMSLTR1` trailer, Route C shared shell, `DeviceControl`/`ShellInstall`) |
| bcdec | [iOrange/bcdec](https://github.com/iOrange/bcdec) | MIT OR Unlicense | CPU BC1–7 texture block decoder (bundled via droidplay-core / `apple/0002` for non-BC iOS GPUs) |
| MacNativeGames | [ly05010419/MacNativeGames](https://github.com/ly05010419/MacNativeGames) | MIT | Optional on-demand Mac tuned engine (12 titles) |
| kid-with-sword-remake | [cheemu21/kid-with-sword-remake](https://github.com/cheemu21/kid-with-sword-remake) | MIT | Optional on-demand OoT (Switch 2) tuned engine |
| no-lag-kart | [kingbumi31/no-lag-kart](https://github.com/kingbumi31/no-lag-kart) | MIT | Optional on-demand Mario Kart World tuned engine |
| Swap2-Native / BananaNative | [mamcjr/Swap2-Native](https://github.com/mamcjr/Swap2-Native), [Raphix91/BananaNative](https://github.com/Raphix91/BananaNative) | MIT | Switch 2 on Android reference |
| nx2android (`nxnative/` subtree only) | [shirai91/nx2android](https://github.com/shirai91/nx2android) | MIT (subtree) | `mkapk.py`, `apksign.py` for JDK-free packaging (P2). **The rest of the repo has no license and is not used** |
| libadrenotools | [bylaws/libadrenotools](https://github.com/bylaws/libadrenotools) | BSD-2-Clause | Custom Vulkan driver loading on Adreno (via droidplay-core) |
| liblinkernsbypass | [bylaws/liblinkernsbypass](https://github.com/bylaws/liblinkernsbypass) | BSD-2-Clause | Android Bionic linker namespace bypass (via libadrenotools) |
| totk-pc-recomp | [valentderah/totk-pc-recomp](https://github.com/valentderah/totk-pc-recomp) | MIT | Windows per-game engine |
| mkw-recomp | [adriadam10/mkw-recomp](https://github.com/adriadam10/mkw-recomp) | MIT | Windows per-game engine (downloads NVIDIA `nvdisasm`/`ptxas` under NVIDIA's license on the user's machine) |
| dynarmic | [lioncash/dynarmic](https://github.com/lioncash/dynarmic) | 0BSD | Windows 11 x64 `karto-engine` host A64→x64 JIT recompiler (W2, with bundled MIT/BSD externals: fmt, mcl, robin-map, xbyak, zydis) |
| Boost (headers only) | [boostorg/boost](https://github.com/boostorg/boost) | BSL-1.0 | Header-only containers/ICL required at build time by `dynarmic` (fetched into user toolchain dir on demand) |
| llvm-mingw | [mstorsjo/llvm-mingw](https://github.com/mstorsjo/llvm-mingw) | ISC / Apache-2.0 WITH LLVM-exception | Portable `x86_64-w64-mingw32` Clang + LLD + winpthreads toolchain for building `dm/windows_x64` on Windows 11 x64 |
| Tauri 2 (and Rust crates: serde, serde_json, sha2, zip, thiserror, chrono) | [tauri-apps/tauri](https://github.com/tauri-apps/tauri) | MIT OR Apache-2.0 | Windows 11 x64 launcher shell & cross-platform Rust core (`windows/`, D-009) |
| Manrope | [sharanda/manrope](https://github.com/sharanda/manrope) | SIL OFL 1.1 | UI typeface (bundled in macOS & Windows desktop clients) |

## 2. Must NOT be copied into this repository

| Project | License | Allowed relationship |
|---|---|---|
| zFitness/nx2androidX (now nx2arm), pavelgajdo/Hokkaido | GPL-3.0 | Reference only |
| Lucas-blip-png/dkb-pc-recomp, OpenSmash-Ultimate/ssbu-recomp, Coz-0/smo-recomp, drakolordx7/switch2-recomp, drakolordx7/nxrecomp | GPL-3.0 | At most an external program the user obtains and runs separately |
| SwitchRECOMP-Dev/Switch2RECOMP | AGPL-3.0 | Not integrated |
| peiikai/LASRecomp, darkuni/cruisn-blast-recomp, ChrisColeTech/nxrs, zeldaret/botw, MonsterDruide1/OdysseyDecomp | None / NOASSERTION | Not integrated |
