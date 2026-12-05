# 03 · 实施计划（MVP 优先，带决策闸门）

> 原则：**先验证可行性，再投入界面**；每个阶段都有可运行的交付物、验收标准，以及「不达标怎么办」。
> 工期按单人兼职估算，**只是粗估**，Spike 结束后按实测重新排期。

## 1. 路线总览

```mermaid
flowchart LR
    D["D 决策收尾\n品牌改名 · 仓库改名"] --> S["S Spike (1~2 周)\nFind X10 + Mac\ndroidplay-core 原样跑通"]
    S -->|"闸门 G1"| P0["P0 基线 (1~2 周)\n引擎锁版本 + 补丁队列\n品牌隔离"]
    S -->|"不达标"| R["重新评估\n贡献给 droidplay / 换测试机"]
    P0 --> P1["P1 MVP 启动器 (3~4 周)\nHome · 出包页 · 进度页 · adb 安装"]
    P1 -->|"闸门 G2: MVP 发布"| P2["P2 Android 体验补强\n存档导出 · 免 JDK 打包 · 上游 PR"]
    P2 --> W["W Windows (见 04)\nW0 实测 → W1 Windows 启动器"]
    P2 --> I["I iOS 出包 (后续)"]
```

---

## 2. 阶段明细

### D · 决策收尾（本周）

| ID | 任务 | 完成标准 |
|---|---|---|
| D1 | 确定新品牌名（见 [05-decision-log.md](05-decision-log.md) D-007） | ✅ 已定为 CastNX |
| D2 | 全仓替换品牌，把 GitHub 仓库改名为 `wufulin/CastNX` | `python3 tools/ci_check.py` 通过；旧地址自动跳转到新仓库 |

### S · Spike：在真机上验证路线 B′（1～2 周）

完整清单见 [01-android-spec.md](01-android-spec.md) 第 6 节。要点如下：

| ID | 任务 | 完成标准 |
|---|---|---|
| S1 | Find X10 设备画像 | 记录芯片、GPU、页大小、Vulkan 版本和可用内存 |
| S2 | 在 Mac 上原样构建 droidplay-core，用 `--game-apk` 出一款 2D 游戏的 APK | 成功产出 APK |
| S3～S5 | ColorOS 安装；2D 游戏进局；3D 游戏进局 | 能玩；记录帧率和首启着色器编译耗时 |
| S6 | 用同一棵树出 Mac `.app` | 能运行 |
| S7 | Mac ↔ 手机存档往返 | 两边都能读档 |
| S8 | 包名补丁验证 | 两款游戏能同时安装 |

**闸门 G1**：S2～S6 全部通过才进入 P0。任意一项两周内过不了，就回到决策记录重新评估。

### P0 · 工程基线（1～2 周）

| ID | 任务 | 关键落点 | 完成标准 |
|---|---|---|---|
| P0.1 | `tools/engine.py`：基于 NX2Apple 改造，`.upstream-ref` 指向 droidplay-core | `tools/engine.py`、`.upstream-ref`、`patches/series` | `engine.py sync` 和 `engine.py check` 通过 |
| P0.2 | 品牌补丁：包名、数据目录、`DM_SAVE` 存档路径 | `patches/brand/` | 本机 NX2Apple 和 DroidPlay 的数据不受影响 |
| P0.3 | `BrandConfig` 单点配置（Swift 和 Python 各一份） | `frontend/Sources/CastNXCore/BrandConfig.swift`、`tools/brand_config.py` | 代码里不散落品牌字符串 |
| P0.4 | 前端底座：以 NX2Apple 的 `frontend/` 为基础重命名，四层结构为 Core / Model / Launcher / App | `frontend/` | `swift test` 通过；没有超过 800 行的文件 |

### P1 · MVP 启动器（3～4 周）

规范见 [02-ui-ux-design-spec.md](02-ui-ux-design-spec.md)。

| ID | 任务 | 复用来源 | 完成标准 |
|---|---|---|---|
| P1.1 | 设计 Token 与主题 | S2Arm 的 LauncherTheme（Apache-2.0，保留文件头） | `design/tokens.json` 生成 Swift 常量 |
| P1.2 | Home：画廊、海报背景、搜索、拖入归组、空状态导入密钥 | S2Arm 的 Home 系列 + NX2Apple 的 `GameInputs.classify` | 拖入混合目录能正确合并成一张游戏卡 |
| P1.3 | 出包页：四张平台卡、按平台显示引擎的抽屉、预检 | S2Arm 的 ExportView + NX2Apple 的 `EngineUpstream` | 特调引擎只对匹配的游戏显示；多平台时默认用通用引擎 |
| P1.4 | adb 设备层：`AdbClient`、`AndroidDeviceStore`，覆盖全部设备状态 | 新写 | Find X10 上每种状态都能正确识别，包括 ColorOS 的安装确认 |
| P1.5 | 签名密钥弹窗 | 新写 | 没有备份就无法继续 |
| P1.6 | 进度页：里程碑、失败状态、完成卡片 | S2Arm 的 ExportSessionView（拆成多个小于 800 行的文件） | 列出的失败情形都有修复动作 |

**闸门 G2**：在 Find X10 和 Mac 上，各有一款 2D 游戏和一款 3D 游戏能从拖入一路走到进局。达到后发布 MVP（v0.1.0）。

### P2 · Android 体验补强（MVP 之后）

| ID | 任务 |
|---|---|
| P2.1 | 游戏 APK 加存档导出和导入（通过 `Android/media/<pkg>/export` 和 `import`）；桌面端提供「备份手机存档」 |
| P2.2 | 免 JDK 打包：预编译 DEX 模板 + `mkapk.py` / `apksign.py`（取自 nx2android 的 `nxnative/` 子目录，MIT） |
| P2.3 | 安装前检查手机剩余空间；同一数据已在手机上时跳过推送 |
| P2.4 | Mali 路径的问题整理成 PR 提交给 droidplay-core |

### W · Windows（详见 [04-windows-spec.md](04-windows-spec.md)）

W0 在 4060 游戏本上实测 → W1 Windows 启动器 MVP（kirikae + 特调引擎 + 出 Android APK）→ W2 参与 droidplay-core x64 宿主 → W3 存档互通。

### I · iOS（后续）

复用 NX2Apple 的 ShellInstall 和 DeviceControl，以 iOS 26 为下限。

---

## 3. 风险与预案

| 风险 | 预案 |
|---|---|
| Find X10（Mali）上兼容性差 | 闸门 G1 尽早暴露问题；必要时借一台 Adreno 机器，或优先选 droidplay-core 已在 Mali 上验证过的游戏 |
| droidplay-core 停更或方向变化 | 引擎是锁定版本 + 补丁队列，必要时可以分叉自行维护（MIT） |
| NX2Apple 的 Apple 补丁 rebase 冲突多 | MVP 只带必要补丁（品牌、存档路径），增强补丁逐个按需迁移 |
| 只有一台 Android 测试机 | 在 README 中如实标注「已验证设备」；兼容数据接入 droidplay-core 的 Game Status |
| Google 开发者验证收紧侧载 | 以 adb 安装为主路径（永久豁免） |
| 许可证污染 | AGENTS.md 写明禁止拷贝 GPL / AGPL / 无许可证代码；从 S2Arm 移植的文件保留 Apache 文件头 |
