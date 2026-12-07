# CastNX Phase P2 验证报告（打包精简 · 跨端存档与空间清理 · Mali 上游 PR）

> 日期：2026-12-07  
> 分支：`phase-p2`（基于 `v0.1.0` / `94ee6ab`）  
> 引擎基线：`enjoyerofslop/droidplay-core@f9c4792d9a86` + 9 个补丁（`key 53e2453f0bf0`）

---

## 1. P2.1 · 免 JDK / 免 Android `build-tools` 精简打包

### 实现摘要
- **预编译 DEX 模板**：新增 [tools/build_dex_template.py](../../tools/build_dex_template.py) 并入仓 [tools/dex_template/classes.dex](../../tools/dex_template/classes.dex)（`161,116` 字节，SHA-256 `ae1be3ec40f25af933a2567e4eedebdaac2c2f986c363c5e5e6248d326e12e0f`，来源 `engine/dm/android/java` SHA-256 `095421af1ddeef155f7d01f0fbbbf04b2e0e0b592a159a86b2824f9cc2b2d3bf`）与 [tools/dex_template/default_icon.png](../../tools/dex_template/default_icon.png) + [manifest.json](../../tools/dex_template/manifest.json)，并接入 `tools/ci_check.py` 防漂移门禁。
- **纯 Python 封包与 v2 签名补丁**：新增 `patches/android/0005-android-add-jdk-free-mkapk-and-apksign-standalone-ap.patch`（严格仅移植 `shirai91/nx2android` 的 MIT `nxnative/` 子目录 `mkapk.py` 与 `apksign.py`，未触碰无许可证部分）：
  - `dm/android/tools/apksign.py`：磁盘流式 ZIP32 写入器（`.so` 按 `ZIP_STORED` + `16 KiB` 页对齐、`resources.arsc` / `spv.zip` / `RomFS.img` 4 字节对齐、其余资产 `ZIP_DEFLATED`），1 MiB 分块流式 APK Signature Scheme v2 SHA-256 签名，以及基于 macOS 系统 `/usr/bin/openssl` 的免 JDK PKCS#12（`.p12`）生成/解析（兼容既有 OpenJDK `keytool` 生成的 `castnx-user.p12`）。
  - `dm/android/tools/mkapk.py`：面向 CastNX 独立游戏包的二进制 `AndroidManifest.xml` 与 `resources.arsc` 编码器（动态从 `AndroidManifest.game.xml` 读取 `GameStart`/`GameActivity` 类名，精确对齐 `aapt2` 框架属性 ID 与主题）。
  - `dm/android/tools/build_apk.py` & `scripts/build_android_from_nsp.py`：`--game-app` 默认走免 JDK `mkapk + apksign + classes.dex` 路径，无需 `OpenJDK`、`aapt2`、`d8`、`zipalign`、`apksigner` 与 `platforms/android-35`（保留 `--legacy-sdk-pack` 回退开关）。
- **Swift 前端适配**：更新 [ToolchainProbe.swift](../../frontend/Sources/CastNXCore/ToolchainProbe.swift)（探测 DEX 模板与 `mkapk`，就绪时报告「免 JDK 精简打包」且不再要求 JDK 21 / `build-tools`）、[KeystoreManager.swift](../../frontend/Sources/CastNXCore/KeystoreManager.swift)（免 `keytool` 直接用系统 `/usr/bin/openssl` 生成 `castnx-user.p12`）与 [ExportPipelineRunner.swift](../../frontend/Sources/CastNXCore/ExportPipelineRunner.swift)（透传 `CASTNX_DEX_TEMPLATE`）。

### 实测证据（[tools/tests/test_p2_jdk_free_apk.py](../../tools/tests/test_p2_jdk_free_apk.py)）
- **零 JDK / 零 SDK 隔离环境**：在裁剪后 `PATH=/usr/bin:/bin` 且不传 `--sdk` 的环境中执行 `build_apk.py --game-app`，成功生成独立游戏 APK。
- **外部权威工具交叉核验**：
  - `tools/spike_profile.py verify-apk`：包名 `io.github.wufulin.castnx.game.t0100a3501946e000`、权限/Provider 派生字段、全部 `.so` `ZIP_STORED` 且 `16 KiB` 对齐全部通过。
  - Google `apksigner verify --verbose --print-certs`：`Verified using v2 scheme (APK Signature Scheme v2): true`。
  - **密钥无缝继承校验**：直接读取本机 v0.1.0 OpenJDK `keytool` 生成的 `castnx-user.p12` 签名，证书 SHA-256 指纹与 `apksigner` 验签结果逐字节一致（`1aa1373a...`），保证用户升级至免 JDK 打包后可直接覆盖安装旧包而不丢存档。
  - `aapt2 dump badging` / `aapt2 dump xmltree` 与 `zipalign -c -P 16 -v 4`：全部返回 0 通过。
- **OPPO Find X10 真机现场覆盖装机与运行实测（2026-12-07）**：
  - 在 `env -i PATH=/usr/bin:/bin`（零 JDK、零 Android SDK、`--sdk` 省略）环境下，以既有 `castnx-user.p12` 从《歧路旅人 2》共享种子重打完整独立包 `OCTOPATH_TRAVELER_II_jdkfree.apk`（`372,918,165` 字节 / `356 MB`，`versionName=p2-jdkfree`，耗时 **`3.30 s`**）；全部 4 个 `.so`（`libdmhost_0100A3501946E000.so`、`libadrenotools.so`、`libhook_impl.so`、`libmain_hook.so`）通过 `16 KiB` 对齐与 `apksigner verify` v2 验签，证书 SHA-256（`1aa1373ab9bdfeac...`）与 v0.1.0 OpenJDK 产物逐字节一致。
  - 在已装有 v0.1.0 版本的 OPPO Find X10（Android 17 / ColorOS V17.0.0）上执行 `adb install -r` 直接覆盖安装：**`12 s` 返回 `Success`**，免卸载、`firstInstallTime` 保持 `2026-12-06 17:04:15`（手机内部存档保留），`versionName` 更新为 `p2-jdkfree`。
  - 现场拉起 `GameStart` → `GameActivity`，免手选自动挂载 `5.87 GB` 外置 `.romfs`，进入《歧路旅人 2》标题画面稳定渲染 2,200+ 帧（`frame time p50 16.66 ms`，`GPU p50 13.14 ms`，`0` 条 `[RED]` 报错）。

---

## 2. P2.2 · 跨端存档互推中心与存储空间可视化清理（`FreeSpaceView`）

### 实现摘要
- **跨端存档中心**：
  - 核心与状态层：[SaveVaultManager.swift](../../frontend/Sources/CastNXCore/SaveVaultManager.swift)、[SaveCenterStore.swift](../../frontend/Sources/CastNXModel/SaveCenterStore.swift)。
  - 界面层：[SaveCenterView.swift](../../frontend/Sources/CastNXLauncher/SaveCenterView.swift)，并从 Home 底部动作栏、顶栏设备弹窗与进度完成卡提供直达入口。
  - 能力：实测展示 Mac（`CastNX/saves/<TID>/`）与手机（`/sdcard/Android/media/<pkg>/{export,import}`）状态；打包与 `GameAppSaves.java` 字节兼容的 `saves/<TID>/...` ZIP 并做 SHA-256 校验推送（推送前先清旧 `import/*.zip`）；恢复到 Mac 前强制展示包内条目与 TitleID 预览，并先自动生成 `mac-snapshots/pre-restore-*.zip` 回滚快照，且绝不触碰 `phone-backups/` 与 `mac-snapshots/`。
- **空间清理与存储总览（移植自 S2Arm，保留 `Apache-2.0` 文件头）**：
  - 核心与状态层：[StorageManager.swift](../../frontend/Sources/CastNXCore/StorageManager.swift)、[StorageStore.swift](../../frontend/Sources/CastNXModel/StorageStore.swift)。
  - 界面层：[FreeSpaceView.swift](../../frontend/Sources/CastNXLauncher/FreeSpaceView.swift)（文件头完整保留 `SPDX-License-Identifier: Apache-2.0` 与 `Modified for CastNX` 说明，并纳入 `CastNXLauncherTests` 自动化校验）。
  - 保护护栏：编译期 `StorageDeletablePartID` 仅包含 5 类可重建项（`buildWork`、`buildSeed`、`macApp`、`androidExport`、`coverCache`），运行期 `validateDeletableURL` 拒绝一切 `saves/`、`keystore/`、`keys/`、`config/` 及 CastNX 数据根外路径，构建进行中禁止清理；UI 中存档行仅展示绿色锁标与「已加锁」徽章、**无勾选框**，并提供一键跳转「存档中心」。

### 实测证据
- **单元测试**：`PhaseP2CoreTests`（4/4 PASS）与 `PhaseP2ModelTests`（2/2 PASS）覆盖免 JDK OpenSSL 密钥生成、Mac 导出/预览/覆盖恢复（验证 `pre-restore-*.zip` 自动生成与 `phone-backups/` 保留）、模拟 ADB 校验推送、存档/密钥/外部源文件删除拦截、出包忙态拦截，以及清理 Android 导出副本后游戏库徽章同步更新。
- **真机现场抽检与实盘修复（OPPO Find X10 · 2026-12-07）**：
  - 现场检查真实 Mac 数据目录时捕获并闭环修复一项关键路径差异：`dm/mac/launcher.c` 实际将 `DM_ROOT` 设为 `CastNX/saves/<TID>/`（内含约 `181 MB` Metal `pso_archive/` 与 `pso_user.tsv`），而 `DM_SAVE` 为子目录 `CastNX/saves/<TID>/save/`（设备存档为 `save_device/`）。已修正 `CastNXPaths` 与 `SaveVaultManager` 仅读写 `save/` 与 `save_device/`，确保互推与恢复绝不打包或误删 `pso_archive/` 与 `pso_user.tsv`（已新增回归单测）。
  - 执行 `CASTNX_LIVE_SAVE_TEST=1 swift test --filter testLiveSaveCenterBidirectionalRoundtripOnFindX10` 与 `CASTNX_LIVE_HARDWARE_TEST=1 swift test --filter testLiveHardwareProbeOnFindX10AndMac` 全绿通过：实时识别 `OPPO Find X10 · MT6993 · Android 17 · 剩余 152.4 GB · GPU Mali-G1-Ultra MC12` 与「免 JDK 精简打包」就绪；成功拉取 Find X10 `export/0100A3501946E000-20261206-222601.zip`、预览并安全恢复至隔离沙箱 `saves/0100A3501946E000/save/MJSystemData`（保留 `pso_archive/`），随后重打包并经机端 `sha256sum` 校验（`578188f68b1cf9d7...`）推回手机 `import/` 并清理测试临时包。
- **WindowServer 实时截图走查**：`CastNXLauncherTests.testVisualWalkthroughScreenshotCapture` 捕获 `01`～`13` 全套 13 张实时截图并逐张视觉核验：
  - `11-save-center.png`：Mac/手机双卡、历史快照列表、互推按钮禁用/可用视觉层次与底部安全提示均清晰无遮挡。
  - `12-free-space-game.png`：5 项可释放类别与 3 项受保护类别（「游戏存档与手机备份快照 · 已加锁」、诊断日志、外部原始文件）同屏首屏完整可见，存档行无勾选框，勾选实时汇总字节数与底部永久删除警告准确。
  - `13-free-space-overview.png`：磁盘容量条、CastNX 总占盘与共享分项总和严格一致，存档与密钥行均带绿色锁标，底部可一键进入单款游戏分项清理。

---

## 3. P2.3 · Mali 路径问题最小复现与上游 PR

### 定位与修复（上游 PR：[enjoyerofslop/droidplay-core#567](https://github.com/enjoyerofslop/droidplay-core/pull/567)）
围绕 Mali `!vertexPipelineStoresAndAtomics` 重写器 `dm/android/spv_readonly.h` 与测试脚本 `dm/tools/tests/test_spv_readonly.py` 定位并修复 4 个可最小复现缺陷：
1. **误报（违反 `VUID-RuntimeSpirv-NonWritable-06340`）**：`spv_readonly.h:43` 无条件经由 `OpLoad (61)` 传递 `root[to] = root[from]`，导致从只读 SSBO 读取普通标量/向量并传入 `OpFunctionCall (57)` 时将该 SSBO 误判为 `WRITTEN` 并漏加 `NonWritable`。
2. **漏报写原子操作**：`spv_readonly.h:46` 遗漏 `OpAtomicFMinEXT (5614)`、`OpAtomicFMaxEXT (5615)`、`OpAtomicFlagTestAndSet (318)` 与 `OpAtomicFlagClear (319)`（同级 `spv_nostore.h:36,39` 已覆盖），导致被这些原子写入的缓冲被错误标记为 `NonWritable`。
3. **遗漏指针合流指令**：前向单 `root[id]` 传播无法覆盖 `OpBitcast (124)`、`OpSelect (169)` 与 `OpPhi (245)` 的双分支来源；改为同 `2 × bound` scratch 契约下的后向 `WRITTEN` 传播（仅在结果类型为存储 `OpTypeImage(Sampled=2)` 或存储/图像 `OpTypePointer` 时穿透 `OpLoad`）。
4. **macOS 宿主测试构建失败**：`test_spv_readonly.py` 此前直接调用 NDK 的 `clang -shared` 在 macOS 上触发 `ld64.lld: error: library not found for -lSystem`；现与 `test_spv_nostore.py` 对齐采用 `xcrun clang` + `-Wall -Wextra -Werror`，并补充 5 组最小 `spirv-as` / `spirv-val` 回归测试。

### 实测证据
- **上游 PR 已提交**：`https://github.com/enjoyerofslop/droidplay-core/pull/567`，同步固化为本仓补丁 `patches/android/0006-android-fix-spv-readonly-mali-write-tracking-and-ato.patch`（`Upstream-Status: Submitted`）。
- **单元测试（NDK 28.2.13676358，`-Wall -Wextra -Werror`）**：`test_spv_readonly.py`（7/7 + 语料 1 项）、`test_spv_nostore.py`（4/4）、`test_spv_vsfrag.py`（6/6）、`test_spv_narrow.py`（3/3）全绿。
- **真实游戏着色器全量验证（`DM_SPV_DIR` + `spirv-val --target-env vulkan1.1`）**：
  - 《歧路旅人 2》（`3,820` 个顶点着色器模块）：`6` 个添加 `NonWritable`、`0` 写入残留，与修改前逐字节一致且全部通过 `spirv-val`。
  - 《宝可梦 剑》（`36,686` 个顶点着色器模块）：`4` 个添加 `NonWritable`、`0` 写入残留，与修改前逐字节一致且全部通过 `spirv-val`。

---

## 4. 全量验证门禁结果

| 门禁命令 | 结果 |
|---|---|
| `python3 -B tools/ci_check.py` | **PASSED**（含 DEX 模板校验、Token 零漂移、品牌隔离、Swift 四层边界与 `< 800` 行检查） |
| `python3 -B tools/engine.py check` | **PASSED**（9 个补丁在 `f9c4792d9a86` 上全量干净应用，key `53e2453f0bf0`） |
| `python3 -B -m unittest discover -s tools/tests -v` | **10/10 PASSED**（含免 JDK/SDK APK 构建 + `apksigner`/`aapt2`/`zipalign` 交叉校验） |
| `swift test --package-path frontend` | **PASSED**（33 项：默认 29 通过 / 4 项环境开关跳过；实机探针与真机存档互推专项全绿，0 失败） |
