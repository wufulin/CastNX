# 工程协作指南（AGENTS.md）

这个项目叫 **CastNX**（曾用名 OmniNX），要把用户自己的 Switch 1 / Switch 2 游戏原生移植到 **macOS、iOS、Android 和 Windows 11 x64**，当前处于**设计阶段**。注意：它和 NiklasCFW 的 Switch 整合包 OmniNX 是两回事，新增的文档和代码一律使用 **CastNX**。

## 1. 动手前必读

1. 决策记录：[docs/05-decision-log.md](docs/05-decision-log.md)。和已有决策冲突的改动，先追加一条新决策
2. 架构与许可证边界：[docs/00-master-architecture.md](docs/00-master-architecture.md)
3. Android：[docs/01-android-spec.md](docs/01-android-spec.md)；Windows：[docs/04-windows-spec.md](docs/04-windows-spec.md)
4. 界面：[docs/02-ui-ux-design-spec.md](docs/02-ui-ux-design-spec.md)
5. 当前阶段与任务：[docs/03-implementation-plan.md](docs/03-implementation-plan.md)、[feature_list.json](feature_list.json)、[progress.md](progress.md)

## 2. 红线

### 引擎与依赖

- ARM64 三端的引擎是**锁定版本的 droidplay-core + 补丁队列**。不要在本仓库里重写引擎已有的能力；能回馈上游的修复，优先提交给上游。
- Windows x64 端只能重编译（x86 无法执行 ARM64）。引擎候选和边界见 04 文档。

### 许可证（硬性要求）

- **禁止拷贝 GPL、AGPL，以及没有许可证的仓库代码**进本仓库。包括：nx2androidX（nx2arm）、Hokkaido、dkb-pc-recomp、ssbu-recomp、smo-recomp、switch2-recomp、Switch2RECOMP、LASRecomp，以及 nx2android 中 `nxnative/` 子目录以外的部分。
- 从 S2Arm 移植的文件是 Apache-2.0：**保留原文件头，并在文件头标注修改**，同时更新 NOTICE。
- 新引入任何第三方代码，都要同步更新 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

### 品牌与数据隔离

- 包名、Bundle ID、数据目录统一从 `BrandConfig.swift` 和 `tools/brand_config.py` 读取，反向域名用 `io.github.wufulin.castnx`。
- 禁止读写 NX2Apple、S2Arm、DroidPlay、nxnative 的数据目录和包名空间（具体路径见 00 文档第 4 节）。
- 引擎的存档路径（`DM_SAVE`）必须改到本项目的数据根目录下。

### 前端

- SwiftPM 四层结构：Core（只依赖 Foundation）→ Model（`@MainActor`，不 import SwiftUI 或 AppKit）→ Launcher（通用组件）→ App。上层可以依赖下面任意一层，反向依赖禁止。
- `frontend/Sources` 下单个 `.swift` 文件不得超过 800 行（CI 会拦截）。

### 交互

- 只在物理上做不下去时才停下，停下时说人话，并给出修复按钮。
- 唯一的强制拦截：首次出 Android 包时必须备份签名密钥（后果不可逆）。
- 不编造数字：耗时、体积、帧率只显示实测值或实时计算值。

### 合规

- 禁止提交游戏文件、派生二进制、`prod.keys`、存档和签名私钥。
- 不提供分享 APK / EXE 的入口；产物页面要写明「仅限自用」。

## 3. 验证门禁（声称完成之前必须全部通过）

- `python3 tools/ci_check.py`：检查必需文件、JSON、禁止提交的资产、品牌隔离、Swift 行数、文档断链和 Python 语法
- P0 之后：`python3 tools/engine.py check`
- P0 之后：`swift test --package-path frontend`
- Android 打包落地之后：16 KB 对齐和包名派生字段的金样测试
