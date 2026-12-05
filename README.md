# OmniNX

> **One Switch Binary. Native ARM64 Execution Across macOS, iPhone/iPad, and Android.**
>
> **OmniNX** 是基于 `NX2Apple` 与 `nxnative` 深度二开的全平台 Switch 1 / Switch 2 原生移植工作台：
> 融合 `S2Arm` 极简主机级交互体验，保留 `NX2Apple` 多引擎单作特调优势，并**原生打通路线 B（纯 C 宿主 + Vulkan 直连 + Turnip 驱动 + 免 Gradle 纯 Python 直编独立 `.apk`）**。

---

## 核心定位与差异化亮点

1. **全新独立品牌与零污染数据隔离**：
   - 独立包名 `org.omninx.*` 与独立应用数据根 `~/Library/Application Support/OmniNX/`，与本机原有的 `NX2Apple`、`S2Arm` 完全隔离、互不干扰。
2. **S2Arm 级极简主机 UI + NX2Apple 特调引擎抽屉**：
   - **单页主机风 Home**：横向缩放封面架、全窗口动态渐变背景海报、内联伸缩搜索胶囊、全界面手柄导航。
   - **一键多端出包页（`ExportView`）**：一次勾选同时编译导出 **macOS `.app`**、**iPhone/iPad（共享壳或独立 `.ipa`）** 与 **Android 独立 `.apk`**；底部默认收起 **「引擎与高级调优」抽屉**，按需展开切换 `MacNativeGames`、`Kid with Sword`、`No Lag Kart` 等特调引擎。
3. **纯 C 路线 B 安卓独立 `.apk` 直编管线**：
   - 无需用户安装 Android Studio / JDK / Gradle；仅需精简版 Android NDK 工具链与 `adb`，由纯 Python `mkapk.py` 秒级合成 V2/V3 签名的**独立桌面游戏 `.apk`** + 外置 `romfs.img`。
   - 原生集成 `libadrenotools` 支持骁龙 Adreno 免 Root 挂载 **Mesa Turnip** 驱动，内置 BC1–BC7 Compute 解码兜底。
4. **三端缓存与存档 100% 互通**：
   - Mac、iOS、Android 三端共享同一份 `romfs.img`、同一份 `build-seeds` 持久化构建种子与同一套 `dm/host` 原生存档目录结构。

---

## 设计与规划文档导航

所有架构、安卓底层攻坚、UI 交互规范与实施计划均位于 [`docs/`](docs/) 目录：

| 文档 | 说明 |
|---|---|
| **[docs/00-master-architecture.md](docs/00-master-architecture.md)** | **总体架构与品牌隔离方案**：四层前端架构、包名/目录隔离矩阵、统一引擎补丁栈、三端构建种子与存档互通设计 |
| **[docs/01-android-route-b-spec.md](docs/01-android-route-b-spec.md)** | **Android 路线 B 深度攻坚方案**：参考 `droidplay-core` / `nx2android` / `Swap2-Native` / `S2Arm` 的纯 C NDK 宿主、Bionic TLS、4K/16K 页内存、NVN/NVN2→Vulkan、Turnip 驱动、`mkapk.py` 及 12 大避坑指南 |
| **[docs/02-ui-ux-design-spec.md](docs/02-ui-ux-design-spec.md)** | **macOS 主界面与全套子界面设计规范（待审核）**：设计 Token、主机风 Home、一键出包页 + 折叠调优抽屉、实时会话页、单款设置、空间清理、安卓游戏内四指悬浮菜单 |
| **[docs/ui-preview/index.html](docs/ui-preview/index.html)** | **可交互高保真 UI 视觉原型**：直接在浏览器打开即可点击体验主界面、多端出包页、底部折叠引擎抽屉及全部子弹窗 |
| **[docs/03-implementation-plan.md](docs/03-implementation-plan.md)** | **分阶段工程落地计划（Phase 0 – Phase 5）**：基线迁移策略、里程碑拆解、文件级任务清单、验收门禁与风险预案 |
| **[AGENTS.md](AGENTS.md)** | AI / 开发者工程协作铁律、目录职责边界与自动化门禁命令 |
| **[feature_list.json](feature_list.json)** / **[progress.md](progress.md)** | 结构化特性追踪账本与会话交接进度表 |

---

## 合规声明

本项目以 [MIT License](LICENSE) 开源（第三方组件归属见 [NOTICE](NOTICE)）。**OmniNX 不包含、不分发任何受版权保护的游戏 ROM、系统固件或加密密钥（`prod.keys`），所有游戏资产须由用户从合法自有的实体卡带或主机中提取。**
