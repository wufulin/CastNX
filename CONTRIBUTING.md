# Contributing to Karto / 开发与贡献指南

感谢你关注 **Karto**！本文档说明如何搭建本地开发环境、同步引擎补丁队列、运行全部五项验证门禁，以及项目必须遵守的架构、许可证与合规红线。

> 动手修改前，请先阅读 [docs/05-decision-log.md](docs/05-decision-log.md) 与 [docs/00-master-architecture.md](docs/00-master-architecture.md)。若改动与既有决策冲突，必须先追加新决策条目。

---

## 一、环境要求

- **通用工具**：Git、Python `3.12+`（全仓工具链零第三方 Python 依赖）
- **macOS 启动器（macOS / Android / iOS）**：Apple Silicon Mac、macOS 14+、Xcode / Swift `6.0+`
- **Windows 11 x64 启动器（Windows `.exe` / 免 JDK Android APK）**：Windows 11 x64（按 [D-008](docs/05-decision-log.md) 不支持 Windows on Arm）、Rust (`cargo`) + MSVC Build Tools、Git for Windows（提供 `openssl.exe`）、WebView2 运行时

---

## 二、快速本地构建与运行

### 1. 同步锁版本自研引擎（`wufulin/karto-engine`）

```bash
python3 -B tools/engine.py sync
python3 -B tools/engine.py check
```

### 2. macOS 启动器（SwiftPM 四层结构）

```bash
swift test --package-path frontend
swift run --package-path frontend KartoApp
```

### 3. Windows 11 x64 启动器（Tauri 2 + Rust）

```powershell
# 一键运行仓库门禁、宿主探针、Rust 核心测试并构建 karto-win.exe
powershell -ExecutionPolicy Bypass -File tools\windows_verify.ps1

# 或单独运行跨平台 Rust 核心层单元测试（Linux / macOS / Windows 均可运行）
cargo test --manifest-path windows/Cargo.toml -p karto-core -p karto-core-cli
```

### 4. 设计 Token 同步与离线 UI 原型

macOS（Swift）与 Windows（Rust / CSS）共用 [design/tokens.json](design/tokens.json)。修改 Token 后必须重新生成并校验零漂移：

```bash
python3 -B tools/gen_tokens.py
python3 -B tools/gen_tokens.py --check
open docs/ui-preview/index.html
```

---

## 三、提交前必过：五项验证门禁

任何 PR 或发布前，以下命令必须**全部通过**（与 [.github/workflows/ci.yml](.github/workflows/ci.yml) 和 [.github/workflows/release.yml](.github/workflows/release.yml) 保持一致）：

```bash
# 1. 仓库卫生、品牌/数据隔离、Swift/Rust 行数、Token 零漂移、文档断链与 Python 语法
python3 -B tools/ci_check.py

# 2. 锁定 karto-engine 提交与可选热修队列干净应用校验
python3 -B tools/engine.py check

# 3. 工具链与打包单元测试（16 KB 对齐、包名派生、免 JDK APK、iOS 共享壳、跨端存档金样）
python3 -B -m unittest discover -s tools/tests -v

# 4. macOS SwiftPM 四层单元测试（在 macOS 上运行）
swift test --package-path frontend

# 5. Windows 跨平台 Rust 核心层与 CLI 单元测试
cargo test --manifest-path windows/Cargo.toml -p karto-core -p karto-core-cli
```

---

## 四、工程红线与合规边界

### 1. 纯开源非商业与合规底线（D-014）

- **严禁提交**游戏文件（`.nsp` / `.nsz` / `.xci` / `.romfs` 等）、派生二进制（`.apk` / `.ipa` / `.exe`）、密钥（`prod.keys` / `title.keys`）、存档或签名私钥（`.p12` / `.keystore` / `.jks`）。
- **严禁在文档、代码、Issue 或 PR 中**提供、链接或指导如何获取游戏文件、主机固件、密钥或密钥提取工具。
- **对外口径**：不在 `README.md`、`README.en.md` 或对外展示中使用第一方商业游戏名、截图或帧率作为卖点；单作特调仅保留在技术文档中如实记录，不对外宣传。

### 2. 许可证边界（D-012）

- 本仓库全部自研源码统一使用 **MIT** 许可；**禁止引入 GPL、AGPL、无许可证仓库代码，以及 S2Arm 衍生代码或 Apache-2.0 源码文件**（`tools/ci_check.py` 与测试会自动拦截）。
- 新引入任何兼容的第三方开源组件，必须同步更新 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) 与 [NOTICE](NOTICE)。

### 3. 引擎与上游协作（D-016）

- 四端通用引擎维护在独立 MIT 仓库 [`wufulin/karto-engine`](https://github.com/wufulin/karto-engine)，本仓通过 `.upstream-ref` 锁定提交（`patches/` 仅作临时热修槽）。通用修复仍优先回馈上游 `droidplay-core` / `nxnative`，不在本仓库重复造轮子。

### 4. 代码架构与数据隔离

- **品牌与路径真源**：所有包名、Bundle ID、数据根目录统一从 `frontend/Sources/KartoCore/BrandConfig.swift`、`windows/crates/karto-core/src/brand.rs` 和 `tools/brand_config.py` 读取（反向域名 `app.karto`），严禁触碰其他项目的数据目录或旧品牌标识。
- **SwiftPM 四层单向依赖**：`KartoCore`（仅 Foundation）→ `KartoModel`（`@MainActor`，不 import SwiftUI/AppKit）→ `KartoLauncher` → `KartoApp`，禁止反向依赖。
- **单文件行数上限**：`frontend/Sources` 下单个 `.swift` 文件与 `windows/` 下单个 `.rs` 文件均不得超过 **800 行**。

---

## 五、自动化发布流水线（`.github/workflows/release.yml`）

推送 `v*` 标签（例如 `git tag v0.6.0 && git push origin v0.6.0`）或在 GitHub Actions 手动触发 `Release` 工作流即可生成 **GitHub Draft Release**：

1. **强制先跑完全部五项门禁**，任一失败立即中止构建。
2. **构建桌面端安装包**（仅启动器本体，不含引擎或游戏派生内容）：
   - macOS (`macos-15`)：构建 `Karto.app` 并封装为 `Karto-<version>-macos-arm64*.dmg`（含 `Applications` 快捷方式与 `LICENSE`、`NOTICE`、`THIRD_PARTY_LICENSES.md`）。
   - Windows (`windows-latest`)：使用 Tauri 2 构建 NSIS 安装包（`*-setup*.exe`）与 WiX 安装包（`*.msi`），随包内置许可证声明。
3. **可选代码签名（无证书自动降级为未签名草稿）**：
   - **macOS 签名与公证**（需配置仓库 Secrets）：
     - `MACOS_CERT_P12_BASE64`：Developer ID Application `.p12` 证书的 Base64 编码
     - `MACOS_CERT_PASSWORD`：`.p12` 导入密码
     - `MACOS_SIGN_IDENTITY`：签名身份（如 `Developer ID Application: Name (TEAMID)`）
     - 可选公证：`APPLE_ID`、`APPLE_TEAM_ID`、`APPLE_APP_PASSWORD`
   - **Windows Authenticode 签名**（需配置仓库 Secrets）：
     - `WINDOWS_CERT_PFX_BASE64`：代码签名 `.pfx` 证书的 Base64 编码
     - `WINDOWS_CERT_PASSWORD`：`.pfx` 密码
   - 未配置上述 Secrets 时，流水线自动输出明确标注 `-unsigned` 的压缩包并在草稿说明中注明未签名状态。
4. **产物卫生扫描、SHA256 与 SBOM**：
   - 自动扫描构建产物，拦截任何违禁资产并确认许可证文件随包附带；
   - 运行 `tools/generate_release_sbom.py` 生成 SPDX 2.3 JSON SBOM 与 `SHA256SUMS.txt`；
   - 创建/更新 **Draft Release**，由维护者人工核对 `CHANGELOG.md`、校验和与签名状态后再点击发布。
