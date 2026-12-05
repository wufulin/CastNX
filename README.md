<div align="center">

# CastNX

**把你自己的 Switch 1 / Switch 2 游戏，变成 Mac、iPhone/iPad、Android 与 Windows 11 上的原生程序**

<p>
  <strong>简体中文</strong> · <a href="README.en.md">English</a> · <a href="docs/00-master-architecture.md">架构</a> · <a href="docs/01-android-spec.md">Android</a> · <a href="docs/04-windows-spec.md">Windows</a> · <a href="docs/02-ui-ux-design-spec.md">UI 规范</a> · <a href="docs/03-implementation-plan.md">计划</a>
</p>

<p>
  <a href="https://github.com/wufulin/CastNX/actions/workflows/ci.yml"><img src="https://github.com/wufulin/CastNX/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-f3efe6?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Status-设计阶段-fbbf24?style=flat-square" alt="Status" />
  <img src="https://img.shields.io/badge/Targets-macOS_·_Android_(MVP)_·_iOS_·_Windows_11-3ddc84?style=flat-square" alt="Targets" />
</p>

</div>

> [!WARNING]
> **项目处于设计阶段，仓库里还没有可运行的代码。** 下文描述的是规划和设计，不是现有功能。本项目和 NiklasCFW 的 Switch 自制系统整合包 **OmniNX** 没有任何关系（见 [决策记录 D-007](docs/05-decision-log.md)）。

> [!IMPORTANT]
> **自备游戏（BYOG）**：本项目不包含、不提供、也不帮助获取任何游戏文件、固件或密钥。请使用从你自己的主机上提取的游戏和 `prod.keys`。**生成的 APK / EXE / App 里包含游戏内容，只能自用，请勿分享。** 本项目与 Nintendo 没有任何关系。

---

## 一、这是什么

一个**四端**原生移植工作台：一个游戏库，可以出 **macOS `.app`、Android 独立 APK、iPhone/iPad（共享壳）和 Windows 11 `.exe`**，并提供 S2Arm 风格的零配置界面。

它不重写引擎，而是把社区现有的优秀开源成果整合成一个体验一致的产品：

| 引擎家族 | 平台 | 底座 |
|---|---|---|
| **ARM64 家族**：游戏代码原生执行，构建期只改写少量指令 | macOS · iOS · Android | [droidplay-core](https://github.com/enjoyerofslop/droidplay-core)（MIT，nxnative + Android 移植） |
| **x86-64 家族**：x86 处理器不能执行 ARM64 代码，只能重编译 | Windows 11 x64 | [kirikae](https://github.com/Cor3Duo/kirikae)（AOT，MIT 或 Apache-2.0）；droidplay-core x64 宿主（规划中）；单作特调 totk-pc-recomp、mkw-recomp（MIT） |

**和同类项目的差异**：droidplay 和 S2Arm 覆盖 Mac / iOS / Android，kirikae 覆盖 Windows / Linux；本项目是**唯一覆盖四端**的，并且两个启动器（Mac 和后续的 Windows）共用同一套交互和设计。

## 二、架构

<p align="center">
  <img src="docs/images/architecture-zh.jpg" alt="总体架构" width="100%" />
</p>

详见 [docs/00-master-architecture.md](docs/00-master-architecture.md)。

## 三、MVP 范围（v0.1.0 目标）

- macOS 启动器：Home、出包页（**Mac + Android**）、出包进度页、adb 安装
- Android：每款游戏一个 APK，通过 adb 安装；签名密钥首次生成时强制备份；存档放在内部存储
- 已验证设备（规划）：Apple Silicon Mac、OPPO Find X10（天玑 9600，Mali GPU）

iOS 和 Windows 不在 MVP 内：Windows 由**单独的 Windows 版启动器**提供（不需要 Mac），见 [docs/04-windows-spec.md](docs/04-windows-spec.md)。

## 四、UI 原型

```bash
open docs/ui-preview/index.html
```

原型可以交互体验 Home、出包页（含「引擎与高级调优」抽屉和 adb 设备状态）、签名密钥弹窗、进度页（含失败状态）和完成卡片。原型里的数字都是示例。

## 五、文档

| 文档 | 内容 |
|---|---|
| [00-master-architecture.md](docs/00-master-architecture.md) | 四端架构、两大引擎家族、数据隔离、许可证边界 |
| [01-android-spec.md](docs/01-android-spec.md) | 基于 droidplay-core 的 Android 方案（每款游戏一个 APK）与 Spike 清单 |
| [02-ui-ux-design-spec.md](docs/02-ui-ux-design-spec.md) | MVP 界面与交互规范 |
| [03-implementation-plan.md](docs/03-implementation-plan.md) | 分阶段计划与决策闸门 |
| [04-windows-spec.md](docs/04-windows-spec.md) | Windows 11 方案：kirikae、droidplay x64、单作特调 |
| [05-decision-log.md](docs/05-decision-log.md) | 决策记录 |
| [reviews/2026-12-05-plan-review.md](docs/reviews/2026-12-05-plan-review.md) | 首版方案的审核报告 |

## 六、路线图

- [x] 设计与审核
- [x] **决策收尾**：品牌定为 CastNX，仓库改名
- [ ] **Spike**：在 Find X10 和 Mac 上原样跑通 droidplay-core（闸门 G1）
- [ ] **P0 引擎与前端基线**：引擎锁版本 + 品牌/包名隔离、`--game-apk` 自动装机与存档导出补丁、前端四层底座
- [ ] **P1 MVP 启动器**：Home、出包页、签名密钥备份、空间预检、进度页与 adb 安装（闸门 G2，发布 v0.1.0）
- [ ] **P2 打包精简与扩展**：免 JDK `mkapk` 打包、跨端存档中心、空间清理与上游 PR
- [ ] **W Windows 11 x64**：实测 → Windows 启动器
- [ ] **I iOS**：共享壳出包

## 七、致谢

- [seedds/nxnative](https://github.com/seedds/nxnative)（MIT）：ARM64 静态改写与 Horizon HLE 的开创者
- [enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core)（MIT）：nxnative 的 Android 移植，本项目 ARM64 引擎的底座
- [LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple)（MIT）：启动器工程、补丁队列、共享壳与构建种子
- [jhaizhou-ops/S2Arm](https://github.com/jhaizhou-ops/S2Arm)（Apache-2.0）：主机风交互范式与移动端工程经验
- [Cor3Duo/kirikae](https://github.com/Cor3Duo/kirikae)（MIT 或 Apache-2.0）：Switch → Windows 静态重编译
- [valentderah/totk-pc-recomp](https://github.com/valentderah/totk-pc-recomp)、[adriadam10/mkw-recomp](https://github.com/adriadam10/mkw-recomp)（MIT）：单作 PC 重编译
- [bylaws/libadrenotools](https://github.com/bylaws/libadrenotools)（BSD-2-Clause）与 Mesa Turnip 社区

完整清单见 [NOTICE](NOTICE) 和 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

## 八、许可证

[MIT](LICENSE)。从 S2Arm 移植的文件保留 Apache-2.0 许可及其文件头。
