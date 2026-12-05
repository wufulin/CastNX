# 进度与交接账本（progress.md）

## 2026-12-05 · 方案审核、定名 CastNX 与 PR #1 独立复审闭环

### 已完成
1. **首版方案审核**：归档快照见 [docs/reviews/2026-12-05-plan-review.md](docs/reviews/2026-12-05-plan-review.md)。识别出 `droidplay-core` 已实现 Android 路线、首版工期严重低估及 `OmniNX` 撞名三大问题。
2. **核心决策落盘**（见 [docs/05-decision-log.md](docs/05-decision-log.md) D-001～D-008）：
   - **D-001**：ARM64 家族基于锁定版本的 `droidplay-core` + 补丁队列；
   - **D-002 / D-008**：四端覆盖（macOS · iOS · Android · Windows 11 x64，不支持 Windows on Arm）；
   - **D-003**：Windows 产物由后续独立的 Windows 版启动器在本机构建；
   - **D-004**：Android 采用每款游戏独立 APK，并在 MVP 内补齐自动装机、`.romfs` 自动寻址与游戏内存档导出/导入；
   - **D-005**：MVP 聚焦 Home、出包页（Mac + Android）、密钥强制备份、空间预检、进度页与 adb 安装；
   - **D-006**：验证机为 OPPO Find X10（天玑 9600，Mali GPU）与 RTX 4060 游戏本；
   - **D-007**：品牌定名为 **CastNX**（反向域名 `io.github.wufulin.castnx`），GitHub 仓库与本地目录已改名。
3. **完成 PR #1 独立复审修复**：
   - 对齐 `.NET SDK 10` 等真实依赖说明，消除 MVP（P0/P1）与 P2 的排期倒挂，修正 Windows 引擎与 `nxnative` 专属 `RomFS.img` / `build-seeds` 的管线边界；
   - 修正特调引擎存档互通标注、Switch 2 免密钥非阻断引导、拼音检索拼写与弹窗排版，重绘双语架构图并加固 `tools/ci_check.py` 防护门禁。

### 下一步
1. 合并 PR #1 到 `main`（✅ 已完成）。
2. 启动 **Phase S（Spike）**：在 OPPO Find X10 与开发 Mac 上按 [docs/01-android-spec.md](docs/01-android-spec.md) 第 6 节逐项跑通 `droidplay-core` 验证清单（闸门 G1）。

---

## 2026-12-05 · Phase S（Spike）全部 8/8 项及闸门 G1 闭环通过

### 已完成
1. **工具链与隔离脚本就绪**：新增 [tools/spike_profile.py](tools/spike_profile.py)（S1 设备画像 + 16 KB 对齐检测）、[tools/spike_run.py](tools/spike_run.py)（独立 `HOME` 沙箱隔离），并修复 [tools/ci_check.py](tools/ci_check.py) 对 `engines/` / `.venv/` / `toolchains/` 的统一跳过规则。
2. **Phase S 全部 8/8 项真机实测通过（闸门 G1 放行）**（详录见 [docs/reviews/phase-s-spike-report.md](docs/reviews/phase-s-spike-report.md)）：
   - **S1**：OPPO Find X10（`PMW110`，MT6993，`Mali-G1-Ultra MC12`，4 KB 页，Vulkan 1.3.305 / 177 扩展，Android 17 / ColorOS V17.0.0，11.04 GiB RAM，`/data` 剩余 177.65 GiB）。
   - **S2 + S3 + S4**：《歧路旅人 2》v1.1.1（`0100A3501946E000`）264 s 产出 `331 MB` APK + `5.5 GB` `.romfs`，经 ColorOS `InstallGuideActivity` 装机并由 OBB 自动免手选挂载；卡纳尔布来因实机进局 `26–29 fps`（`GPU p50 9.8–11.2 ms`，`PSS 3.41 GiB`，0 报错）。
   - **S5**：《宝可梦 剑》v1.3.2（`0100ABF008968000`，含 2 项 DLC / 41,516 着色器）通过 `spv.zip` 压缩补丁将 `2.83 GiB` 着色器压至 `0.88 GiB` 突破独立 APK 上限；Find X10 3D 进局锁稳 **`30 fps`**（`GPU p50 16.4–22.6 ms`，首启 575 条管线累计编译 `8.42 s`，`PSS 1.70 GiB`，0 报错）。
   - **S6**：同一棵 `droidplay-core` 树复用解包缓存产出 `7.6 GB` Mac `.app`（`io.github.wufulin.castnx.macgame.0100a3501946e000`），Apple M5 Pro Metal `1920×1080` 出画正常（`GPU p50 5.6–5.9 ms`）。
   - **S7**：在独立 APK 暂停菜单补齐 `GameAppSaves` 导出/导入（`Android/media/<pkg>/{export,import}`），实测手机导出槽位 1 → Mac `.app` 读取进局并写出槽位 2（`MJSaveData2`）→ 推回手机确认导入（自动备份 `pre-import-*.zip` + `GameStart` 冷启前原子换档）→ 手机成功加载进局，双向闭环通过。
   - **S8**：使用 CastNX 独立包名 `io.github.wufulin.castnx.game.t<tid>`、私有 PKCS12 密钥 `castnx-user.p12` 与 `.so` `ZIP_STORED` 16 KB 对齐重封两款游戏，均通过 `spike_profile.py verify-apk` 并在 Find X10 上四包同机共存零冲突。
3. **回馈上游（2 个 PR 已提交）**：
   - [enjoyerofslop/droidplay-core#564](https://github.com/enjoyerofslop/droidplay-core/pull/564)：修复多包 `.nsz` 更新路径未刷新 Bug（含回归测试，114/114 通过）。
   - [enjoyerofslop/droidplay-core#565](https://github.com/enjoyerofslop/droidplay-core/pull/565)：`spv.zip` 内部 `ZIP_DEFLATED(level=1)` + 外层 APK `ZIP_STORED`，解锁 > 2 GiB 着色器游戏的 `--game-apk` 打包（JDK 21 全量 113/113 零跳过通过）。

### 下一步
1. 合并 `phase-s` 分支至 `main`（PR #2 已提交）。
2. 正式启动 **Phase P0（引擎与前端基线）**（✅ 已完成，见下方记录）。

---

## 2026-12-05 · Phase P0（引擎与前端基线）全部 4/4 项完成

### 已完成
1. **PR #2 与 Spike 空间清理**：
   - `phase-s` 已推送至远端并创建 PR #2（`wufulin/CastNX#2`）。
   - 清理本机与手机 Spike 临时构建产物：Mac 可用空间由 `44 GiB` 回收至 **`84 GiB`（+40 GiB）**，Find X10 可用空间由 `146 GiB` 回收至 **`178 GiB`（+32 GiB）**。
2. **P0.1 · 锁版本引擎管理与 `build-seeds`**：
   - 新增 [.upstream-ref](.upstream-ref)（锁定 `enjoyerofslop/droidplay-core@f9c4792d9a86`）、[tools/brand_config.py](tools/brand_config.py)、[tools/engine.py](tools/engine.py)（支持 `sync` / `stale` / `status` / `check` / `stamp-key` / `export` / `tree`）及 [patches/series](patches/series) + [patches/README.md](patches/README.md)。
   - 新增跨端共享构建种子补丁 `patches/apple/0001-build-add-shared-castnx-build-seeds-cache-for-mac-an.patch`（`dm/tools/build_seed.py` Schema v1 + APFS CoW 克隆 + `DMROMFS1` 完整性校验，同时接入 `build_ipa_from_nsp.py` 与 `build_android_from_nsp.py`）。
3. **P0.2 · 品牌、包名、签名密钥与 `DM_SAVE` 隔离**：
   - `patches/brand/0001-…`：独立 Android 包名 `io.github.wufulin.castnx.game.t<tid>`、Manifest 包名派生字段（permission / provider authority / taskAffinity）重写、CastNX 隔离数据目录、私有 PKCS12 密钥 `castnx-user.p12` 与 `.so` `ZIP_STORED` + 16 KB 对齐。
   - `patches/brand/0002-…`：macOS `DM_SAVE` / `DM_ROOT` 重定向至 `~/Library/Application Support/CastNX/saves/<tid>`、日志至 `~/Library/Logs/CastNX/`、iCloud 存档至 `CastNX Saves`，Mac/iOS 默认 Bundle ID 切换至 `io.github.wufulin.castnx.{macgame,iosgame}.<tid>`。
4. **P0.3 · Android 独立 APK 闭环补丁**：
   - 固化已提交上游的 PR #564（`.nsz` 更新路径刷新）与 PR #565（`spv.zip` 压缩），并新增 `--install-game-apk` 64 MiB 分块 SHA-256 校验推送 + `.romfs.sha256` 同哈希跳过、`GameStart` 自动发现 `Android/media/<pkg>/*.romfs` 以及 S7 实机验证通过的暂停菜单 `GameAppSaves` 导出/导入。
5. **P0.4 · 四层 SwiftPM 前端底座**：
   - 建立 [frontend/Package.swift](frontend/Package.swift)：`CastNXCore`（纯 Foundation/CryptoKit：`BrandConfig`、`CastNXPaths`、`EngineLayout`、`PlatformTarget`、`GameInputClassifier`）→ `CastNXModel`（`@MainActor`，零 SwiftUI/AppKit：`LibraryStore`、`EngineStatusStore`、`AppStore`）→ `CastNXLauncher`（`CastNXTheme`、`CastNXRootView`）→ `CastNXApp`。
   - Swift `EngineLayout.stampKey` 与 Python `tools/engine.py stamp-key` 实现字节级 SHA-256 一致；`tools/ci_check.py` 与 `.github/workflows/ci.yml` 新增四层导入边界及黄金测试门禁。
6. **全量验证门禁**：
   - `python3 tools/ci_check.py`：PASSED
   - `python3 tools/engine.py check`：PASSED（7 个补丁在 `f9c4792d9a86` 上全量干净应用）
   - `python3 -m unittest discover -s tools/tests -v`：7/7 PASSED（含真机工具链 `aapt2` + `javac` + `d8` + `zipalign -P 16` + `apksigner` PKCS12 黄金 APK 测试）
   - `swift test --package-path frontend`：7/7 PASSED（Swift 6.4.2，零警告零失败）

### 下一步
1. 推送 `phase-p0` 并合入（待 PR #2 合并后基于 `main` 开 PR #3）。
2. 启动 **Phase P1（MVP 启动器 · 闸门 G2 → v0.1.0）**：
   - **P1.1**：设计 Token（`design/tokens.json` → Swift 常量）与内嵌 Manrope 字体（保留 S2Arm Apache-2.0 文件头与变更标注）；
   - **P1.2**：Home 画廊、封面海报、搜索与拖入归组；
   - **P1.3～P1.6**：出包页、adb 设备与 `df /data` 空间预检、签名密钥强制备份弹窗与进度页。
