# 04 · Windows 11 端方案（仅 x86-64）

> 范围：**只支持 Windows 11 x64**，不支持 Windows on Arm（[05-decision-log.md](05-decision-log.md) D-008）。

> 状态：**已落地（v0.5.0）**。Windows 通用引擎按 [D-011](05-decision-log.md) 收敛为四端同源 **`droidplay-x64`** + 单作特调 `totk-pc-recomp` / `mkw-recomp`（`kirikae` 已退役移除）。验证机：NVIDIA RTX 4060 游戏本（x86-64）。
> 前置决策：Windows 产物在 Windows 上构建，并单独做 Windows 版启动器（[05-decision-log.md](05-decision-log.md) D-003）。
> 引擎演进：按 [D-016](05-decision-log.md)（Phase E0a），四端同源通用宿主已并入自有 MIT 仓库 `wufulin/karto-engine`（原 `patches/windows_x64/` 补丁原生固化，内部引擎 ID `droidplay-x64` 保持向后兼容），详案见 [08-karto-engine-spec.md](08-karto-engine-spec.md)。

## 1. 为什么 Windows x64 是一种不同的移植

ARM64 三端执行的是游戏**自己的指令**：构建期只改写操作系统不允许的少数指令。x86-64 处理器无法执行 ARM64 指令，Windows x64 也不提供 ARM64 模拟（只有反方向的模拟），所以游戏代码必须被**重编译**成 x86-64：

| 方式 | 说明 | 代价 |
|---|---|---|
| **AOT 静态重编译** | 构建期把 ARM64 函数翻译成 x86-64 机器码或 C 代码，再编译链接成 `.exe`。静态分析找不到的代码（跳转表、虚函数表、运行时加载的 NRO）回退到解释器或 JIT | 构建期要在用户机器上做大规模编译；间接跳转要经过调度器 |
| **运行时 JIT** | 运行时按基本块翻译并缓存 | 首次运行到的代码有翻译开销；技术上已被 Switch 模拟器验证过 |

另外有几个跨架构的正确性难点：

- 独占访存：`ldxr` / `stxr` 要映射成 x86 的 `cmpxchg`，并实现独占监视器；
- 浮点：FPCR 的舍入模式、flush-to-zero，以及 NaN 的传播语义和 x86 SSE 不同；
- NEON 要映射到 SSE / AVX；
- 内存序：x86 的 TSO 比 ARM 更强，这一点反而是好事。

---

## 2. 候选引擎（2026-12-05 经 GitHub API 核实）

| 引擎 | 类型 | 许可证 | 现状 | 和 ARM64 三端的关系 |
|---|---|---|---|---|
| **[Cor3Duo/kirikae](https://github.com/Cor3Duo/kirikae)**（**已按 D-011 退役移除**） | 通用 AOT（历史评估候选） | MIT 或 Apache-2.0 | W0 实测仅支持 Switch 1 纯本体、依赖 Rust + MSVC 与多轮 PGO，且卡在上游事件句柄未进局；已在代码层面彻底移除（历史记录留存于 `docs/reviews/phase-w0-benchmark-report.md`） | 独立 Rust HLE 与存档布局，已被 `droidplay-x64` 四端同源取代 |
| **droidplay-core x64 宿主**（[plan_windows_x64.md](https://github.com/enjoyerofslop/droidplay-core/blob/main/docs/plan_windows_x64.md) · Karto [07-windows-w2-x64-host-design.md](07-windows-w2-x64-host-design.md)） | 运行时 JIT：dynarmic（A64 前端 + x64 后端），通过生成的 AAPCS64 适配器桥接到宿主函数 | dynarmic 为 0BSD，主仓库 MIT | **Phase W2 已落地实机验证**（RTX 4060《宝可梦 剑》v1.3.2+DLC 1080p 锁定 30 fps、WASAPI 0 underrun、143 条 Vulkan 管线 0 失败，补丁队列见 `patches/windows_x64/`） | **四端同源**：同一套 nxnative HLE、Profile、`gfx_vk.c` Vulkan 回放和 `DM_SAVE` 存档格式 |
| **[valentderah/totk-pc-recomp](https://github.com/valentderah/totk-pc-recomp)** | 单作 AOT（王国之泪 1.1.0 / 1.2.1 / 1.4.3） | MIT | 「playable」，支持 DLSS、FSR、HDR、超宽屏、Mod | 单作特调 |
| **[adriadam10/mkw-recomp](https://github.com/adriadam10/mkw-recomp)** | 单作 AOT（马力欧卡丁车：世界，Switch 2 的 1.0.0 / 1.8.0 / 1.9.0），AArch64 → C，NVN2 → Vulkan | MIT | 能完成比赛；构建时会下载 NVIDIA 的 `nvdisasm` 和 `ptxas`（NVIDIA 许可） | 单作特调 |
| dkb-pc-recomp、ssbu-recomp、smo-recomp、switch2-recomp | 单作或通用 | **GPL-3.0** | — | 只能作为**外部程序**，由用户自行获取和运行，**不拷贝代码、不随包分发** |
| Switch2RECOMP | 通用 | **AGPL-3.0** | — | 不集成 |
| LASRecomp、cruisn-blast-recomp | 单作 | 无许可证或 NOASSERTION | — | 不集成 |

> 你给的调研里提醒过「警惕假仓库」：上表的仓库都经 API 核实存在，而且有实际提交和代码规模。但**是否真能工作，要在 RTX 4060 游戏本上实测**才算数。

---

## 3. 演进路线与当前定型架构（v0.5.0 + D-011）

```mermaid
flowchart LR
    W0["W0 实测 (已完成)\nRTX 4060 实测 totk-pc-recomp 1.4.3 NSZ\n与早期 kirikae 基准"] --> W1["W1 Windows 启动器 MVP (已完成)\nTauri 2 + Rust 核心层\n免 Mac/JDK 同时出 Android APK"]
    W1 --> W2["W2 四端同源 (已完成 · D-010)\ndroidplay-core x64 宿主 (dynarmic)\n复用 dm/host、gfx_vk.c 与 DM_SAVE"]
    W2 --> W3["W3 存档互通与收敛 (已完成 · D-011)\nMac ↔ Win11 双向读档验收\n退役 kirikae，收敛为 droidplay-x64 + 单作特调"]
```

- **默认通用引擎（`droidplay-x64`）**：与 macOS / iOS / Android 共用同一套 `dm/host` HLE、167+ Profile、`build-seeds`、`gfx_vk.c` Vulkan 回放和 `DM_SAVE` 存档，支持 Switch 1 + Switch 2、完整更新与 DLC。
- **单作特调（`totk-pc-recomp` / `mkw-recomp`）**：对匹配 TitleID 的作品自动展示，提供原生 60–144 fps / 超宽屏 / DLSS 等专项增强（其中 `totk-pc-recomp v0.5.3-rc1` 已在 RTX 4060 上完成《王国之泪》1.4.3 双 `.nsz` 实测）。
- **已退役候选（`kirikae`，[D-011](05-decision-log.md)）**：因仅支持 Switch 1 纯本体、依赖 Rust + MSVC 与多轮 PGO 且卡在上游事件句柄，实机效果与长期维护成本均不及 `droidplay-x64`，已从代码与 UI 中彻底移除（历史记录保留于 `docs/reviews/`）。
- **Windows on Arm 不在范围内**（D-008）。droidplay-core 自己有 [plan_windows_arm.md](https://github.com/enjoyerofslop/droidplay-core/blob/main/docs/plan_windows_arm.md)，如果上游做出来，用户可以直接用上游的版本。

---

## 4. Windows 启动器（已落地）

| 项 | 方案 |
|---|---|
| 目标 | 出 Windows `.exe`（本机运行）和 Android APK（免 JDK `mkapk`/`apksign` + adb 安装），**不需要 Mac** |
| 体验 | 和 macOS 启动器共用设计 Token（`design/tokens.json` → 自动生成 `windows/ui/tokens.css` 与 `design_tokens.rs`）与交互规范 [02-ui-ux-design-spec.md](02-ui-ux-design-spec.md) |
| 技术选型（已定案 · [D-009](05-decision-log.md)） | **Tauri 2（Rust 跨平台核心层 `windows/crates/karto-core` + 系统 WebView2 + 零打包 ES Module 前端 `windows/ui/`）**。详案见 [06-windows-w1-design.md](06-windows-w1-design.md) 与 [07-windows-w2-x64-host-design.md](07-windows-w2-x64-host-design.md) |
| 工具链自动准备 | Windows x64 架构校验（拒绝 WoA）、Vulkan 1.3 运行时检查、`droidplay-x64` 所需的便携式 `llvm-mingw` + `dynarmic`（0BSD）+ `glslc`，以及 Android 侧的 Python 3.12+、.NET SDK 10、NDK、CMake、adb 与 `openssl`（免 JDK 与 `build-tools`；退役 `kirikae` 后用户运行出包不再需要安装 Rust / MSVC Build Tools） |
| 产物 | `%LOCALAPPDATA%\Karto\exports\windows\<Game>\`（`dmhost_x64_<TID>.exe` + `Launch.bat`，或单作特调 `totk.exe` / `mkw-recomp.exe`）以及 `exports\android\<TID>\<Game>.apk`（及超 2 GiB 时的 `.romfs`）；启动器里点「开始游戏」直接运行 |
| 合规 | 产物包含游戏代码，仅供自用；DLSS、FSR、nvdisasm 等 SDK 由单作引擎自己按其许可在用户机器上下载 |

---

## 5. 风险

1. **上游补丁维护**：`patches/windows_x64/` 应优先回馈上游 `enjoyerofslop/droidplay-core`，减少锁版本 rebase 负担。
2. **单作特调的磁盘与构建负担**：`totk-pc-recomp` 使用 `.nsz` 输入时实测构建峰值达 `49.52 GiB`（约 30 分钟），需在 UI 预检中诚实提醒空间余量。
3. **Switch 2 `mkw-recomp` 待补测**：RTX 4060 已确认满足 `VK_EXT_mesh_shader=true`，但因暂无自有 Switch 2 游戏资产仍标记为未测。
4. **GPL 生态的诱惑**：好几个单作 recomp 是 GPL。必须坚持「外部程序」边界，绝不把代码合进 MIT 仓库。
