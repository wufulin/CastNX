<div align="center">

# Karto

**纯开源、非商业的四端原生打包与存档工作台**

把你从自有主机合法提取的 Switch 1 / Switch 2 程序，在本地构建为 **macOS、iOS、Android 与 Windows 11 x64** 原生可运行包。

<p>
  <strong>简体中文</strong> · <a href="README.en.md">English</a> · <a href="#二下载与开始使用">下载使用</a> · <a href="CONTRIBUTING.md">开发与贡献</a> · <a href="CHANGELOG.md">变更记录</a> · <a href="SECURITY.md">安全与版权</a>
</p>

<p>
  <a href="https://github.com/wufulin/Karto/actions/workflows/ci.yml"><img src="https://github.com/wufulin/Karto/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/wufulin/Karto/releases"><img src="https://img.shields.io/github/v/release/wufulin/Karto?style=flat-square&color=3ddc84&label=Release" alt="Latest Release" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-f3efe6?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Targets-macOS_·_iOS_·_Android_·_Windows_11_x64-60a5fa?style=flat-square" alt="Targets" />
</p>

</div>

> [!IMPORTANT]
> **自备资产（BYOG）与非商业声明**
> - **纯开源非商业**：Karto 为个人开源技术作品，采用纯 MIT 许可，无付费版、无功能付费墙、无付费抢先体验（见 [决策 D-014](docs/05-decision-log.md)）。
> - **不提供任何游戏或密钥**：本仓库与发布包不包含、不托管、不链接、也不协助获取任何商业游戏文件、主机固件、密钥（`prod.keys`）或导出工具。请仅使用从你自己的合法硬件上提取的文件。
> - **产物仅限自用**：本地生成的 `.app` / `.apk` / `.exe` 包含你的原始程序数据，**只能个人自用，严禁分享或二次分发**。
> - **商标独立**：本项目与 **Nintendo** 及任何主机厂商无任何关联；亦与 NiklasCFW 的 Switch 自制系统整合包 **OmniNX** 无任何关系（曾用名 CastNX / OmniNX，见 [D-007 / D-013](docs/05-decision-log.md)）。所有商标均归各自权利人所有。

---

## 一、这是什么 & 适合谁

Karto 面向**希望在多台自有设备上本地构建并管理自有软件与存档**的开发者和玩家，提供统一、零遥测、完全离线运行的桌面启动器：

- **四端目标，一套资产库**：在一个本地库里按需构建 **macOS `.app`**、**免 JDK Android 独立 APK**（16 KB 对齐、APK v2 签名、支持 `adb` 安装）、**iOS 26+ 共享壳** 与 **Windows 11 x64 `.exe`**。
- **双原生桌面启动器，一套设计规范**：macOS（SwiftPM 原生应用）与 Windows 11 x64（Tauri 2 + Rust 核心层，免 Mac/JDK 亦可出 Android 包）共享 [design/tokens.json](design/tokens.json)，支持键盘与手柄导航。
- **独立数据与密钥隔离**：使用独立的 `io.github.wufulin.karto.*` 命名空间与本地数据目录，首次出 Android 包强制引导备份私有签名密钥（[D-004](docs/05-decision-log.md)），提供存档锁保护的清理面板（`FreeSpaceView`）。
- **跨端存档互通**：支持 macOS ↔ Android ↔ Windows 11（四端同源 `DM_SAVE`）便携 ZIP 双向迁移、覆盖前预览与 `pre-restore` 自动回滚快照。

### 平台与引擎概览

Karto 不重写底层引擎，而是通过锁版本补丁队列整合上游开源项目（详见 [D-001](docs/05-decision-log.md) 与 [D-011](docs/05-decision-log.md)）：

| 目标平台 | 构建宿主机 | 通用引擎底座 | 关键能力 |
|---|---|---|---|
| **macOS `.app`** | Apple Silicon Mac | `droidplay-core`（ARM64 原生执行 + Karto 补丁队列） | 独立 `.app` 导出、跨端存档互通 |
| **Android 独立 APK** | Apple Silicon Mac / Windows 11 x64 | `droidplay-core`（ARM64 原生执行 + Karto 补丁队列） | 免 JDK `mkapk`/`apksign`、16 KB 对齐、独立包名共存、`adb` 安装 |
| **iOS 共享壳**（iOS 26+） | Apple Silicon Mac | `droidplay-core`（ARM64 原生执行 + Apple 补丁） | 共享壳工程打包、USB-C 部署、实时 GPU `BC → ASTC` 转码 |
| **Windows 11 x64 `.exe`** | Windows 11 x64（不支持 WoA） | `droidplay-x64` 宿主（`dynarmic` JIT，四端同源 `DM_SAVE`） | Vulkan 渲染、WASAPI / XInput、与 Mac/Android 存档互通 |

> 说明：Windows 端另支持按需调用外部开源重编译引擎，相关技术细节与边界请查阅 [docs/04-windows-spec.md](docs/04-windows-spec.md) 与 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。历史硬件阶段验收记录归档于 [docs/reviews/](docs/reviews/phase-w3-save-migration-report.md)。

---

## 二、下载与开始使用

### 1. 下载预构建启动器（推荐）

前往 **[GitHub Releases](https://github.com/wufulin/Karto/releases)** 下载对应平台的启动器压缩包：

- **macOS（Apple Silicon，macOS 14+）**：`Karto-<version>-macos-arm64*.zip`
- **Windows 11 x64**：`Karto-<version>-windows-x64*.zip`（需系统自带 WebView2 运行时，不支持 Windows on Arm）

每个正式发布包均只包含**启动器本体**、开源许可证声明（`LICENSE`、`NOTICE`、`THIRD_PARTY_LICENSES.md`），并附带 `SHA256SUMS.txt` 校验文件与 SPDX 2.3 JSON SBOM。下载后可校验完整性：

```bash
shasum -a 256 -c SHA256SUMS.txt
```

> 提示：若当次发布未配置代码签名证书，产物文件名将明确带有 `-unsigned` 后缀，首次启动时可能需要按系统安全提示手动放行。

### 2. 从源码构建与参与开发

需要自行同步锁版本引擎、从源码编译启动器、运行单元测试或提交 PR，请阅读 **[CONTRIBUTING.md](CONTRIBUTING.md)**。

---

## 三、架构概览

<p align="center">
  <img src="docs/images/architecture-zh.jpg" alt="Karto 四端总体架构" width="100%" />
</p>

完整架构、数据隔离与许可证边界详见 [docs/00-master-architecture.md](docs/00-master-architecture.md)。

---

## 四、技术文档与治理文件

| 文件 | 说明 |
|---|---|
| [CONTRIBUTING.md](CONTRIBUTING.md) | 开发环境、引擎同步、源码构建、五项验证门禁与发布流程 |
| [CHANGELOG.md](CHANGELOG.md) | 版本演进记录 |
| [SECURITY.md](SECURITY.md) | 安全漏洞私密披露与知识产权 / DMCA 联系渠道 |
| [docs/00-master-architecture.md](docs/00-master-architecture.md) | 四端架构、两大引擎家族、数据隔离与许可证边界 |
| [docs/01-android-spec.md](docs/01-android-spec.md) | Android 独立 APK 方案与技术规范 |
| [docs/02-ui-ux-design-spec.md](docs/02-ui-ux-design-spec.md) | 暗色主机风界面与设计 Token 规范 |
| [docs/03-implementation-plan.md](docs/03-implementation-plan.md) | 分阶段实施计划与验收闸门 |
| [docs/04-windows-spec.md](docs/04-windows-spec.md) · [06](docs/06-windows-w1-design.md) · [07](docs/07-windows-w2-x64-host-design.md) | Windows 11 x64 启动器（Tauri 2）与 `droidplay-x64` 宿主设计 |
| [docs/05-decision-log.md](docs/05-decision-log.md) | 架构与治理决策记录（D-001 ～ D-014） |
| [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) · [NOTICE](NOTICE) | 上游依赖、许可证边界与版权归属清单 |

---

## 五、致谢

Karto 站在以下优秀开源项目的基础上构建：

- [seedds/nxnative](https://github.com/seedds/nxnative)（MIT）：ARM64 静态改写与 Horizon HLE 开创者
- [enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core)（MIT）：本项目 ARM64 引擎与 x64 四端同源宿主的底座
- [LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple)（MIT）：补丁队列机制、共享壳与构建种子思路
- [lioncash/dynarmic](https://github.com/lioncash/dynarmic)（0BSD）：Windows x64 `droidplay-x64` 宿主的 AArch64 → x86-64 JIT 引擎
- [Tauri](https://github.com/tauri-apps/tauri)（MIT / Apache-2.0）：Windows 11 x64 轻量级原生桌面壳
- [bylaws/libadrenotools](https://github.com/bylaws/libadrenotools)（BSD-2-Clause）与 Mesa Turnip 社区

完整清单见 [NOTICE](NOTICE) 和 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

## 六、许可证

[MIT License](LICENSE)（仓库全部自研源码均为纯 MIT，见 [决策 D-012](docs/05-decision-log.md) 与 [D-014](docs/05-decision-log.md)）。
