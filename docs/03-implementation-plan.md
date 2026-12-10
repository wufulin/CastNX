# 03 · 实施计划（MVP 优先，带决策闸门）

> 状态：**首轮四端闭环 28 / 28 项任务已完成（2026-12-09 · `v0.5.0` 已发布）**；自研引擎 **`karto-engine`（Phase E0a～E4）已按 [D-016](05-decision-log.md) 立项并启动 E0a 切换**，详案见 [08-karto-engine-spec.md](08-karto-engine-spec.md)。
> 原则：**先验证可行性，再投入界面**；每个阶段都有可运行的交付物、验收标准，以及「不达标怎么办」。

## 1. 路线总览

```mermaid
flowchart LR
    D["D 决策收尾 (已完成)\n定名 Karto · 仓库改名"] --> S["S Spike (1~2 周)\nFind X10 + Mac\ndroidplay-core 原样跑通"]
    S -->|"闸门 G1"| P0["P0 引擎与前端基线 (1~2 周)\n锁版本 + 品牌/包名补丁\n--game-apk 装机与存档导出补丁"]
    S -->|"不达标"| R["重新评估\n贡献给 droidplay / 补充测试机"]
    P0 --> P1["P1 MVP 启动器 (3~4 周)\nHome · 出包页 · 密钥备份\n空间预检 · 进度页 · adb 安装"]
    P1 -->|"闸门 G2: 发布 v0.1.0"| P2["P2 体验精简与扩展\n免 JDK mkapk 打包 · 存档中心 · 上游 PR"]
    P2 --> W["W Windows 11 x64 (见 04)\nW0 实测 → W1 Windows 启动器"]
    P2 --> I["I iOS 出包 (后续)"]
```

---

## 2. 阶段明细

### D · 决策收尾（已完成）

| ID | 任务 | 完成标准 |
|---|---|---|
| D1 | 确定新品牌名（见 [05-decision-log.md](05-decision-log.md) D-007） | ✅ 已定为 Karto |
| D2 | 全仓替换品牌，把 GitHub 仓库改名为 `wufulin/Karto` | ✅ 已完成，`python3 tools/ci_check.py` 通过，已合入 `main` |

### S · Spike：在真机上验证路线 B′（✅ 已完成 · 8/8 通过，见 [phase-s-spike-report.md](reviews/phase-s-spike-report.md)）

完整清单见 [01-android-spec.md](01-android-spec.md) 第 6 节。要点如下：

| ID | 任务 | 完成标准 |
|---|---|---|
| S1 | Find X10 设备画像 | 记录芯片、GPU、页大小、Vulkan 版本和可用内存 |
| S2 | 在 Mac 上原样构建 droidplay-core，用 `--game-apk` 出一款 2D 游戏的 APK | 成功产出 APK |
| S3～S5 | ColorOS 安装；2D 游戏进局；3D 游戏进局 | 能玩；记录帧率和首启着色器编译耗时 |
| S6 | 用同一棵树出 Mac `.app` | 能运行 |
| S7 | Mac ↔ 手机存档往返 | 验证导入/导出后两边都能读档 |
| S8 | 包名补丁验证 | 两款独立 APK 游戏能同时安装 |

**闸门 G1**：S2～S6 全部通过才进入 P0。任意一项两周内过不了，就回到决策记录重新评估。

### P0 · 引擎与前端基线（✅ 已完成 · 4/4 通过）

| ID | 任务 | 关键落点 | 完成标准 |
|---|---|---|---|
| P0.1 | `tools/engine.py`：基于 NX2Apple 改造，`.upstream-ref` 指向 droidplay-core，并迁移 `build-seeds` 补丁 | `tools/engine.py`、`.upstream-ref`、`patches/series` | `engine.py sync` 和 `engine.py check` 通过 |
| P0.2 | 品牌与包名隔离补丁：`app.karto.*`（含 Manifest 派生权限/Provider）、私有签名密钥路径、`DM_SAVE` 存档路径 | `patches/brand/` | 本机 NX2Apple / DroidPlay 数据不受影响；两款生成 APK 可同机共存且通过 16 KB 对齐检查 |
| P0.3 | 独立 APK 闭环补丁（落实 D-004）：扩展 `--game-apk` 支持 `adb install -r` 与外置 `.romfs` 推送（同哈希跳过）；`GameStart` 自动发现 `Android/media/<pkg>/` 下的 `.romfs`；暂停菜单增加 `[导出存档]` / `[导入存档]` | `patches/android/` | 超 2 GB 游戏推入手机后首启免手选 `.romfs`；不卸载即可导出存档到 `Android/media/<pkg>/export/` 并由 Mac 拉回 |
| P0.4 | `BrandConfig` 单点配置 + NX2Apple `frontend/` 四层 SwiftPM 底座（Core / Model / Launcher / App）迁移 | `frontend/Sources/KartoCore/BrandConfig.swift`、`tools/brand_config.py`、`frontend/` | `swift test` 通过；单文件均 `< 800` 行 |

### P1 · MVP 启动器（✅ 已完成 · 闸门 G2 通过，已发布 `v0.1.0`）

规范见 [02-ui-ux-design-spec.md](02-ui-ux-design-spec.md)。

| ID | 任务 | 复用来源 | 完成标准 |
|---|---|---|---|
| P1.1 | 设计 Token 与主题（客户端内嵌 Manrope 字体） | Karto 自研（MIT，见 D-012） | `design/tokens.json` 生成 Swift 常量 |
| P1.2 | Home：画廊、海报背景、搜索、拖入按 TitleID 归组、非阻断空状态引导（Switch 2 免密钥可直接拖入） | Karto 自研视图 + NX2Apple 的 `GameInputs.classify`（MIT） | 拖入混合目录能正确合并成一张游戏卡 |
| P1.3 | 出包页：四张平台卡、按平台显示引擎与准确存档互通提示的抽屉、按需拉取工具链（.NET 10 / Android SDK / NDK / CMake / JDK / adb） | Karto 自研视图 + NX2Apple 的 `EngineUpstream`（MIT） | 特调引擎只对匹配的游戏显示；多平台默认通用引擎 |
| P1.4 | adb 设备与预检层：`AdbClient`、`AndroidDeviceStore`、`adb shell df /data` 手机剩余空间检查，以及桌面端「备份手机存档」动作 | 新写 | Find X10 上每种连接状态与空间不足预检均可识别 |
| P1.5 | 签名密钥弹窗：首次生成或导入已有密钥时强制确认备份位置 | 新写 | 未完成备份无法进入 Android 出包 |
| P1.6 | 进度页：里程碑（含步骤 ⑤ ColorOS 手机端确认安装等待态、同哈希数据跳过推送）、失败恢复卡片、完成交付卡片 | Karto 自研视图（拆分 `< 800` 行，MIT） | 列出的失败情形都有对应修复按钮 |

**闸门 G2**：在 Find X10 和 Mac 上，各有一款 2D 游戏和一款 3D 游戏能从拖入一路走到进局，且手机独立 APK 存档能成功导出备份到 Mac。达到后发布 MVP（v0.1.0）。

### P2 · 打包精简与体验扩展（✅ 已完成 · 已发布 `v0.2.0`）

| ID | 任务 |
|---|---|
| P2.1 | 免 JDK / 免 Android `build-tools` 精简打包：预编译 DEX 模板 + `mkapk.py` / `apksign.py`（取自 `nx2android` 的 `nxnative/` MIT 子目录） |
| P2.2 | 跨端存档互推中心界面与存储空间可视化清理（Karto 自研 `FreeSpaceView`，存档行加锁） |
| P2.3 | Mali 路径问题整理成最小复现 PR 提交给 droidplay-core |

### W · Windows 11 x64（✅ W0 / W1 / W2 / W3 全部完成 · 已发布 `v0.4.0`～`v0.5.0`，详见 [04-windows-spec.md](04-windows-spec.md)）

W0 在 4060 游戏本上实测（`totk-pc-recomp` 1.4.3 双 `.nsz` 与早期 `kirikae` 基准）→ W1 Windows 启动器 MVP（Tauri 2 + Rust，免 Mac/JDK 双端出包）→ W2 `droidplay-core` x64 四端同源宿主（`dynarmic` + Vulkan + WASAPI）→ W3 Mac ↔ Win11 跨端存档双向迁移验收；随后按 [D-011](05-decision-log.md) 彻底退役 `kirikae`，收敛为 **`droidplay-x64`（四端同源默认通用）+ 单作特调**。

### I · iOS（✅ 已完成 · 已发布 `v0.3.0`，见 [phase-i-ios-shell-report.md](reviews/phase-i-ios-shell-report.md)）

复用 NX2Apple 的 ShellInstall 和 DeviceControl，以 iOS 26 为下限。

### E · 自研引擎 `karto-engine` 演进（进行中 · [D-016](05-decision-log.md)，详见 [08-karto-engine-spec.md](08-karto-engine-spec.md)）

建立自有 MIT 引擎仓 `wufulin/karto-engine`，分批直连 `seedds/nxnative`，并继续跟踪和回馈 `droidplay-core`。两个目标：**降低 Android（Mali / 骁龙）掉帧与发热**、**增加能玩的游戏数量**。原则是先剖析、后优化，Profile 收录数不等于可玩。

| ID | 任务 | 粗估工期 | 完成标准（闸门） |
|---|---|---|---|
| E0a | 建立 `wufulin/karto-engine`（MIT），原生固化 18 项补丁（`app.karto`），不引入上游新提交；主仓切换锁定并同步红线与文档 | 1～2 周 | **GE0a**：仓库切换、树哈希零漂移与五大门禁全绿；Find X10 / RTX 4060 / Mac / iPhone 15 回归出包进局且 `DM_SAVE` 四端互通（与 `v0.5.0` 一致） |
| E0b | 分 8～12 批合并 nxnative（约 2,379 个提交），新增 `verify_profiles.py` 与 `profiles_index.json` | 4～8 周 | **GE0b**：每批四个目标编译通过、两款回归游戏不退化；全部 `game.tsv` 三种目标零失败；自有游戏中新收录 Profile 的作品在 Find X10 上全部实测并记录 |
| E1 | Find X10 剖析（Perfetto + simpleperf + Mali 计数器），按线程拆分耗时 | 约 1 周 | **GE1**：剖析报告定位两款游戏的主瓶颈，锁定 E2 / E3 的优先级与阈值 |
| E2 | 只做 E1 证实有收益的回放优化（push_descriptor / dynamic_rendering / EDS + GPL / 异步录制 allowlist） | 4～8 周 | **GE2**：主瓶颈指标较 E1 基线下降 ≥ 25%（目标线），帧率不低于基线，零视觉回归，每项有开关 |
| E3 | 移植 `apple/0002` 的 BC1–3→ASTC 到 Vulkan，可选 ETC2 / EAC，ADPF 调参，Turnip 驱动导入 UI | 3～5 周 | **GE3**：转码部分显存 ≥ −70%、PSNR ≥ 38 dB；按 08 文档第 4 节规程，电流 ≥ −10% 或 15 分钟温升 ≥ −1.5 °C |
| E4 | Switch 2 Profile 与 mesh / meshemu 的 SPIR-V 校验；启动器按平台显示兼容徽章 | 2～3 周 | **GE4**：`spirv-val` 100% 通过；徽章与实测记录一致；没有自有 Switch 2 游戏时不写实机结论 |

---

## 3. 风险与预案

| 风险 | 预案 |
|---|---|
| Find X10（Mali）上兼容性差 | 闸门 G1 尽早暴露问题；必要时借一台 Adreno 机器，或优先选 droidplay-core 已在 Mali 上验证过的游戏 |
| MVP 阶段首次下载工具链体积较大（含 JDK / Android SDK / .NET 10） | 支持检测并复用本机已有的 `.NET` / `ANDROID_HOME` / `JAVA_HOME`；P2.1 落地 `mkapk.py` 后彻底砍掉 JDK 与 `build-tools` 依赖 |
| droidplay-core 停更或方向变化 | 引擎是锁定版本 + 补丁队列，必要时可以分叉自行维护（MIT） |
| NX2Apple 的 Apple 补丁 rebase 冲突多 | MVP 只带必要补丁（品牌、`build-seeds`、存档路径），增强补丁逐个按需迁移 |
| 只有一台 Android 测试机 | 在 README 中如实标注「已验证设备」；兼容数据接入 droidplay-core 的 Game Status |
| Google 开发者验证收紧侧载 | 以 adb 安装为主路径（永久豁免） |
| 许可证污染 | AGENTS.md 写明禁止拷贝 GPL / AGPL / 无许可证代码；自研源码统一纯 MIT，CI 拦截 S2Arm / Apache-2.0 文件头（D-012） |
