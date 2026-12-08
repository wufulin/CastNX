# Third-Party Licenses & Upstream Attributions

The project is licensed under the [MIT License](LICENSE). The table below lists every upstream it integrates, ports from, or references, with the license and how it may be used. Copyright holders are taken from each project's LICENSE file (checked 2026-12-05); see [NOTICE](NOTICE).

## 1. May be included or fetched on demand (permissive)

| Component | Repository | License | Use |
|---|---|---|---|
| droidplay-core | [enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core) | MIT | ARM64 engine base (pinned commit + patch queue) |
| nxnative | [seedds/nxnative](https://github.com/seedds/nxnative) | MIT | Upstream of droidplay-core |
| NX2Apple | [LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple) | MIT | Launcher base, `engine.py` patch queue, Apple patches (BC→ASTC, `DMMSLTR1` trailer, Route C shared shell, `DeviceControl`/`ShellInstall`) |
| bcdec | [iOrange/bcdec](https://github.com/iOrange/bcdec) | MIT OR Unlicense | CPU BC1–7 texture block decoder (bundled via droidplay-core / `apple/0002` for non-BC iOS GPUs) |
| MacNativeGames | [ly05010419/MacNativeGames](https://github.com/ly05010419/MacNativeGames) | MIT | Optional on-demand Mac tuned engine (12 titles) |
| kid-with-sword-remake | [cheemu21/kid-with-sword-remake](https://github.com/cheemu21/kid-with-sword-remake) | MIT | Optional on-demand OoT (Switch 2) tuned engine |
| no-lag-kart | [kingbumi31/no-lag-kart](https://github.com/kingbumi31/no-lag-kart) | MIT | Optional on-demand Mario Kart World tuned engine |
| S2Arm | [jhaizhou-ops/S2Arm](https://github.com/jhaizhou-ops/S2Arm) | **Apache-2.0** | Launcher views ported with headers kept and changes marked |
| Swap2-Native / BananaNative | [mamcjr/Swap2-Native](https://github.com/mamcjr/Swap2-Native), [Raphix91/BananaNative](https://github.com/Raphix91/BananaNative) | MIT | Switch 2 on Android reference |
| nx2android (`nxnative/` subtree only) | [shirai91/nx2android](https://github.com/shirai91/nx2android) | MIT (subtree) | `mkapk.py`, `apksign.py` for JDK-free packaging (P2). **The rest of the repo has no license and is not used** |
| libadrenotools | [bylaws/libadrenotools](https://github.com/bylaws/libadrenotools) | BSD-2-Clause | Custom Vulkan driver loading on Adreno (via droidplay-core) |
| liblinkernsbypass | [bylaws/liblinkernsbypass](https://github.com/bylaws/liblinkernsbypass) | BSD-2-Clause | Android Bionic linker namespace bypass (via libadrenotools) |
| kirikae | [Cor3Duo/kirikae](https://github.com/Cor3Duo/kirikae) | MIT OR Apache-2.0 | Windows x64 generic engine candidate |
| totk-pc-recomp | [valentderah/totk-pc-recomp](https://github.com/valentderah/totk-pc-recomp) | MIT | Windows per-game engine |
| mkw-recomp | [adriadam10/mkw-recomp](https://github.com/adriadam10/mkw-recomp) | MIT | Windows per-game engine (downloads NVIDIA `nvdisasm`/`ptxas` under NVIDIA's license on the user's machine) |
| dynarmic | [lioncash/dynarmic](https://github.com/lioncash/dynarmic) | 0BSD | Windows 11 x64 `droidplay-core` host A64→x64 JIT recompiler (W2, with bundled MIT/BSD externals: fmt, mcl, robin-map, xbyak, zydis) |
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
