<div align="center">

# CastNX

**把你自己的 Switch 1 / Switch 2 游戏，变成 Mac、iPhone/iPad、Android 与 Windows 11 上的原生程序**

<p>
  <strong>简体中文</strong> · <a href="README.en.md">English</a> · <a href="docs/00-master-architecture.md">架构</a> · <a href="docs/01-android-spec.md">Android</a> · <a href="docs/04-windows-spec.md">Windows</a> · <a href="docs/02-ui-ux-design-spec.md">UI 规范</a> · <a href="docs/03-implementation-plan.md">计划</a>
</p>

<p>
  <a href="https://github.com/wufulin/CastNX/actions/workflows/ci.yml"><img src="https://github.com/wufulin/CastNX/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/wufulin/CastNX/releases/tag/v0.5.0"><img src="https://img.shields.io/badge/Release-v0.5.0-3ddc84?style=flat-square" alt="Release v0.5.0" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-f3efe6?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Targets-macOS_·_iOS_·_Android_·_Windows_11_x64-60a5fa?style=flat-square" alt="Targets" />
</p>

</div>

> [!IMPORTANT]
> **自备游戏（BYOG）**：本项目不包含、不提供、也不帮助获取任何游戏文件、固件或密钥。请使用从你自己的主机上提取的游戏和 `prod.keys`。**生成的 APK / EXE / App 里包含游戏内容，只能自用，请勿分享。** 本项目与 Nintendo 没有任何关系，也与 NiklasCFW 的 Switch 自制系统整合包 **OmniNX** 没有任何关系（见 [决策记录 D-007](docs/05-decision-log.md)）。

---

## 一、这是什么

一个**四端**原生移植工作台：一个游戏库，可以出 **macOS `.app`、Android 独立 APK（免 JDK）、iPhone/iPad（iOS 26+ 共享壳）和 Windows 11 x64 `.exe`**，并提供 S2Arm 风格的零配置界面与跨端存档双向迁移。

它不重写引擎，而是把社区现有的优秀开源成果通过锁版本补丁队列整合成体验一致的产品：

| 引擎家族 | 平台 | 底座 |
|---|---|---|
| **ARM64 家族**：游戏代码原生执行，构建期只改写少量指令 | macOS · iOS · Android | [droidplay-core](https://github.com/enjoyerofslop/droidplay-core)（MIT，nxnative + Android 移植）+ CastNX 18 项补丁队列 |
| **x86-64 家族**：x86 处理器不能执行 ARM64 代码，只能重编译 | Windows 11 x64（不支持 WoA） | **droidplay-core x64 宿主**（`dynarmic` JIT，0BSD + MIT，**四端同源**）；[kirikae](https://github.com/Cor3Duo/kirikae)（通用 AOT，MIT 或 Apache-2.0）；单作特调 [totk-pc-recomp](https://github.com/valentderah/totk-pc-recomp)、[mkw-recomp](https://github.com/adriadam10/mkw-recomp)（MIT） |

**核心特点**：
- **双原生桌面启动器，一套设计真源**：macOS（SwiftPM 四层架构 `frontend/`）与 Windows 11 x64（Tauri 2 + 纯 Rust `castnx-core` + 零打包前端 `windows/`）共享 [design/tokens.json](design/tokens.json)，自动生成 Swift / Rust / CSS Token，支持键盘与手柄导航。
- **独立品牌与数据隔离**：全链路使用 `io.github.wufulin.castnx.*`、独立数据目录、私有签名密钥（D-004 强制备份门禁）与锁保护的 `FreeSpaceView` 空间清理，不触碰 NX2Apple / S2Arm / DroidPlay 的任何数据。
- **跨端与跨引擎存档互通**：支持 Mac ↔ Android ↔ Windows 11（含 `droidplay-x64` ↔ `Kirikae` 布局转换）的便携 ZIP 双向迁移、覆盖前预览与自动 `pre-restore` 回滚快照。

---

## 二、当前状态与真机实测（v0.5.0）

原定 **28 / 28** 项路线图任务已全部完成并在真实硬件上闭环验收：

| 平台 / 引擎 | 实测设备 | 实测游戏与关键数据 | 报告 |
|---|---|---|---|
| **macOS `.app`**（droidplay-core） | Apple Silicon Mac | 《歧路旅人 2》（58–60 fps）、《宝可梦 剑》（锁稳 30.0 fps）；与 Android / Win11 双向读档通过 | [Gate G2](docs/reviews/gate-g2-acceptance-report.md) · [W3](docs/reviews/phase-w3-save-migration-report.md) |
| **Android 独立 APK**（免 JDK `mkapk`） | OPPO Find X10（天玑 9600 / Mali-G1-Ultra MC12） | 《歧路旅人 2》（26–29 fps，16 KB 对齐、v2 签名）、《宝可梦 剑》（锁稳 30 fps，12.12 GiB `.romfs` 免手选挂载），双包共存 + 暂停菜单存档往返 | [Spike](docs/reviews/phase-s-spike-report.md) · [P2](docs/reviews/phase-p2-verification-report.md) |
| **iOS 共享壳**（iOS 26+） | iPhone 15（Apple A16 GPU） | 《歧路旅人 2》USB-C 推包进局，实时 GPU `BC → ASTC` 转码，稳态 `58.0 fps`、`0` 音频欠载、`0` 报错 | [Phase I](docs/reviews/phase-i-ios-shell-report.md) |
| **Windows 11 x64**（`droidplay-x64` 四端同源） | NVIDIA RTX 4060 Laptop GPU | 《宝可梦 剑》v1.3.2+DLC 1080p 锁稳 `30.0 fps`、`143` 管线 `0` 失败、WASAPI `0` underrun；与 Mac 双向存档迁移读档通过；无需 Mac/JDK 同时出 Android APK | [W1](docs/reviews/phase-w1-acceptance-report.md) · [W2](docs/reviews/phase-w2-droidplay-x64-report.md) · [W3](docs/reviews/phase-w3-save-migration-report.md) |
| **Windows 11 x64**（`totk-pc-recomp v0.5.3-rc1`） | NVIDIA RTX 4060 Laptop GPU | 《塞尔达传说：王国之泪》1.4.3 双 `.nsz` 原生解包构建（`1,841.54 s`，峰值 `49.52 GiB`），`1920×1200` 均帧 `52.1 fps` / `1% low 41.2 fps`、DLSS `310.9.1` 就绪 | [W0](docs/reviews/phase-w0-benchmark-report.md) |
| **Windows 11 x64**（`kirikae v0.1.2` + MIT 插件） | NVIDIA RTX 4060 Laptop GPU | 《宝可梦 剑》1080p 首帧呈出，合并 PGO 热重编 `27.14 s`、`100.0%` Native 命中（稳态待上游事件句柄修复） | [W0](docs/reviews/phase-w0-benchmark-report.md) |

> 注：Adreno（Turnip）与 Switch 2 单作 `mkw-recomp`（RTX 4060 已确认满足 `VK_EXT_mesh_shader=true`）因目前缺少对应测试硬件/自有游戏包，诚实标注为未测，留待后续补测。

---

## 三、架构

<p align="center">
  <img src="docs/images/architecture-zh.jpg" alt="总体架构" width="100%" />
</p>

详见 [docs/00-master-architecture.md](docs/00-master-architecture.md)。

---

## 四、快速开始

### 1. 同步锁版本引擎与补丁队列（18 项补丁）

```bash
python3 tools/engine.py sync
python3 tools/engine.py check
```

### 2. macOS 启动器（macOS / Android / iOS）

```bash
swift test --package-path frontend
swift run --package-path frontend CastNXApp
```

### 3. Windows 11 x64 启动器（Windows `.exe` + 免 JDK Android APK）

```powershell
# 一键运行全部验证门禁并构建 castnx-win.exe
powershell -ExecutionPolicy Bypass -File tools\windows_verify.ps1

# 或单独运行纯 Rust 核心层测试
cargo test --manifest-path windows/Cargo.toml -p castnx-core -p castnx-core-cli
```

### 4. 仓库门禁与离线 UI 原型

```bash
python3 tools/ci_check.py
python3 -m unittest discover -s tools/tests -v
open docs/ui-preview/index.html
```

---

## 五、文档与验收报告

| 文档 | 内容 |
|---|---|
| [00-master-architecture.md](docs/00-master-architecture.md) | 四端架构、两大引擎家族、数据隔离、许可证边界 |
| [01-android-spec.md](docs/01-android-spec.md) | 基于 droidplay-core 的 Android 独立 APK 方案与 Spike 清单 |
| [02-ui-ux-design-spec.md](docs/02-ui-ux-design-spec.md) | 界面与交互规范（S2Arm 风格 + 设计 Token） |
| [03-implementation-plan.md](docs/03-implementation-plan.md) | 分阶段计划与决策闸门 |
| [04-windows-spec.md](docs/04-windows-spec.md) | Windows 11 x64 方案总览：kirikae、droidplay x64、单作特调 |
| [05-decision-log.md](docs/05-decision-log.md) | 决策记录（D-001 ～ D-010） |
| [06-windows-w1-design.md](docs/06-windows-w1-design.md) · [07-windows-w2-x64-host-design.md](docs/07-windows-w2-x64-host-design.md) | Windows 启动器（Tauri 2）与 `droidplay-x64`（dynarmic）详细设计 |
| [reviews/](docs/reviews/phase-w0-benchmark-report.md) | 全阶段实机报告：[Spike](docs/reviews/phase-s-spike-report.md) · [Gate G2](docs/reviews/gate-g2-acceptance-report.md) · [P2](docs/reviews/phase-p2-verification-report.md) · [Phase I](docs/reviews/phase-i-ios-shell-report.md) · [W0](docs/reviews/phase-w0-benchmark-report.md) · [W1](docs/reviews/phase-w1-acceptance-report.md) · [W2](docs/reviews/phase-w2-droidplay-x64-report.md) · [W3](docs/reviews/phase-w3-save-migration-report.md) |

---

## 六、路线图

- [x] **D 决策收尾**：定名 CastNX（D-007），仓库改名与品牌隔离规范
- [x] **S Spike（闸门 G1）**：Find X10 + Mac 8/8 项跑通 `droidplay-core` 并向上游回馈 PR #564 / #565
- [x] **P0 引擎与前端基线**：锁版本补丁队列、`build-seeds`、包名/密钥/`DM_SAVE` 隔离、四层 SwiftPM 底座
- [x] **P1 MVP 启动器（`v0.1.0`）**：Home、出包页、D-004 密钥强制备份、空间预检、进度页与 adb 安装（闸门 G2 通过）
- [x] **P2 精简打包与扩展（`v0.2.0`）**：免 JDK `mkapk`/`apksign`、跨端存档中心、`FreeSpaceView` 与 Mali 上游 PR #567
- [x] **I iOS 共享壳（`v0.3.0`）**：iOS 26+ 共享壳、A16 GPU `BC → ASTC` 实时转码与 iPhone 15 实机 `58 fps` 验证
- [x] **W1 Windows 启动器 MVP（`v0.4.0`）**：Tauri 2 + Rust 核心层，RTX 4060 实机免 Mac/JDK 双端出包
- [x] **W0 + W2 + W3（`v0.5.0`）**：`droidplay-x64` 四端同源宿主、Mac ↔ Win11 跨端/跨引擎存档双向迁移验收、`totk-pc-recomp` 1.4.3 双 `.nsz` 实测收尾
- [ ] **后续持续演进**：向上游 `droidplay-core` 回馈 `patches/windows_x64/` 补丁；获取 Switch 2 MKW 资产与 Adreno 设备后补测 `mkw-recomp` 与 Turnip

---

## 七、致谢

- [seedds/nxnative](https://github.com/seedds/nxnative)（MIT）：ARM64 静态改写与 Horizon HLE 的开创者
- [enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core)（MIT）：nxnative 的 Android 移植，本项目 ARM64 引擎与 x64 四端同源宿主的底座
- [LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple)（MIT）：启动器工程、补丁队列、共享壳与构建种子
- [jhaizhou-ops/S2Arm](https://github.com/jhaizhou-ops/S2Arm)（Apache-2.0）：主机风交互范式与移动端工程经验
- [lioncash/dynarmic](https://github.com/lioncash/dynarmic)（0BSD）：Windows x64 `droidplay-x64` 宿主的 AArch64 → x86-64 JIT 引擎
- [Tauri](https://github.com/tauri-apps/tauri)（MIT / Apache-2.0）：Windows 11 x64 轻量级原生桌面壳
- [Cor3Duo/kirikae](https://github.com/Cor3Duo/kirikae)（MIT 或 Apache-2.0）：Switch → Windows 通用静态重编译
- [valentderah/totk-pc-recomp](https://github.com/valentderah/totk-pc-recomp)、[adriadam10/mkw-recomp](https://github.com/adriadam10/mkw-recomp)（MIT）：单作 PC 重编译
- [bylaws/libadrenotools](https://github.com/bylaws/libadrenotools)（BSD-2-Clause）与 Mesa Turnip 社区

完整清单见 [NOTICE](NOTICE) 和 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

## 八、许可证

[MIT](LICENSE)。从 S2Arm 移植的文件保留 Apache-2.0 许可及其文件头。
