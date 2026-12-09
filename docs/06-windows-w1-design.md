# 06 · Windows 11 x64 启动器（W1）架构设计与 RTX 4060 实测手册

> 对应决策：[05-decision-log.md](05-decision-log.md) D-002、D-003、D-004、D-008、D-009、D-010、D-011；总体路线见 [04-windows-spec.md](04-windows-spec.md)。
>
> **状态**：**W0 / W1 / W2 / W3 已在 RTX 4060 Windows 11 x64 真机全部完成验收**（报告见 [phase-w0-benchmark-report.md](reviews/phase-w0-benchmark-report.md)、[phase-w1-acceptance-report.md](reviews/phase-w1-acceptance-report.md)、[phase-w2-droidplay-x64-report.md](reviews/phase-w2-droidplay-x64-report.md) 与 [phase-w3-save-migration-report.md](reviews/phase-w3-save-migration-report.md)）；并已按 **D-011** 彻底移除早期候选 `kirikae`，收敛为四端同源 `droidplay-x64` + 单作特调。

---

## 1. 技术选型结论（D-009）

依据 [04-windows-spec.md](04-windows-spec.md) 第 4 节的三项候选，实查上游源码、许可证与双端研发闭环后的对比如下：

| 评估维度 | **Tauri 2（Rust 核心 + 系统 WebView2 + 零打包前端）✅** | Qt / PySide6（参考 NX2Apple `frontend-qt`） | WinUI 3 / Windows App SDK |
|---|---|---|---|
| **许可证边界** | **MIT OR Apache-2.0**，与 CastNX（MIT）完全同向，无 LGPL 动态链接义务 | 经源码核实 `NX2Apple/frontend-qt` 为 Python + PySide6 `QWidgets`（非 QML）；Qt6/PySide6 为 **LGPL-3.0** | MIT（Windows App SDK），但强绑定 WindowsAppRuntime / MSIX |
| **与 `design/tokens.json` 的视觉一致性** | **原生一致**：`tools/gen_tokens.py` 同步产出 `DesignTokens.swift`、`windows/ui/tokens.css` 与 `design_tokens.rs`（CI 零漂移）；无缝复现暗色主机风、内嵌 `Manrope-Variable.ttf` 与 1.12× 封面聚焦 | QSS 难以高保真还原暗角渐变、背景虚化与弹性缩放；复用 `frontend-qt` 仍需重写全部卡片与抽屉 | 需在 XAML 中从零重写全部主机风组件 |
| **工具链与安装包体积** | 零打包前端**无需在目标机安装 Node.js/npm**；Windows 11 自带 WebView2，应用本体约 10–15 MB（开发者编译启动器用 Rust + MSVC，最终用户运行出包无需安装 Rust/MSVC） | PyInstaller 冻结含 Python + Qt DLL 约 150–200 MB | 新增 C#/.NET UI 栈，自包含包 80–150 MB |
| **Mac 端先行开发与 CI 覆盖** | **100% 可在 Mac 编译、跑满 `cargo test` 并拉起原生 Tauri 窗口走查 UI**；同一 `windows/ui/` 支持浏览器离线预览 | Mac 无法验证 Windows 冻结包 | **Mac 完全无法编译或运行 UI** |
| **手柄 / 拖放 / 本地文件能力** | HTML5 Gamepad API（支持 XInput 手柄）+ Tauri 2 原生拖放返回绝对路径 + Rust 强类型进程/文件系统控制 | 需额外引入 pygame/SDL2 | WinRT 仅限 Windows |

---

## 2. 分层架构与目录布局

参照 macOS SwiftPM 四层边界（`CastNXCore → CastNXModel → CastNXLauncher → CastNXApp`），Windows 端采用三层边界，保证核心逻辑 100% 脱离 GUI、可在 macOS / Linux / Windows x64 上无差别运行单元测试：

```mermaid
flowchart TB
    subgraph Shared["仓库单一真源 (CI 零漂移门禁)"]
        Tokens["design/tokens.json"]
        Brand["tools/brand_config.py & BrandConfig.swift"]
        Pin[".upstream-ref + patches/series"]
        Dex["tools/dex_template/classes.dex"]
    end

    subgraph Core["Layer 1: windows/crates/castnx-core (纯 Rust · 零 GUI 依赖)"]
        CoreBrand["brand.rs / paths.rs / design_tokens.rs"]
        CoreEngine["engine_layout.rs / windows_engines.rs / toolchain.rs"]
        CoreInput["classifier.rs / prod_keys.rs / catalog.rs"]
        CoreOps["adb.rs / keystore.rs / build_log.rs / storage.rs / save_vault.rs"]
    end

    subgraph Shell["Layer 2: windows/src-tauri (Tauri 2 桌面宿主 · IPC 与进程编排)"]
        IPC["commands.rs: 强类型 Tauri IPC 命令"]
        Runner["runner.rs: 流式子进程 + 进程树取消 + 实时事件推送"]
    end

    subgraph UI["Layer 3: windows/ui (零打包标准 ES Module · 离线零网络)"]
        Style["tokens.css (自动生成) + styles.css + Manrope-Variable.ttf"]
        Bridge["bridge.js: 自动识别 Tauri IPC / 离线交互预览双模式"]
        Views["app.js: Home · 出包页 · 引擎抽屉 · 预检 · D-004 密钥门禁 · 进度页 · 存档中心 · 释放空间"]
    end

    Tokens -->|"gen_tokens.py"| CoreBrand
    Tokens -->|"gen_tokens.py"| Style
    Brand -.->|"规则对齐"| CoreBrand
    Pin --> CoreEngine
    Dex --> CoreEngine
    Core --> Shell
    Shell <-->|"Tauri invoke / event"| Bridge
    Bridge --> Views
```

### Windows 数据目录布局（`%LOCALAPPDATA%\CastNX\`）

与 [00-master-architecture.md](00-master-architecture.md) 第 4～5 节严格隔离，绝不读写 `%LOCALAPPDATA%\nxnative\`、`%LOCALAPPDATA%\TotK Recomp\` 或 `~/.android/nxnative-debug.jks`：

```text
%LOCALAPPDATA%\CastNX\
├── config\
│   ├── preferences.json                  # 与 macOS 兼容的 ISO-8601 JSON（含 D-004 密钥备份确认）
│   └── keystore\castnx-user.p12          # Android 专属签名密钥（与 Mac 端可导入互通）
├── keys\prod.keys                        # Switch 1 解密密钥（Switch 2 免密钥）
├── library\
│   ├── catalog.json                      # 兼容 macOS GameCatalogEntry，扩展 windowsExePath / windowsEngine
│   └── covers\
├── engines\
│   ├── arm64\                            # droidplay-core（Windows 上出 Android 独立 APK 与 droidplay-x64）
│   └── x64\
│       ├── totk-pc-recomp\               # valentderah/totk-pc-recomp（MIT）
│       └── mkw-recomp\                   # adriadam10/mkw-recomp（MIT）
├── toolchains\                           # CastNX 私有工具目录（llvm-mingw / dynarmic / venv / dotnet / android-sdk）
├── build-seeds\<TitleID16>\              # droidplay-core 共享构建种子（Android APK 与 droidplay-x64 复用）
├── build-work\<TitleID16>\               # 构建临时目录
├── exports\
│   ├── windows\<Game>\                   # dmhost_x64_<TID>.exe + Launch.bat / totk.exe / mkw-recomp.exe
│   └── android\<TitleID16>\              # <Game>.apk +（超 2 GiB 时）<Game>.romfs
└── saves\<TitleID16>\
    ├── save\                             # droidplay-x64 账户存档（与 Mac / iOS / Android 四端同源 DM_SAVE）
    ├── save_device\                      # 可选设备存档（<DM_SAVE>_device）
    ├── win-snapshots\                    # 本地快照与自动 pre-restore-*.zip 回滚备份
    └── phone-backups\                    # 从 Android 手机拉回或待推送的存档快照
```

---

## 3. Windows x64 引擎适配与许可证边界

所有内置到 `windows_engines.rs` 的引擎均严格限定为宽松开源协议（MIT / Apache-2.0 / 0BSD）；GPL-3.0 / AGPL-3.0 / 无许可证项目在代码与目录中一律**禁止集成**（早期评估过的 `Cor3Duo/kirikae` 已按 [D-011](05-decision-log.md) 彻底退役移除）：

| 引擎 ID | 上游仓库与许可 | 适用范围 | 接受输入 | 构建与运行隔离关键点 | 存档互通标注 |
|---|---|---|---|---|---|
| `droidplay-x64`（**默认通用**） | `enjoyerofslop/droidplay-core` + `dynarmic`（MIT + 0BSD） | Switch 1 / Switch 2 通用四端同源宿主（W2 已落地） | NSP/XCI/NSZ/XCZ/`.nup` 或共享 `build-seeds`（支持本体 + 更新 + DLC） | 复用 `dm/host` HLE、167+ Profile、`gfx_vk.c` Vulkan 回放、WASAPI 与 XInput；`DM_SAVE` 指向 `saves/<TID>/save/` | `四端同源 · 与 Mac/Android/iOS 互通` |
| `totk-pc-recomp` | `valentderah/totk-pc-recomp`（MIT） | 单作特调：`0100F2C0115B6000`（王国之泪 1.1.0 / 1.2.1 / 1.4.3） | 原始 NSP/XCI/NSZ/XCZ + 更新 + `prod.keys`（可选系统固件字体） | NSP 峰值约 36 GiB、NSZ 实测峰值约 49.5 GiB（完成后约 19–20 GiB）；DLSS/FSR 4 由引擎安装器按 NVIDIA/AMD 许可在用户机按需下载 | `独立存档 · 存档中心支持通用 .zip 迁移` |
| `mkw-recomp` | `adriadam10/mkw-recomp`（MIT） | 单作特调：`0400C3F00006E000`（马力欧卡丁车：世界 Switch 2 1.0.0 / 1.8.0 / 1.9.0） | 已解密目录 / `.nup` / `.nx`（**免 `prod.keys`**） | 需约 30 GiB 空间；首次构建由引擎自行下载 NVIDIA `nvdisasm`/`ptxas`（约 126 MB，遵循 NVIDIA 许可） | `独立存档 · 存档中心支持通用 .zip 迁移` |
| `droidplay-android` | 锁定版本 `droidplay-core` + CastNX 补丁队列（MIT） | Windows 上直接出 Android 独立 APK（无需 Mac） | NSP/XCI/NSZ/XCZ + 更新 + DLC 或 `.nup` / `build-seeds` | 复用 P2.1 免 JDK `mkapk`/`apksign` 与 `tools/dex_template/classes.dex`；Windows 上自动探测 Git for Windows `openssl.exe` 以免装 JDK | `与 Mac/iOS/Win 同源（dm/host）` |

### 关键安全不变量（与 macOS 版保持逐项一致）

1. **拒绝 Windows on Arm（D-008）**：`toolchain.rs` 探测宿主架构，若为 ARM64 Windows 直接在预检阻断并给出清晰说明，绝不静默走错误后端。
2. **D-004 首次出 Android 包强制备份签名密钥**：`KeystoreBackupStatus::can_proceed_with_android_export()` 要求本地存在 `castnx-user.p12` 且 `preferences.json` 记录了已校验 SHA-256 的备份时间（或导入密钥时用户勾选确认）。
3. **FreeSpaceView 编译期 + 运行期双锁存档**：`StorageDeletablePartId` 枚举仅包含 5 类可重建项（`BuildWork` / `BuildSeed` / `WindowsExport` / `AndroidExport` / `CoverCache`）；`saves/`、`keys/`、`config/keystore/` 以及用户外部源文件在枚举与路径防护中均被硬拒绝，界面存档行加锁且**无勾选框**。
4. **绝不编造数字**：所有帧率、构建耗时、空间余量、传输速率只来自实测或实时系统探测；未测数据一律显示「未实测」或隐藏。

---

## 4. 前后端 IPC 契约（`windows/src-tauri` ↔ `windows/ui`）

| Tauri 命令名 | 输入 | 返回 / 行为 |
|---|---|---|
| `get_app_snapshot` | 无 | 返回 `brand`、`paths`、`preferences`、`keystore_status`、`prod_keys`、`engine_sync`、`catalog`、`host_info` |
| `probe_host_and_toolchains` | `for_windows`, `for_android`, `windows_engine` | 实测宿主架构（D-008）、Vulkan 1.3、`llvm-mingw`/`dynarmic`/`glslc`、Python 3.12+/.NET 10/NDK/adb/OpenSSL 与引擎就绪状态 |
| `probe_adb_devices` | 无 | 实测 `adb devices -l`、设备型号/芯片/Android 版本/GPU 厂商（自动识别 Mali 置灰 Turnip）与 `/data` 剩余空间 |
| `import_dropped_paths` | `paths: Vec<String>` | 递归识别 `prod.keys` 与 Switch 1/2 游戏包，按 TitleID 归组并写入 `catalog.json` |
| `import_prod_keys` | `path: String` | 校验核心密钥项后写入 `%LOCALAPPDATA%\CastNX\keys\prod.keys`（不泄露密钥内容） |
| `plan_export` | `WindowsExportRequest` | 返回推荐引擎、存档互通告警、所需空间估算及可执行命令预览 |
| `generate_and_backup_keystore` / `import_keystore` | 备份目录或源密钥路径 + 确认标志 | 生成/导入 `castnx-user.p12`、SHA-256 核验备份副本并写入 `preferences.json` |
| `start_export_session` / `cancel_export_session` / `record_export_completion` | `WindowsExportRequest` / 产物路径 | 启动真实子进程（`build_windows_x64_from_nsp.py` / 单作安装器 / `build_android_from_nsp.py`），通过 Tauri `castnx://build-event` 流式推送进度与脱敏日志，支持进程树取消并记录产物 |
| `survey_game_storage` / `free_storage_parts` | `title_id` / 可删类别集合 | 精确统计空间占比；执行安全清理并双锁保护存档/密钥/原件 |
| `inspect_game_saves` / `list_save_snapshots` / `create_save_snapshot` / `export_save_archive` / `preview_save_archive` / `restore_save_archive` / `pull_phone_saves` / `push_save_to_phone` / `launch_game_on_phone` | `title_id` / 槽位 / ZIP / ADB 序列号 | 跨端存档中心全套能力：便携 `saves/<TID>/` ZIP 导入导出、内容预览、覆盖前自动写入 `pre-restore-*.zip`、ADB 拉取与 `sha256sum` 校验推送 |
| `launch_windows_game` / `reveal_in_explorer` | 产物路径 / `title_id` | 以隔离 `DM_SAVE` / `DM_PIPELINE_CACHE` / `DM_LANG` 环境变量启动 `droidplay-x64` 游戏（或直接启动单作 `.exe`），或在资源管理器定位文件 |

---

## 5. RTX 4060 Windows 11 x64 真机验证手册（W0 + W1）

切到 RTX 4060 游戏本后，按以下四步即可完成 **W1 Windows 原生编译验证**与 **W0 候选引擎实测**：

### 第一步：一键环境检查与 W1 编译验证

在 PowerShell（管理员或普通终端，确保已安装 Rust + MSVC Build Tools + Python 3.12+ + Git）执行：

```powershell
# 1. 拉取分支并一键跑完仓检、补丁队列检查、Rust 核心测试、Tauri 2 Windows 构建与 4060 宿主画像
powershell -ExecutionPolicy Bypass -File tools\windows_verify.ps1
```

该脚本会自动完成：
1. `python tools/ci_check.py` 与 `python tools/engine.py check`；
2. `python tools/w0_benchmark.py profile --out w0-results/host-profile.json`（确认 x86_64、RTX 4060、Vulkan 1.3、扩展支持与工具链）；
3. `cargo test --manifest-path windows/Cargo.toml --workspace`（全量 Rust 单元测试）；
4. `cargo build --manifest-path windows/Cargo.toml -p castnx-win`（产出 Windows 11 x64 原生 `castnx-win.exe`，调用系统 WebView2）。

### 第二步：启动 CastNX Windows 启动器实测界面

```powershell
.\windows\target\debug\castnx-win.exe
```

现场核对：
- 顶栏与 Home 视觉与 Mac 版一致（暗色画布、Manrope 字体、无白块/截断）；
- 拖入 `prod.keys` 与自有游戏包，确认按 TitleID 归组；
- 出包页核对「Windows 11 x64」与「Android 独立 APK」双卡、引擎抽屉（默认 `droidplay-x64` 四端同源 + 单作特调按 TitleID 显隐）与 D-004 密钥备份拦截；
- 插上 OPPO Find X10 核对 Windows 上 ADB 识别与免 JDK Android APK 出包。

### 第三步：引擎真机基准记录（[tools/w0_benchmark.py](../tools/w0_benchmark.py)）

所有命令均通过 [tools/w0_benchmark.py](../tools/w0_benchmark.py) 记录实测数据（绝不手填估测值）：

1. **`droidplay-x64` 四端同源宿主**：
   - 运行 `build_windows_x64_from_nsp.py` 打包并实机运行，用 `python tools\w0_benchmark.py record --engine droidplay-x64 ...` 写入实测 JSON。
2. **TotK Recomp 单作特调**（自有《王国之泪》1.1.0 / 1.2.1 / 1.4.3，支持 `.nsp`/`.xci`/`.nsz`/`.xcz`）：
   - 运行官方 `TotK-Setup.exe`（或无头 CLI `python -m installer ... --dlss`），记录安装构建耗时、磁盘峰值、RTX 4060 实测帧率及 `profile/` 存档结构；
   - 用 `python tools\w0_benchmark.py record --engine totk-pc-recomp ...` 写入实测 JSON。
3. **MKW Recomp 单作特调**（自有 Switch 2《马力欧卡丁车：世界》1.0.0 / 1.8.0 / 1.9.0）：
   - 运行官方 `mkw-recomp` Windows x64 启动器，记录 `nvdisasm`/`ptxas` 下载与全量构建耗时、RTX 4060 赛道帧率及 `recompdata/` 存档结构；
   - 用 `python tools\w0_benchmark.py record --engine mkw-recomp ...` 写入实测 JSON。

### 第四步：生成 W0 实测报告

```powershell
python tools\w0_benchmark.py render-report `
  --in w0-results `
  --out docs\reviews\phase-w0-benchmark-report.md
```

生成报告后，根据实测帧率与兼容性确定 W1 默认引擎优先级并更新 `feature_list.json`（标记 `W0` / `W1` 完成）。
