# Phase E0a 实机回归报告（闸门 GE0a · Android Find X10 + macOS + 跨端存档）

> 日期：2026-12-11  
> 引擎提交：[`wufulin/karto-engine@3642d6470bbc`](https://github.com/wufulin/karto-engine/commit/3642d6470bbcb52641b0ff19a8aca5602b38b8a2)（标签 `v0.6.0-e0a-base`，相对 `droidplay-core@f9c4792d9a86` 固化 18 项 `app.karto` 补丁 + 1 项现场捕获的 Android/Win64 `nvn_bcdec.c` CMake 编译修复）  
> 测试设备：OPPO Find X10（`PMW110`，MT6993 / `Mali-G1-Ultra MC12`，ColorOS V17 / Android 17，USB ADB 端口 `15626`）+ Apple Silicon Mac（macOS 26.7 / Xcode 27.2 / `.NET 10.0.404` / NDK `28.2.13676358`）  
> 隔离方式：全链路使用独立沙箱 `KARTO_DATA_DIR=/tmp/karto-ge0a`、`app.karto.*` 包名与 `karto-user.p12` 私有密钥，未触碰本机任何既有数据目录或旧包。

---

## 1. 现场捕获并根治的回归阻塞 Bug

首轮在 Mac 上用 NDK 编译 Android 宿主 `libdmhost_0100A3501946E000.so` 时，GE0a 实机回归直接捕获一处隐蔽的跨端编译回归（单元测试此前未覆盖 NDK C 编译）：

- **现象**：`dm/gfx/tex/nvn_bcdec.c:102` 报错 `undeclared function 'dispatch_apply'` 与 `blocks support disabled`。
- **根因**：Phase I 引入的 iOS A16 非 BC 纹理补丁（原 `apple/0002`）在 `dm/gfx/tex/` 下新增了 Apple 专属的 `nvn_bcdec.c`（既使用 GCD `dispatch_apply` Block，又定义了 `#define BCDEC_IMPLEMENTATION`，与 `dm/android/gfx_vk.c:77` 的 `BCDEC_IMPLEMENTATION` 冲突），而 `dm/android/CMakeLists.txt` 与 `dm/windows_x64/CMakeLists.txt` 均通过 `file(GLOB GFX_C ... ${DM}/gfx/tex/*.c)` 将其一并编入。
- **根治**：直接在 `wufulin/karto-engine` 主干提交 [`3642d647`](https://github.com/wufulin/karto-engine/commit/3642d6470bbcb52641b0ff19a8aca5602b38b8a2)：在 Android 与 Windows x64 的 `CMakeLists.txt` 中过滤排除 `nvn_bcdec.c`，并为其 `dispatch_apply` 分支增加 `#if defined(__APPLE__) && defined(__BLOCKS__)` 条件编译兜底。同步更新主仓 `.upstream-ref` 后，两款游戏 Android NDK 宿主均在 7–8 秒内一次编过。

---

## 2. 实机验收汇总

| 平台 / 校验项 | 样本 | 实测结果 | 关键实测指标 |
|---|---|---|---|
| **Android（Find X10 · 2D/HD-2D）** | 《歧路旅人 2》v1.1.1（`0100A3501946E000`，双 `.nsz`） | **PASS** | 免 JDK `mkapk` + `apksign` 产出 `356 MB` APK（`app.karto.game.t0100a3501946e000`）+ `5.5 GB` `.romfs`（4/4 `.so` 16 KB 对齐）；USB 推送 `36.6 MB/s`（`153.1 s`）；免手选自动挂载 `.romfs`；首启至 1,273 帧 **`0` `[RED]`**，frame time `p50 16.77 ms`（`~59.6 fps`），`GPU p50 11.96 ms`，71 条图形管线 + 23/23 后台管线零失败，`TOTAL PSS 2.77 GiB` |
| **Android（Find X10 · 3D + 2 DLC）** | 《宝可梦 剑》v1.3.2（`0100ABF008968000`，XCI + 更新 + 2 DLC） | **PASS** | 总构建 `241 s`（41,516 着色器全量翻译 0 失败，NDK 宿主 8 s，免 JDK APK 46 s），产出 `956 MB` APK（`app.karto.game.t0100abf008968000`）+ `12.12 GiB` `.romfs`（4/4 `.so` 16 KB 对齐）；USB 推送 `50.2 MB/s`（`247.4 s`）；与《歧路旅人 2》及两个历史 `io.github.wufulin.castnx.game.*` 包**四包同机共存零冲突**；免手选自动挂载进入洛兹会长 3D 体育场开场过场，**`0` `[RED]`**，frame time `p50 32.65 ms`（锁稳 `30 fps`），`GPU p50 22.08 ms`，134 条图形管线 `1,500 ms` 零失败，`TOTAL PSS 1.54 GiB` |
| **macOS（Apple Silicon · 共享种子复用）** | 《歧路旅人 2》v1.1.1（从 `build-seeds/0100A3501946E000` 零解包/免 `prod.keys` 构建） | **PASS** | `load seed` APFS CoW `0:00`；`13,980 / 13,980` Metal 着色器与 `160.1 MB` `applegpu_g17s` 管线归档打包出 `7.7 GB` `.app`（`app.karto.macgame.0100a3501946e000`，总耗时 `859 s`）；`DM_LAUNCHER=0` 实机启动 **`0` `[RED]`**，1,910 组管线 `12.6 s` 全部预建零失败，事务性 `DM_SAVE` 隔离在 `KARTO_DATA_DIR/saves/0100A3501946E000/`，日志隔离在 `~/Library/Logs/Karto/` |
| **Mac ↔ Find X10 跨端存档双向闭环** | 《歧路旅人 2》（`app.karto.game.t0100a3501946e000` ↔ `app.karto.macgame.0100a3501946e000`） | **PASS** | ① 手机端保存初始设置后经暂停菜单 `[Export]` 产出 `latest.zip`（`2,170 B`，内含 `saves/0100A3501946E000/MJSystemData` `1,889 B`，SHA-256 `d2549322c28c1f8a…`）；② Mac `.app` 恢复并加载该 `MJSystemData` 实机运行至 344 帧，**`0` `[RED]`**，`GPU p50 5.71 ms`、`submit+present p50 2.12 ms`；③ 回传 `from-mac-ge0a.zip` 至手机 `Android/media/app.karto.game.t0100a3501946e000/import/` 并执行 `[Import & Close]`，自动生成 `pre-import-0100A3501946E000-*.zip` 回滚备份，冷启原子换档后 **`0` `[RED]`**、帧时 `p50 16.68 ms`（稳锁 `60 fps`） |
| **iOS（iPhone 15 共享壳）** | — | **本轮延后** | 用户显式指示「iOS 先不回归」，留待后续补测 |
| **Windows 11 x64（RTX 4060）** | — | **待开机补测** | 宿主机 `wufulin win11`（`tcp://192.168.0.105:6767`）本轮持续离线；`3642d647` 已同步修复 `dm/windows_x64/CMakeLists.txt`，Rust 30/30 与 Python W2/W3 单测全绿，实机 `.exe` 编译与进局待 Win11 上线后补齐 |

---

## 3. 五项自动化验证门禁

在 `wufulin/karto-engine@3642d6470bbc`（`0` 补丁，stamp key `fdf8fdb34ef4`）上全量验证：

- `python3 -B tools/ci_check.py`：**PASSED**
- `python3 -B tools/engine.py check`：**OK**
- `python3 -B -m unittest discover -s tools/tests -v`：**24/24 PASSED**
- `swift test --package-path frontend`：**ALL PASSED**（0 失败）
- `cargo test --manifest-path windows/Cargo.toml -p karto-core -p karto-core-cli`：**30/30 PASSED**
