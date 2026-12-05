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
1. 合并 `phase-s` 分支至 `main`。
2. 正式启动 **Phase P0（引擎与前端基线）**：
   - **P0.1**：`tools/engine.py` + `.upstream-ref`（锁定 `droidplay-core`）+ `patches/series`（迁移 `build-seeds`）；
   - **P0.2**：将 S8 已验证的品牌/包名/PKCS12 密钥/16 KB `.so` 对齐与 `DM_SAVE` 隔离沉淀为正式 `patches/brand/`；
   - **P0.3**：将 S5/S7 已验证的 `spv.zip` 压缩、OBB 推送寻址与 `GameAppSaves` 暂停菜单导出/导入沉淀为正式 `patches/android/`；
   - **P0.4**：`BrandConfig` 单点配置 + NX2Apple `frontend/` 四层 SwiftPM 底座迁移。
