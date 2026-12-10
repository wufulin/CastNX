# 05 · 决策记录（Decision Log）

> 每条决策写明：背景、选项、结论、依据和日期。后续推翻某条决策时**追加新条目**，不改旧条目。

---

## D-001 · 引擎路线：以 droidplay-core 为 ARM64 引擎家族的底座（2026-12-05）

- **背景**：原方案打算「路线 B 从零移植 nxnative 到 Android」。审核时发现 [`enjoyerofslop/droidplay-core`](https://github.com/enjoyerofslop/droidplay-core)（MIT）已经是「nxnative + Android 移植」，并保留了 Apple 后端，还会定期合并 seedds/nxnative 上游（详见 [reviews/2026-12-05-plan-review.md](reviews/2026-12-05-plan-review.md)）。
- **选项**：A. 锁定 droidplay-core 作为引擎；B. 把 UI 贡献给 droidplay；C. 从零重写。
- **结论**：选 **A**。Mac / iOS / Android 共用 droidplay-core 这一棵引擎树，CastNX 专注启动器体验、三端编排和打包体验。底层修复优先回馈上游。
- **依据**：最快在真机上闭环；三端真正同源（同一套 HLE、Profile 和存档格式）；避免人年级的重复投入。

## D-002 · 四端定位：加入 Windows 11 作为差异化（2026-12-05）

- **结论**：产品目标是 **macOS + iOS + Android + Windows 11** 四端。
- **关键技术事实**：x86-64 处理器**无法直接执行** Switch 的 ARM64 代码，所以 Windows x64 端只能走「重编译」：要么运行时 JIT，要么构建期 AOT 静态重编译。这和 ARM64 三端的「原地改写、原生执行」是**两个不同的 CPU 引擎家族**。因此「四端」指的是**一个产品、一套资产管线和存档互通、两大引擎家族**，不是一个二进制引擎跑四端。
- **Windows 端引擎候选**见 [04-windows-spec.md](04-windows-spec.md)：kirikae（AOT，MIT 或 Apache-2.0）、droidplay-core 规划中的 x64 宿主（dynarmic JIT，0BSD），以及若干单作特调（MIT）。

## D-003 · Windows 产物在 Windows 上构建，并单独做 Windows 版启动器（2026-12-05）

- **结论**：以后单独做 Windows 版启动器，Windows 用户不需要 Mac。Windows 启动器负责出 **Windows `.exe`**，也能出 **Android APK**（droidplay-core 的打包脚本本来就能在 Windows 上运行）。
- **影响**：Mac 启动器的 MVP 不包含 Windows 目标。出包页上 Windows 卡片显示为「Windows 版启动器提供」。

## D-004 · Android 产物：每款游戏一个独立 APK（2026-12-05）

- **结论**：采用每款游戏一个 APK（对应 droidplay-core 的 Game apps 模式，包名格式 `io.github.wufulin.castnx.game.t<titleid>`）。
- **配套约束**（必须做到）：
  1. 主安装路径用 **adb**（USB 或无线调试）。Google 开发者验证 2027 年全球推开后，adb 安装永久豁免，手动侧载会受限。
  2. **存档放在 App 内部存储**，同时提供 App 内的导出/导入功能和桌面端的备份入口。卸载 App 会删掉存档，必须在 UI 里提前提醒。
  3. 首次出 Android 包时，必须引导用户**生成并备份签名密钥**。
  4. `mkapk` 改包名时，要同步改写 permission、authority 等所有和包名派生的字段，避免两款游戏装在同一台手机上时互相冲突。

## D-005 · MVP 范围（2026-12-05）

- **只做**：Home、出包页（Mac + Android）、出包进度页、adb 安装（含设备连接状态）。
- **不做**（推迟到后续版本）：iOS 出包、Windows、三端存档互推、金手指、全局设置面板、空间清理、手机端浮层菜单的定制，以及拼音首字母搜索。
- **MVP 内必须保留的最小能力**：首次导入 `prod.keys`（放在 Home 的空状态卡片里，不单独做向导），出包前的环境自检（放在出包页的预检里）。

## D-006 · 测试设备（2026-12-05）

| 设备 | 关键参数 | 影响 |
|---|---|---|
| **OPPO Find X10**（2026-09 发布） | 联发科**天玑 9600** 系列，**Arm Mali / Immortalis 系 GPU**，ColorOS | **不能用 Turnip**（Turnip 只支持 Adreno）。Android 首发验证走 **Mali + 系统驱动**这条路径，也就是 droidplay-core 里「较新、测得较少」的那条，风险较高。具体 GPU 型号、页大小和 Vulkan 版本以 `adb shell getprop`、`getconf PAGE_SIZE` 和 `vulkaninfo` 实测为准 |
| **NVIDIA RTX 4060 游戏本** | x86-64，Windows 11，Vulkan 1.3 | Windows x64 引擎的唯一验证机；BC 纹理原生支持 |
| 开发 Mac | Apple Silicon | 构建主机，同时是 Mac 端验证机 |

> 缺口：目前没有 Adreno（骁龙）测试机，Turnip 相关功能无法自测，只能依赖 droidplay-core 社区的反馈。

## D-007 · 品牌改名为 CastNX（2026-12-05）

- **背景**：`OmniNX` 和 NiklasCFW 的 Switch 自制系统整合包重名，而且那个整合包有 Light / Standard / OC 变体。
- **评估过的候选**：
  - OmniNXS、OmniNSX：字形和 OmniNX 很接近，可能被当作它的变体（用户曾一度选定 OmniNSX，随后改选）；
  - OminiNS：硬性查重通过，但有拼写歧义；
  - Omninative、Tetraport、Everport、Panport：GitHub 上都很干净。
- **结论**：用户最终选定 **CastNX**，取意「把游戏投送（cast）到各个平台」。
- **查重结果**：
  - GitHub 上没有完全同名的仓库，只有拼法相近、和游戏无关的人才试镜应用 CastNXT；
  - 网上有一家同名的印度电力电子公司 CastNX Private Limited（castnx.com），行业完全不同，混淆风险低；
  - 和 OmniNX 整合包字形差异明显。
- **注意事项**：
  - `castnx.com` 域名被那家公司占用，项目不使用这个域名；
  - 由于曾用名是 OmniNX，README 顶部仍然写明「和 NiklasCFW 的 OmniNX 整合包无关」。
- **标识**：
  - 反向域名 `io.github.wufulin.castnx`；
  - 数据目录 `~/Library/Application Support/CastNX/`；
  - GitHub 仓库 `wufulin/CastNX`（从 `wufulin/OmniNX` 改名，旧地址自动跳转）。

## D-008 · Windows 只支持 x64，不支持 Windows on Arm（2026-12-05）

- **结论**：Windows 端只做 **Windows 11 x64**。Windows on Arm（Snapdragon X 等设备）不在范围内。
- **影响**：Windows 端只走 x86-64 引擎家族（kirikae、droidplay-core x64 宿主、单作特调），不移植 droidplay-core 的 Windows on Arm 方案。

## D-009 · Windows 启动器技术选型：Tauri 2 + Rust 跨平台核心层 + 零打包前端（2026-12-07）

- **背景**：[04-windows-spec.md](04-windows-spec.md) 第 4 节列出 Windows 启动器的三项待定候选：① Qt/QML（参考 NX2Apple `frontend-qt`）；② WinUI 3；③ Tauri（WebView）。本轮实查三方源码与许可证并结合当前在 macOS 先行设计验证、再赴 RTX 4060 Windows 11 实测与编译验证的研发路径进行正式选型。
- **选项对比**：
  1. **Tauri 2（Rust 跨平台核心层 `castnx-core` + 系统 WebView2 + 零打包标准 ES Module 前端 `windows/ui/`）**：
     - **许可证**：Tauri 2 与所选 Rust/前端组件全为 MIT / Apache-2.0，与 CastNX（MIT）和 `kirikae`（MIT OR Apache-2.0）完全兼容，无 LGPL 动态链接合规负担。
     - **工具链复用**：Windows 11 x64 端跑 `kirikae` 本身就需要 Rust (`cargo`) + MSVC；零打包前端无需在 RTX 4060 目标机额外安装 Node.js / npm / Vite 即可直接 `cargo build`；Windows 11 系统自带 WebView2（无需随包携带 150 MB+ 浏览器或 Qt 运行时）。
     - **跨平台验证与视觉一致**：`design/tokens.json` 通过 `tools/gen_tokens.py` 同步生成 Swift、Rust 与 `windows/ui/tokens.css`（CI 零漂移校验），直接复现 S2Arm/CastNX 暗色主机视觉、内嵌 `Manrope-Variable.ttf` 与手柄/键盘导航；且在当前 macOS 上即可完整运行 `cargo test`、构建并启动 Tauri 桌面窗体实测交互与截图，同一套 `windows/ui/` 也可在浏览器离线预览。
  2. **Qt / QML（复用 NX2Apple `frontend-qt`）**：经实查 `LNPANDY/NX2Apple/frontend-qt`，其实际为 Python + PySide6 `QWidgets`（非 QML）且强绑定 IPA 构建流程；Qt6/PySide6 为 LGPL-3.0，QSS 难以高保真还原半透明卡片/封面渐晕/1.12× 弹簧聚焦，且 PyInstaller 冻结体积达 150–200 MB。
  3. **WinUI 3 / Windows App SDK**：无法在 macOS 上编译、测试或预览 UI，且引入 C#/XAML 作为第三套主力 UI 语言，需要从零重写全部主机风视觉组件。
- **结论**：选 **Tauri 2（Rust `castnx-core` + `windows/src-tauri` + 零打包 `windows/ui/`）**。
- **约束与配套**：
  - `windows/crates/castnx-core` 为纯 Rust 跨平台核心层（零 GUI 依赖），与 macOS `CastNXCore` 保持标识、路径隔离、`EngineLayout` SHA-256 stamp key、输入归组、D-004 密钥门禁、锁存档清理等规则一致；
  - `windows/ui/` 严格保持离线零外部网络依赖，使用本地 `tokens.css` 与 `Manrope-Variable.ttf`；
  - Windows 端 Android 免 JDK 打包需额外识别 Git for Windows 自带的 `openssl.exe`（`C:\Program Files\Git\usr\bin\openssl.exe` 等）或回退 `keytool`，由 `castnx-core` 探针与自检显式覆盖。

## D-010 · Phase W2 Windows 11 x64 四端同源宿主路线：`droidplay-core` + `dynarmic`（2026-12-08）

- **背景**：W0 实测表明 `Cor3Duo/kirikae v0.1.2` 在《宝可梦 剑》上虽可通过 MIT `friend:*` 插件 + 合并 PGO 达成 `1920×1080` 首帧呈出与 `100.0%` Native 命中，但受上游事件句柄生命周期缺陷阻塞，尚未达到稳定进局；同时 `kirikae` 拥有独立的 Rust HLE 与存档目录，与 ARM64 三端不共享 Profile 或存档。上游 `enjoyerofslop/droidplay-core` 已发布 [plan_windows_x64.md](https://github.com/enjoyerofslop/droidplay-core/blob/main/docs/plan_windows_x64.md) 蓝图但尚未落地代码。
- **选项**：
  1. **沿上游 `dm/windows_x64/` 蓝图共建 `droidplay-core` Windows x64 宿主（`llvm-mingw` + `lioncash/dynarmic` + 1:1 `fastmem_pointer=0` + `svc #(0x4000+id); ret` AAPCS64↔Win64 桥 + 复用 `dm/host` 与 `gfx_vk.c`）**，改动固化为本仓 `patches/windows_x64/` 补丁队列并优先回馈上游；
  2. 继续在 CastNX 内部修补 `kirikae` 上游运行时分叉；
  3. 从零编写全新的 x64 HLE/图形宿主。
- **结论**：选 **1**（完全遵循 D-001「不重写引擎、优先回馈上游」与 D-008「仅支持 Windows 11 x64」）。
- **核心技术定案**：
  - **工具链与许可证**：使用便携版 `mstorsjo/llvm-mingw`（`x86_64-w64-mingw32` UCRT，ISC / Apache-2.0 with LLVM exception，内置 `clang`/`clang++`/`lld`/`winpthreads`，零 UAC 安装至用户工具目录）编译 `dm/host`（`-std=gnu11`）与 `lioncash/dynarmic`（**0BSD**，仅额外引入 header-only Boost **BSL-1.0**），全链路无 GPL/AGPL。
  - **1:1 内存模型**：配置 `dynarmic::A64::UserConfig::fastmem_pointer = 0`（`r13 = 0`），使 guest 虚拟地址与宿主指针严格 1:1 一致；配合 Windows 向量化异常处理（VEH，`AddVectoredExceptionHandler`）优先于 dynarmic 的 SEH 捕获 `PAGE_READONLY` 写故障，直接支持 `nvn_dirty.c` 脏页写保护追踪。
  - **AAPCS64 ↔ Win64 桥接与 `DM_TARGET=x64`**：`patch_nso.py` 新增 `DM_TARGET=x64`（保留 `CUTS`/`MATCH_CUTS`/`OBS`/`SPIN`/`FRAME_STEP`，跳过由 dynarmic 原生处理的 `x18`/`tpidr`/`svc`/`cntpct` 改写）；所有 1,149 个 HLE/libc 导入与 ~477 个 NVN 入口统一映射到 8 字节 guest 桥接桩 `svc #(0x4000 + id); ret`，经由构建期生成的类型安全适配器转发至宿主 x64 函数；宿主回调 guest（`nnMain`、`DT_INIT`、`CreateSystemEvent`、音频/分配器回调）经哨兵 `LR` 与可重入嵌套 `Jit` 池完成。
  - **严格阶段门禁**：先在 RTX 4060 真机完成 **Phase W2.0（`dynarmic` 最小 Spike）** 验证 5 项底层不变量，通过后再进入 **W2.1（`gfx_null.c` 无头启动至帧循环）**、**W2.2（Win32 窗口 + `gfx_vk.c` Vulkan 渲染 + WASAPI + XInput）**与 **W2.3（打包器 + Windows 启动器 `droidplay-x64` 可选引擎接入）**。

## D-011 · 退役 Windows 通用引擎 Kirikae，收敛为 droidplay-x64 四端同源 + 单作特调（2026-12-09）

- **背景**：Phase W0 / W2 / W3 实机对比结果已充分验证两条 Windows 通用路线的差距：
  1. **`droidplay-x64`（四端同源 JIT）**：支持 Switch 1 + Switch 2、完整更新与 DLC、共享 `build-seeds`、167+ 游戏 Profile、四端原生共用 `DM_SAVE` 存档，产物体积仅 `~14 MiB` EXE，在 RTX 4060 上《宝可梦 剑》v1.3.2 + 2 DLC 实测 1080p 锁稳 `30.0 fps`、`0` WASAPI 欠载，且与 Apple Silicon Mac 完成双向读档闭环；
  2. **`Cor3Duo/kirikae v0.1.2`（通用 AOT）**：仅支持 Switch 1 纯本体（不支持更新/DLC 或 Switch 2），强制依赖 Rust + MSVC Build Tools、需多轮 `.profile` PGO、产物高达 `~419 MiB`、独立 Rust HLE 与独立存档布局，即便配合 MIT `friend:*` 插件达成 `100%` Native 命中仍卡在上游 `WaitSynchronization` 事件句柄，未能稳定进局；同时单作高帧需求已有 `totk-pc-recomp`（1.4.3 双 `.nsz` 实测均帧 `52.1 fps`）与 `mkw-recomp` 承接。
- **结论**：从代码库、工具链探针、Windows 启动器 UI、CLI、存档中心与 README 中**彻底移除 `kirikae` 支持**（含 `tools/kirikae_plugins/` 与 `tools/windows_kirikae_build.py`），Windows 11 x64 引擎收敛为 **`droidplay-x64`（默认四端同源通用）+ `totk-pc-recomp` / `mkw-recomp`（单作特调）**。
- **留档边界**：`docs/reviews/` 下的历史 W0/W1/W3 实测报告与旧决策条目（D-001～D-010）保持原样留档作为演进依据；`tools/ci_check.py` 仍保留 `.dnsp` 禁止提交防护。

## D-012 · 彻底移除 S2Arm 衍生代码并净室重写 macOS 启动器视图，统一仓库源码为纯 MIT 许可（2026-12-09）

- **背景**：早期 Phase P1 / P2 为加速 macOS 启动器落地，在 `frontend/Sources/CastNXLauncher/` 中保留了 10 个改编自 `jhaizhou-ops/S2Arm`（Apache-2.0）的 SwiftUI 视图文件（`CastNXTheme.swift`、`LauncherTypography.swift`、`CastNXBrandAssets.swift`、`UnifiedTitlebarChrome.swift`、`HomeBackdropView.swift`、`HomeView.swift`、`ExportView.swift`、`ExportSessionView.swift`、`SessionPlatformCardView.swift`、`FreeSpaceView.swift`），导致仓库自身源码呈 MIT + Apache-2.0 混合许可。除这 10 个视图文件外，引擎底座（`droidplay-core`）、补丁队列、`CastNXCore`、`CastNXModel`、`ios-shell/` 与 `windows/` 均已不依赖 S2Arm。
- **选项**：
  1. 保留现有 10 个 S2Arm 衍生文件并持续维护 Apache-2.0 头部与 NOTICE 披露；
  2. 基于 [02-ui-ux-design-spec.md](02-ui-ux-design-spec.md)、`design/tokens.json` 与 `CastNXCore`/`CastNXModel` 接口契约，对这 10 个视图文件做彻底净室重写（改用 `OSAllocatedUnfairLock` CoreText URL 字体加载、`CGContext` 原始像素扫描、`NSTitlebarAccessoryViewController` 官方顶栏挂载、全新的进度条/调色盘与视图实现），彻底移除仓库中所有 S2Arm / Apache-2.0 源码。
- **结论**：选 **2**。仓库内全部自研源码（Swift / Rust / Python / JS / Shell / 补丁）统一为纯 **MIT** 许可，不再包含任何 S2Arm 衍生代码或 Apache-2.0 文件头。
- **配套约束**：
  - 保留对本机 `org.s2arm.*`、`~/Library/Application Support/S2Arm/`、`~/.s2arm/` 与 `.s2arm` 资产的**数据隔离防误读写门禁**（[tools/ci_check.py](../tools/ci_check.py)）；
  - 在 `tools/ci_check.py` 与 `CastNXLauncherTests` 中加入自动回归检查，防止 `Apache-2.0` 或 `S2Arm contributors` 声明再次混入 `frontend/Sources/`；
  - 同步更新 `NOTICE`、`THIRD_PARTY_LICENSES.md`、`AGENTS.md`、`README.md`、`README.en.md` 与架构/设计文档。

## D-013 · 品牌升级为 Karto（2026-12-09）

- **背景**：`CastNX` 容易被误解为「投屏/串流」（类似 Chromecast / AirCast），无法准确传达「四端原生移植运行」的定位；同时「英文动词 + NX」结构较长、辨识度一般，且与印度电力电子公司 CastNX / 人才应用 CastNXT 字形相近。用户希望换用一个更简单、易读易记的品牌名。
- **评估过的候选**（均经过 GitHub 及 Switch / `nxnative` / Mac 启动器圈查重，提前排除了已被占用的 `PortNX`、`NXPort`、`NXPlay`、`NXDock`、`RunNX`、`LumaNX`、`Hermit`、`Kanso`、`Sumi`、`Hako`、`Mochi`、`Playport`、`OneDeck`）：
  - 带 `NX` 方向：`AnyNX`、`SnapNX`、`MyNX`、`PureNX`；
  - 独立极简词方向：**`Karto`**、`Fero`、`Mirin`、`Plum`。
- **结论**：用户最终选定 **`Karto`**（`Kar-to`，5 字母、2 音节，源自 **Cartridge 卡带** 的极简变体，脱离主机代号绑定、更具独立消费级产品质感）。
- **查重结果**：
  - 游戏、模拟器、Switch 自制与桌面启动器圈完全干净；
  - 仅存在不相关的 Kubernetes 集群可视化工具 `Zenika/karto` 及机器人 SLAM 算法库 `slam_karto`，无混淆风险。
- **全仓统一标识**：
  - 反向域名：`io.github.wufulin.karto`；
  - Bundle ID / 包名：`io.github.wufulin.karto.{mac,macgame.<tid16>,shell,iosgame.<tid16>,android,game.t<tid16>,win,wingame.<tid16>}`；
  - 数据根目录：`~/Library/Application Support/Karto/`、`%LOCALAPPDATA%\Karto\`；iCloud 存档目录 `Karto Saves`；
  - Android 签名密钥：`karto-user.p12`（alias `karto`，`CN=Karto User`）；
  - 环境变量：`KARTO_DATA_DIR`、`KARTO_KEYSTORE`、`KARTO_BUILD_SEEDS_DIR` 等；
  - 引擎分支与 Stamp：`karto`、`karto-stamp`；
  - 代码模块 / Crate / CSS 前缀：`Karto{Core,Model,Launcher,App}`、`karto-core`、`karto-core-cli`、`karto-win`、`--karto-*`；
  - GitHub 仓库：`wufulin/Karto`（由 `wufulin/CastNX` 改名，旧地址自动跳转）。
- **兼容与留档边界**：
  - 本机既有 `~/Library/Application Support/CastNX/` 及手机已装的 `io.github.wufulin.castnx.game.*` 与 `Karto` 完全隔离并存，用户可通过「导入已有密钥」继续使用原 `castnx-user.p12`；
  - `tools/ci_check.py` 将 `CastNX`、`io.github.wufulin.castnx`、`castnx-user.p12`、`Application Support/CastNX` 加入遗留标识拦截列表防止回流；
  - `docs/reviews/` 历史验收报告与旧决策条目（D-001～D-012）保持原样留档。

## D-014 · 纯开源非商业定位、对外宣传口径与发布规范（2026-12-10）

- **背景**：项目完成四端闭环并发布 `v0.5.0`、统一纯 MIT 许可（D-012）与品牌升级（D-013）后，对商业化与开源合规风险进行了系统评估。由于完整构建链路涉及用户自备的 `prod.keys` 与派生可执行包，任何营利性分发、功能付费墙或付费抢先体验都会显著放大 DMCA §1201 / 各国反技术措施规避法及商标维权风险。同时，仓库此前缺少自动化发布流水线、安全与版权响应渠道以及社区 Issue 规则。
- **选项**：
  1. 推出商业 BYOG 付费版（open-core 或订阅制）；
  2. 坚持**纯开源、非商业化**路线，不设付费墙与抢先体验，同步收紧对外宣传口径并补齐治理与自动化发布基线。
- **结论**：选 **2**。Karto 定位为**纯开源、非商业化**个人技术作品，延续 MIT 许可，不提供付费版、不设功能付费墙、不设付费抢先体验（Early Access）。如未来开通社区赞助，仅作为无条件支持，不附带功能解锁或兼容性优先权。
- **宣传与社区口径约束**：
  - `README.md`、`README.en.md` 及后续对外展示页面不以第一方商业游戏名称、截图或实测帧率作为卖点；首屏明确标示 **BYOG（自备合法提取资产）**、**派生构建产物仅限自用、严禁分享**，以及「**与 Nintendo 及任何主机厂商无任何关联**」的商标独立声明；
  - Windows 端按需调用的外部单作重编译引擎（详见 [04-windows-spec.md](04-windows-spec.md) 与 [THIRD_PARTY_LICENSES.md](../THIRD_PARTY_LICENSES.md)）**保留在技术文档与架构中如实记录，但不作为对外宣传内容**，不在 README 首屏或对外卖点中点名具体商业游戏；
  - `docs/reviews/` 中的既有阶段验收报告保留为工程留档，不用于对外营销；
  - 仓库、文档与社区严禁托管、提供、链接或指导获取任何游戏文件、固件、密钥（`prod.keys` / `title.keys`）或密钥提取工具；通过 `.github/ISSUE_TEMPLATE/` 明示规则，涉及盗版或资产/密钥获取来源的 Issue 直接关闭；
  - 设立 `SECURITY.md`（安全漏洞披露与版权/DMCA 响应渠道）、`CONTRIBUTING.md`（承接 README 迁出的开发构建与门禁文档）与 `CHANGELOG.md`。
- **发布流水线与分发边界**：
  - 新增 `.github/workflows/release.yml`（推送 `v*` tag 或手动触发），强制先通过 `AGENTS.md` 全部五项验证门禁后再构建桌面启动器；
  - 发布产物**仅包含启动器本体**（不预捆绑引擎构建物或任何游戏派生内容），随包附带 `LICENSE`、`NOTICE` 与 `THIRD_PARTY_LICENSES.md`，自动生成 `SHA256SUMS.txt` 与 SPDX 2.3 JSON SBOM，并默认输出为 **GitHub Draft Release** 供维护者复核后发布；
  - 当仓库配置了 Apple Developer ID / 公证或 Windows Authenticode 证书 Secrets 时自动完成签名；未配置证书时明确以 `-unsigned` 未签名草稿包发布，并在 Release Notes 中显式标注状态与「仅限自用」提示。

## D-015 · 反向域名去个人化，统一切换为 `app.karto`（2026-12-10）

- **背景**：D-013 延续了早期基于个人 GitHub 账号命名的反向域名 `io.github.wufulin.karto`。随着项目独立以 **Karto** 品牌对外发布，应用 Bundle ID 与 Android 包名不应包含个人姓名。
- **结论**：全仓反向域名由 `io.github.wufulin.karto` 统一切换为 **`app.karto`**（涵盖 `app.karto.mac`、`app.karto.macgame.<tid16>`、`app.karto.shell`、`app.karto.iosgame.<tid16>`、`app.karto.android`、`app.karto.game.t<tid16>`、`app.karto.win`、`app.karto.wingame.<tid16>`），同步更新 `BrandConfig.swift`、`brand.rs`、`brand_config.py`、`patches/`、`ios-shell/`、`tauri.conf.json`、`.github/workflows/release.yml`、`CONTRIBUTING.md`、重编 `classes.dex` 与双语架构图，并在 `tools/ci_check.py` 中加入 `io.github.wufulin.karto` 防回流拦截。
- **配套文档收敛**：精简 `README.md` / `README.en.md` / `AGENTS.md` / `docs/00-master-architecture.md` 中的历史曾用名声明及冗余底层实现表述，聚焦 Karto 自身产品能力。

## D-016 · 引擎自立路线：建立自有 MIT 引擎仓 karto-engine，分批直连 nxnative（2026-12-10）

> 本条在立项当日经独立审阅修订（尚未提交时原地修改），审阅记录见 [reviews/2026-12-10-d016-engine-spec-review.md](reviews/2026-12-10-d016-engine-spec-review.md)。

- **背景**（2026-12-10 实查）：
  1. **核心代码与 Profile 落后于 nxnative**：`enjoyerofslop/droidplay-core` 的 `main` 停在 `2026-11-24`（`f9c4792d9a86`，16 天没有新提交；但维护者仍在审阅 Karto 提交的 #564 / #565 / #567 / #569 / #570，并非停更），含 **162 款** `game.tsv`（Switch 2 `0400...` **11 款**）。MIT 上游 [`seedds/nxnative`](https://github.com/seedds/nxnative)（`159830b0f1b0`）含 **541 款** `game.tsv`（**1,179 个** `dm/games/<TID>` 目录，Switch 2 **39 款**），自 droidplay-core 上一次合并（约 `2026-11-09`；两仓不是 GitHub fork 关系，合并基点为推断）以来领先约 **2,379 个提交**。**注意**：nxnative 的 Profile 是按 Apple Metal 路径调校的，**收录 Profile 不等于在 Android / Windows 上可玩**。
  2. **补丁队列承载不了深度改造**：本仓已有 18 项跨 Android / Apple / Windows x64 的补丁。Android Vulkan 回放层（`gfx_vk.c` + `gfx_vk_draw.inc` 合计约 800 KB）的结构性优化和大跨度上游同步，用文本补丁队列维护的冲突成本过高；Karto 的 Android 性能路线也不应受限于单一维护者的合并节奏。
  3. **Android 帧率与发烫有优化空间，但根因还没有剖析**：
     - 源码核实：回放层没有使用 `VK_KHR_push_descriptor`、`VK_KHR_dynamic_rendering`、`VK_EXT_extended_dynamic_state{,2,3}`、`VK_EXT_graphics_pipeline_library`（`front_android.c` 只探测它们并打日志）；Mali 等无 BC 硬件的 GPU 上，BC 纹理经 CPU 解码后存为未压缩格式（`bc_target()`：BC1→RGBA8、BC6H→RGBA16F 膨胀 8×，BC2/3/7→RGBA8 膨胀 4×，BC4→R8、BC5→RG8 膨胀 2×）；
     - **已经存在、不需要重写**的能力：ADPF 性能提示会话及温控时关闭会话（`plat_android.c`，`DM_VK_ADPF_*`）、自定义 Vulkan 驱动（Turnip）加载与崩溃回退（`vk_driver.c`，`DM_VK_DRIVER`）、可选的异步录制线程（`DM_VK_RECORDER`，上游默认关闭）、KGSL 频率下限（`DM_VK_GPU_FLOOR`，默认关闭）；
     - Find X10 实测《歧路旅人 2》城镇 `GPU p50 9.84–11.22 ms`、`NVN submit+present p50 24.05–25.28 ms`，但上游注释表明该指标**包含帧节拍休眠**，不能直接当作 CPU 提交开销；《宝可梦 剑》已锁 30 fps 且 `GPU p50 16.36–22.55 ms`，以 GPU 负载为主。
- **选项**：
  1. **自有独立 MIT 引擎仓 `wufulin/karto-engine`**：以现有引擎树为起点原生固化 18 项补丁，之后**分批**合并 `seedds/nxnative`，并继续跟踪 `droidplay-core` 的 Android / Windows 修复；Android 性能改造**先剖析、后优化**。`wufulin/Karto` 主仓只锁定 `karto-engine` 的提交 SHA；
  2. 双层叠加（锁 `nxnative` + 本仓 `engine-ext/`）或把约 6,100 个引擎文件并入主仓（Monorepo）；
  3. 从零重写宿主内核，或 100% 净室全栈重写（参考 `kirikae` 的前车之鉴，周期 2～3+ 人年）。
- **结论**：选 **1**。把 D-001 / D-010 的引擎底座由「锁定 `droidplay-core` + 补丁队列」改为「锁定自有 `karto-engine` 提交」。分阶段计划与闸门见 [08-karto-engine-spec.md](08-karto-engine-spec.md)。
- **约束**：
  - **上游关系不变**：通用修复继续优先提交给 `droidplay-core` 与 `nxnative`。`karto-engine` 同时跟踪两者：`nxnative` 提供 HLE、NVN / NVN2 与 Profile，`droidplay-core` 提供 Android / Windows 移植修复。
  - **先剖析、后优化**：任何 Vulkan 回放改造都以 E1 剖析报告为依据，性能闸门的具体阈值在 E1 报告中锁定。
  - **诚实标注兼容性**：Profile 收录数不作为「可玩」宣传；启动器按平台分层标注（见 08 文档第 5 节）。
  - **许可证**：`karto-engine` 全仓 MIT（保留各上游版权声明）；继续禁止 GPL / AGPL / Apache-2.0 / 无许可证源码（D-012），**明确禁止引入 ARM `astc-encoder`（Apache-2.0）**。
  - **过渡期**：E0a 完成前，AGENTS.md 引擎红线、`.upstream-ref`、`UPSTREAM_REPO_URL` 与 `patches/` 维持 droidplay-core 现状；E0a 验收通过时一并切换，同时更新 README 与 00 / 01 / 04 文档。
  - **硬件边界**：验收矩阵为 D-006 的 OPPO Find X10（Mali）+ RTX 4060（Win11 x64）+ Apple Silicon Mac，以及 Phase I 的 iPhone 15（iOS 共享壳回归）。没有 Adreno 测试机：骁龙相关只交付不依赖真机的部分，并标注「待真机补测」。
