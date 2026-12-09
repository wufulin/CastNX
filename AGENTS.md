# 工程协作指南（AGENTS.md）

这个项目叫 **Karto**（曾用名 CastNX / OmniNX），要把用户自己的 Switch 1 / Switch 2 游戏原生移植到 **macOS、iOS、Android 和 Windows 11 x64**，已完成四端首轮闭环并发布 **`v0.5.0`**（28/28 里程碑达成，按 [D-011](docs/05-decision-log.md) 收敛 Windows 通用引擎为四端同源 `droidplay-x64`）。注意：它和 NiklasCFW 的 Switch 整合包 OmniNX 是两回事，新增的文档和代码一律使用 **Karto**（见 [D-013](docs/05-decision-log.md)）。

## 1. 动手前必读

1. 决策记录：[docs/05-decision-log.md](docs/05-decision-log.md)。和已有决策冲突的改动，先追加一条新决策
2. 架构与许可证边界：[docs/00-master-architecture.md](docs/00-master-architecture.md)
3. Android：[docs/01-android-spec.md](docs/01-android-spec.md)；Windows：[docs/04-windows-spec.md](docs/04-windows-spec.md)
4. 界面：[docs/02-ui-ux-design-spec.md](docs/02-ui-ux-design-spec.md)
5. 当前阶段与任务：[docs/03-implementation-plan.md](docs/03-implementation-plan.md)、[feature_list.json](feature_list.json)、[progress.md](progress.md)

## 2. 红线

### 引擎与依赖

- ARM64 三端与 Windows 四端同源通用引擎底座都是**锁定版本的 droidplay-core + 补丁队列**（`patches/`，含 `patches/windows_x64/`）。不要在本仓库里重写引擎已有的能力；能回馈上游的修复，优先提交给上游。
- Windows x64 端只能重编译（x86 无法执行 ARM64）。按 [D-010 / D-011](docs/05-decision-log.md)，Windows 通用引擎收敛为 `droidplay-x64`（`dynarmic` JIT，0BSD + MIT），单作特调支持 `totk-pc-recomp` / `mkw-recomp`（MIT）；早期候选 `kirikae` 已彻底退役移除。引擎边界见 04 文档。

### 许可证（硬性要求）

- **禁止拷贝 GPL、AGPL，以及没有许可证的仓库代码**进本仓库。包括：nx2androidX（nx2arm）、Hokkaido、dkb-pc-recomp、ssbu-recomp、smo-recomp、switch2-recomp、Switch2RECOMP、LASRecomp，以及 nx2android 中 `nxnative/` 子目录以外的部分。
- 本仓库全部自研源码统一使用 **MIT** 许可，**禁止引入 S2Arm 衍生代码或 Apache-2.0 源码文件**（见决策 D-012，CI 与单测会拦截）。
- 新引入任何第三方代码，都要同步更新 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

### 品牌与数据隔离

- 包名、Bundle ID、数据目录统一从 `BrandConfig.swift`、`windows/crates/karto-core/src/brand.rs` 和 `tools/brand_config.py` 读取，反向域名用 `io.github.wufulin.karto`。
- 禁止读写 NX2Apple、S2Arm、DroidPlay、nxnative 的数据目录和包名空间（具体路径见 00 文档第 4 节）。
- 引擎的存档路径（`DM_SAVE`）必须改到本项目的数据根目录下。

### 前端

- macOS 前端采用 SwiftPM 四层结构：Core（只依赖 Foundation）→ Model（`@MainActor`，不 import SwiftUI 或 AppKit）→ Launcher（通用组件）→ App。上层可以依赖下面任意一层，反向依赖禁止。
- Windows 11 x64 启动器采用 Tauri 2 + 纯 Rust `windows/crates/karto-core` + 零打包离线前端 `windows/ui/`（D-009），与 macOS 共用 [design/tokens.json](design/tokens.json)（由 `tools/gen_tokens.py` 零漂移生成）。
- `frontend/Sources` 下单个 `.swift` 文件与 `windows/` 下单个 `.rs` 文件均不得超过 800 行（CI 会拦截）。

### 交互

- 只在物理上做不下去时才停下，停下时说人话，并给出修复按钮。
- 唯一的强制拦截：首次出 Android 包时必须备份签名密钥（后果不可逆）。
- 不编造数字：耗时、体积、帧率只显示实测值或实时计算值。

### 合规

- 禁止提交游戏文件、派生二进制、`prod.keys`、存档和签名私钥。
- 不提供分享 APK / EXE 的入口；产物页面要写明「仅限自用」。

## 3. 验证门禁（声称完成之前必须全部通过）

- `python3 -B tools/ci_check.py`：检查必需文件、JSON、禁止提交的资产、品牌隔离、Swift/Rust 行数、Token 零漂移、文档断链和 Python 语法
- `python3 -B tools/engine.py check`：检查锁定提交与补丁队列（18 项补丁）干净应用
- `python3 -B -m unittest discover -s tools/tests -v`：含 16 KB 对齐、包名派生字段、免 JDK APK、iOS 共享壳与跨端存档金样测试
- `swift test --package-path frontend`：macOS SwiftPM 四层单元测试
- `cargo test --manifest-path windows/Cargo.toml -p karto-core -p karto-core-cli`：Windows 跨平台 Rust 核心层单元测试
