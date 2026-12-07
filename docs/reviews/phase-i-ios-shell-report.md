# CastNX Phase I 验证报告（I1 · iOS 26+ 共享壳出包与 iPhone 15 真机实测）

> 日期：2026-12-07  
> 分支：`phase-i`（基于 `v0.2.0` / `2067f40`）  
> 引擎基线：`enjoyerofslop/droidplay-core@f9c4792d9a86` + 12 个补丁（`key 856a63999fdb`）  
> 测试设备：物理 **iPhone 15**（`iPhone15,4`，Apple A16 GPU，无硬件 BC 纹理支持，iOS `27.2.1`）+ 开发机 Apple Silicon Mac（macOS `26.7.3`，Xcode `27.2` Metal `32023.922` / iOS SDK `26+`）

---

## 1. 架构与交付总览

对照 [docs/03-implementation-plan.md](../03-implementation-plan.md) Phase I（`I1`）与 [docs/00-master-architecture.md](../00-master-architecture.md) 许可证/品牌红线，CastNX 采用 **Route C（共享壳 + 每款游戏独立 `DmGame<TID>.framework` + `DMMSLTR1` 着色器尾挂 `romfs.img`）** 路线，参考 MIT 许可的 `LNPANDY/NX2Apple` 设计模式，全部构建在锁版本 `droidplay-core@f9c4792d9a86` 补丁队列之上，并实现与既有 `org.nxnative.*` / NX2Apple 应用的完全品牌与容器隔离：

### 1.1 引擎补丁队列新增（`patches/apple/0002`～`0004`，合计 12 项补丁）
- [0002-ios-add-bc-cpu-decode-and-gpu-bc-to-astc-4x4-transco.patch](../../patches/apple/0002-ios-add-bc-cpu-decode-and-gpu-bc-to-astc-4x4-transco.patch)
  - 针对无硬件 BC 压缩纹理支持的 iPhone GPU（如 iPhone 15 / A16），引入 Metal GPU 计算着色器实现 **BC1–BC3 → ASTC 4×4 实时转码（1 B/px）** 与 **BC1–BC5 GPU 解压**，并集成 MIT/Public-Domain `bcdec.h` 提供 CPU 兜底解码（`BC6H → RGB9E5` 半内存解码、BC7、3D 纹理），移除 `dm/ios/Sources/main.m` 对非 BC GPU 的硬阻断。
- [0003-ios-support-DMMSLTR1-shader-trailer-in-romfs.img.patch](../../patches/apple/0003-ios-support-DMMSLTR1-shader-trailer-in-romfs.img.patch)
  - 在 `16 KiB` 页对齐的 `romfs.img` 尾部追加 64 字节魔数 `DMMSLTR1` 着色器归档尾挂（仅存储 `.metallib` 包，避免把上万条小文件直接塞进 iOS 应用沙箱或 `.app` 签名体积）；保持 Android `fd:` 挂载路径与 `DMROMFSID1` 身份尾挂字节级不变。
  - 回归验证：`dm/tools/tests/test_msl_trailer.py`（3/3 PASS），Mac `dmhost` 与 iOS `compile_check.py` 编译零错误。
- [0004-ios-add-shell-framework-build-mode-for-CastNX-shell.patch](../../patches/apple/0004-ios-add-shell-framework-build-mode-for-CastNX-shell.patch)
  - 为 `scripts/build_ipa_from_nsp.py` 增加 `--shell-framework`（`DM_FRAMEWORK_ONLY`）模式，产出独立可动态加载的 `DmGame<TID>.framework`（`loader: "FH"`、`DmGameMarker.m`、`ShellGlue.h/.m`、`gen_manifest.py`、`.msl-cache/<TID>.json`）。
  - 关键编译标志固定：`-mcpu=apple-m1`（避免在 A16 / M1 上触发 I8MM `SIGILL`）与 `-D_mh_execute_header=_mh_dylib_header`（使 `getsectiondata()` 正确读取动态框架自身 Mach-O 头）。
  - 回归验证：`compile_check.py` 覆盖 266 个默认文件 + 8 个 shell-framework 文件，0 失败。

### 1.2 CastNX 独立 iOS 26+ 共享壳（[ios-shell/](../../ios-shell/)）
- 工程模板与构建脚本：[project-shell.yml](../../ios-shell/project-shell.yml)、[build_shell.sh](../../ios-shell/build_shell.sh)
- 应用源码：[ShellApp.swift](../../ios-shell/App/ShellApp.swift)、[ShellCatalogue.swift](../../ios-shell/App/ShellCatalogue.swift)、[ShellLibraryView.swift](../../ios-shell/App/ShellLibraryView.swift)、[ShellMain.m](../../ios-shell/App/ShellMain.m)、[ShellEngine.h](../../ios-shell/App/ShellEngine.h)、[ShellGlue.h](../../ios-shell/App/ShellGlue.h)、[Shell-Bridging-Header.h](../../ios-shell/App/Shell-Bridging-Header.h)
- 品牌与隔离特性：
  - 默认 Bundle ID：`io.github.wufulin.castnx.shell`（URL Scheme `castnx`，与既有 `org.nxnative.*` 零重叠）。
  - 权限配置：`com.apple.developer.kernel.increased-memory-limit = true`（付费开发者团队启用，免费团队自动降级剥离该 entitlement 并显式提示内存上限差异）。
  - 支持 `.nxpart.NNN` 断点续传分块自动拼接与 64 字节 `DMMSLTR1` 尾挂完整性校验，支持 `DM_SHELL_PLAY=<TID>` 自动直进指定游戏与按游戏隔离的事务存档目录 `Documents/games/<TID>/save.work`。

### 1.3 SwiftPM 四层前端集成（`CastNXCore` → `CastNXModel` → `CastNXLauncher` → `CastNXApp`）
- **CastNXCore**：新增 [AppleDeviceControl.swift](../../frontend/Sources/CastNXCore/AppleDeviceControl.swift)（`xcrun devicectl` 封装）、[AppleDeviceDiscovery.swift](../../frontend/Sources/CastNXCore/AppleDeviceDiscovery.swift)（USB/Wi-Fi 设备识别 + 芯片/BC 纹理探测 + Keychain 签名团队枚举）、[IOSShellLibrary.swift](../../frontend/Sources/CastNXCore/IOSShellLibrary.swift)（`ios-shell/shell.json` 与已嵌入框架清单管理）、[IOSShellInstall.swift](../../frontend/Sources/CastNXCore/IOSShellInstall.swift)（APFS CoW 克隆 `RomFS.img` + `DMMSLTR1` 尾挂追加、自动处理 Bundle ID 冲突与免费团队降级、`256 MiB` `.nxpart.NNN` 断点续传分块推送兜底）。解锁 [PlatformTarget.swift](../../frontend/Sources/CastNXCore/PlatformTarget.swift) 中的 `.iOS`，并在 [ToolchainProbe.swift](../../frontend/Sources/CastNXCore/ToolchainProbe.swift)、[ExportPipelineRunner.swift](../../frontend/Sources/CastNXCore/ExportPipelineRunner.swift)、[BuildLogParser.swift](../../frontend/Sources/CastNXCore/BuildLogParser.swift)、[StorageManager.swift](../../frontend/Sources/CastNXCore/StorageManager.swift) 完成工具链探测、5 阶段里程碑、失败恢复和存储清理接入。
- **CastNXModel**：新增 [AppleDeviceStore.swift](../../frontend/Sources/CastNXModel/AppleDeviceStore.swift) 与 [ExportSessionPreflight.swift](../../frontend/Sources/CastNXModel/ExportSessionPreflight.swift)（保持 `frontend/Sources/` 下单文件最大仅 `616` 行，远低于 800 行 CI 上限），更新 [AppStore.swift](../../frontend/Sources/CastNXModel/AppStore.swift)、[EngineStatusStore.swift](../../frontend/Sources/CastNXModel/EngineStatusStore.swift)、[ExportSessionStore.swift](../../frontend/Sources/CastNXModel/ExportSessionStore.swift)、[LibraryStore.swift](../../frontend/Sources/CastNXModel/LibraryStore.swift)。
- **CastNXLauncher**：新增 [IOSDeviceBarView.swift](../../frontend/Sources/CastNXLauncher/IOSDeviceBarView.swift)（iOS 设备与签名团队选择条、USB/Wi-Fi 连接态徽章及 Wi-Fi 场景插线提示、A16 BC→ASTC 徽章、顶栏设备弹窗 iOS 分区），更新 [ExportView.swift](../../frontend/Sources/CastNXLauncher/ExportView.swift)、[ExportEngineDrawerView.swift](../../frontend/Sources/CastNXLauncher/ExportEngineDrawerView.swift)、[ExportSessionView.swift](../../frontend/Sources/CastNXLauncher/ExportSessionView.swift)、[SessionPlatformCardView.swift](../../frontend/Sources/CastNXLauncher/SessionPlatformCardView.swift)、[DeviceStatusViews.swift](../../frontend/Sources/CastNXLauncher/DeviceStatusViews.swift)、[PreflightOverlayView.swift](../../frontend/Sources/CastNXLauncher/PreflightOverlayView.swift)、[HomeView.swift](../../frontend/Sources/CastNXLauncher/HomeView.swift)、[TopBarView.swift](../../frontend/Sources/CastNXLauncher/TopBarView.swift)（保留所有 S2Arm `Apache-2.0` 文件头并标注修改）。

---

## 2. iPhone 15 真机端到端实测（《歧路旅人 2》v1.1.1）

### 2.1 构建与封装实测（复用 `build-seeds/0100A3501946E000`）

| 阶段 | 实测指标 | 结果 |
|---|---|---|
| 代码重写（`main` / `subsdk0` / `sdk`） | 耗时 `2 分 07 秒` | **PASS** |
| UE4.27 着色器切分 | `13,980` 条着色器，耗时 `42 秒` | **PASS** |
| iOS Metal 着色器离线编译 | `13,980 / 13,980` 全部成功，耗时 `11 分 28 秒`，着色器归档 `b-1a0d0a59a263.img`（`1.92 GiB`） | **PASS** |
| 独立游戏动态框架构建 | `DmGame0100A3501946E000.framework`（`144,770,486 B` / `138.1 MiB`，耗时 `2 分 30 秒`，完整导出 5 个 `dm_glue_*` 与 `dmgame_image_marker` 符号） | **PASS** |
| `romfs.img` 尾挂合成 | APFS CoW 克隆原始 `RomFS.img`（`5,869,756,997 B`），在 `16 KiB` 对齐偏移 `5869764608` 追加 `43,106` 个着色器条目尾挂（`2,061,365,661 B`），成品 `7,931,130,336 B`（`7.39 GiB`）；`DMROMFSID1` 身份尾挂（`index=a8e77466e8e7739c`）保持字节不变 | **PASS** |
| CastNX 共享壳构建与签名 | `CastNX.app`（`170,979,630 B` / `163.1 MiB`，嵌入 `DmGame0100A3501946E000.framework`，Bundle ID `io.github.wufulin.castnx.shell`，耗时 `22 秒`）；`codesign -vvv --verify --deep --strict` 有效且包含 `com.apple.developer.kernel.increased-memory-limit = true` | **PASS** |
| 真机安装与品牌共存 | `xcrun devicectl device install app` 耗时 `42 秒`；与机内既有 `org.nxnative.0100f43008c44000.*` 应用完全隔离共存、零冲突 | **PASS** |
| 真机推送 `romfs.img`（USB-C） | 经 USB-C 线推送 `7,931,130,336 B`（`7.39 GiB`）至 `Documents/games/0100A3501946E000/romfs.img`，实测耗时 **`226 秒`**（平均 **`33.5 MiB/s`**，零失败） | **PASS** |

> **Wi-Fi 传输实测对比与工程兜底**：此前在无线网络（`localNetwork`）下测试同一 `7.39 GiB` 镜像推送时，`devicectl` 速率约 `2.0 MB/s` 且设备息屏约 `764.7 MB` 处触发 `CoreDeviceError 7000` / POSIX `ECONNRESET (54)`。据此已在 [IOSShellInstall.swift](../../frontend/Sources/CastNXCore/IOSShellInstall.swift) 增加 `256 MiB` `.nxpart.NNN` 断点续传分块兜底（配对壳内 [ShellCatalogue.swift](../../ios-shell/App/ShellCatalogue.swift) 拼接），并在 [IOSDeviceBarView.swift](../../frontend/Sources/CastNXLauncher/IOSDeviceBarView.swift) 对 Wi-Fi 连接态给出 USB-C 线缆加速提示。

### 2.2 iPhone 15 实机进局运行日志实测

经 `DEVICECTL_CHILD_DM_SHELL_PLAY=0100A3501946E000` 实机拉起并完整回收沙箱日志 `Documents/shell-log.txt`、`Documents/shell-features.txt`（`castnx-shell-v1` / `msl-trailer-v1` / `parts-v1`）与 `Documents/games/0100A3501946E000/log.txt`（共 280 行，**`0` 条 `[RED]` 报错**）：

| 实测维度 | 日志实测值 |
|---|---|
| 金属设备与系统 | `Apple A16 GPU`，iOS `27.2.1`，宿主着色器库 14 个（`Apple metal version 32023.922`） |
| `DMMSLTR1` 着色器尾挂挂载 | `[nvn-mtl] shader libraries: embedded trailer in DM_ROMFS (b-1a0d0a59a263)`，`shader_map.tsv` 13,980 项 |
| 非 BC GPU 纹理转码路径 | `[nvn-mtl] no BC: BC1-3 transcoded to ASTC 4x4 on the GPU`；`no BC: BC1-5 decompressed on the GPU`；`BC6H textures decode to RGB9E5 (4 B/px)` |
| 管线预热 | 837 条记录（454 着色器、375 渲染管线、8 计算管线），6 并发工作线程 **`4.96 s`** 完成 |
| 稳态渲染帧率（Frame 301–600） | **`58.0 fps`**，帧时间 `p50 16.64 ms / p95 17.63 ms`，NVN `submit+present p50 2.68 ms / p95 4.47 ms`，**`GPU p50 13.73 ms / p95 14.92 ms / max 15.49 ms`** |
| 内存与热状态（Frame 600） | 常驻内存 `2335 MB`（`footprint 2336 MiB`），GPU 分配 `1162 MB`，**距系统内存上限余量 `1760 MB`**（受益于 `increased-memory-limit`），`thermal 1`，CPU 能耗 **`0.63 W`**（`10.9 mJ/帧`） |
| 音频输出 | `48000 Hz` / `5.00 ms` I/O 缓冲，`audio #0` 与 `audio #1` 各完成 `2000` 次回调、**`0 underruns`、`0.0 ms` 填零** |
| 存档隔离 | 事务挂载至 `Documents/games/0100A3501946E000/save.work`，仅在 `Commit` 时原子交换 |

---

## 3. 现场发现并闭环修复的 5 个问题

1. **框架补丁编辑重复块**：[0004-ios-add-shell-framework-build-mode-for-CastNX-shell.patch](../../patches/apple/0004-ios-add-shell-framework-build-mode-for-CastNX-shell.patch) 初版在 `build_ipa_from_nsp.py` 中误匹配生成 3 处多余 `if shell_fw:` 分支导致 `UnboundLocalError`；已清理并重生成补丁，`tools/engine.py sync --force && check` 通过。
2. **`romfs_image.py --replace-msl` 参数格式**：`--gfx-api` 与 `--chain` 须位于位置参数 `<IMAGE> <MSL_SRC>` 之前；已修正 [IOSShellInstall.swift](../../frontend/Sources/CastNXCore/IOSShellInstall.swift) 与 [test_phase_i_ios_shell.py](../../tools/tests/test_phase_i_ios_shell.py)。
3. **macOS `/var` → `/private/var` 符号链接重复项**：[IOSShellLibrary.swift](../../frontend/Sources/CastNXCore/IOSShellLibrary.swift) 的 `allEmbeddedFrameworkURLs()` 通过 `resolvingSymlinksInPath().standardizedFileURL` 规范化并按框架名去重。
4. **`build-seeds` `RomFS.img` 路径解析**：CastNX 共享种子实际将 `RomFS.img` 存放在 `extract/<pkg_ver>/RomFS.img`；已更新 [ExportPipelineRunner.swift](../../frontend/Sources/CastNXCore/ExportPipelineRunner.swift) 读取 `seed.json` 的 `pkg_ver` 优先定位。
5. **Wi-Fi 大文件推送断链兜底**：针对 `7.39 GiB` 镜像在 Wi-Fi 下息屏触发 `ECONNRESET` 的问题，补充 256 MiB `.nxpart` 断点续传分块回退与 UI USB-C 线缆建议。

---

## 4. 界面走查与全量验证门禁

- **WindowServer 实时截图走查**：`CastNXLauncherTests.testVisualWalkthroughScreenshotCapture` 捕获新增的 `14-export-ios-shell.png`（iPhone 15 + OPPO Find X10 双机同屏、签名团队与 A16 BC→ASTC 徽章）与 `15-session-ios-completed.png`（iOS 5 阶段里程碑与「仅限自用」完成卡），确认无遮挡、无截断。
- **合规与许可证同步**：已更新 [THIRD_PARTY_LICENSES.md](../../THIRD_PARTY_LICENSES.md)、[NOTICE](../../NOTICE)、[patches/README.md](../../patches/README.md) 并把 `ios-shell/` 纳入 [tools/ci_check.py](../../tools/ci_check.py) 品牌与代码隔离检查。
- **自动化验证门禁**（本次收尾全量复跑结果见提交前门禁输出）：
  - `python3 -B tools/ci_check.py`
  - `python3 -B tools/engine.py check`（12 项补丁干净应用于 `f9c4792d9a86`）
  - `python3 -B -m unittest discover -s tools/tests -v`（含 [test_phase_i_ios_shell.py](../../tools/tests/test_phase_i_ios_shell.py) 4 项）
  - `swift test --package-path frontend`（含 [PhaseICoreTests.swift](../../frontend/Tests/CastNXCoreTests/PhaseICoreTests.swift) 5 项与 [PhaseIModelTests.swift](../../frontend/Tests/CastNXModelTests/PhaseIModelTests.swift) 1 项）
