# OmniNX 工程协作指南（AGENTS.md）

你在开发 **OmniNX**——把 Switch 1 / Switch 2 游戏通过静态指令改写与图形直连，原生编译到 **macOS、iPhone/iPad 与 Android（独立 `.apk`）** 的全平台工作台。

## 1. 动手前必读顺序

1. 架构全局与品牌隔离边界：[docs/00-master-architecture.md](docs/00-master-architecture.md)
2. 改 Android 引擎 / NDK / Vulkan / `mkapk.py` 之前必读：[docs/01-android-route-b-spec.md](docs/01-android-route-b-spec.md)
3. 改 macOS 启动器界面 / 交互之前必读：[docs/02-ui-ux-design-spec.md](docs/02-ui-ux-design-spec.md)
4. 查当前开发阶段与下一步任务：[docs/03-implementation-plan.md](docs/03-implementation-plan.md)、[feature_list.json](feature_list.json)、[progress.md](progress.md)

## 2. 架构与代码红线（Invariants）

- **完全独立的品牌与路径隔离**：
  - 严禁读写 `~/Library/Application Support/NS Port Builder`、`~/Library/Application Support/S2Arm` 或 `org.nxnative.NSPortBuilder` / `org.s2arm.*` 的配置域。
  - 所有宿主路径、Bundle ID、APK 包名前缀统一从 `OmniCore/BrandConfig.swift` 与 `tools/brand_config.py` 单点读取。
- **macOS 前端四层单向依赖（SwiftPM）**：
  - `OmniCore`（仅依赖 `Foundation`）→ `OmniModel`（`@MainActor ObservableObject`，严禁 `import SwiftUI` / `AppKit`）→ `OmniUI`（通用组件、卡片与 `LauncherTheme`）→ `OmniNX`（应用入口与页面装配）。
  - `frontend/Sources/` 下**任何单个 `.swift` 文件严禁超过 800 行**（由 `SourceSizeTests` 门禁强制拦截）。
- **玩家交互铁律（不做防御性拦截）**：
  - 玩家主动发起的操作，只有**物理上做不下去**才停；停下时说人话，并直接给出下一步修复按钮。
  - 主界面与出包页保持零配置极简；高级引擎切换与兼容参数一律收进默认折叠的「引擎与高级调优」抽屉，不平铺恐吓新手。
- **引擎与着色器链铁律**：
  - 严禁修改 `dm/gfx/nvn/dmsh_chain.h` 的离线着色器翻译输入/输出二进制格式，确保 `build-seeds` 在 Mac / iOS / Android 三端 100% 共享复用。
  - Android 侧坚持纯 C/C++ 原生宿主 + Vulkan 直连 + 纯 Python `mkapk.py` 打包，不要求玩家电脑安装 Android Studio、Gradle 或重型 JDK。
  - 严禁向仓库提交任何游戏本体、派生二进制、`prod.keys`、存档或签名私钥。

## 3. 验证门禁命令（声称完成前必须跑绿）

- 统一仓内与 CI 门禁（合规文件、JSON、防泄露、品牌隔离、Swift 800行红线、文档断链、Python 语法）：`python3 tools/ci_check.py`
- （Phase 0+ 接入源码后）引擎补丁与生成文件门禁：`python3 tools/engine.py check`
- （Phase 1+ 接入前端后）Swift 单元与行数门禁：`swift test --package-path frontend`
- （Phase 2+ 接入安卓宿主后）Android NDK 链接与符号门禁：`python3 tools/android_gate.py --verify-symbols --verify-16k-align`
