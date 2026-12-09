# 04 · Windows 11 端方案（仅 x86-64）

> 范围：**只支持 Windows 11 x64**，不支持 Windows on Arm（[05-decision-log.md](05-decision-log.md) D-008）。

> 状态：**已落地（v0.5.0）**。Windows 通用引擎按 [D-011](05-decision-log.md) 收敛为四端同源 **`droidplay-x64`** + 单作特调 `totk-pc-recomp` / `mkw-recomp`（`kirikae` 已退役移除）。验证机：NVIDIA RTX 4060 游戏本（x86-64）。
> 前置决策：Windows 产物在 Windows 上构建，并单独做 Windows 版启动器（[05-decision-log.md](05-decision-log.md) D-003）。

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
| **droidplay-core x64 宿主**（[plan_windows_x64.md](https://github.com/enjoyerofslop/droidplay-core/blob/main/docs/plan_windows_x64.md) · CastNX [07-windows-w2-x64-host-design.md](07-windows-w2-x64-host-design.md)） | 运行时 JIT：dynarmic（A64 前端 + x64 后端），通过生成的 AAPCS64 适配器桥接到宿主函数 | dynarmic 为 0BSD，主仓库 MIT | **Phase W2 已落地实机验证**（RTX 4060《宝可梦 剑》v1.3.2+DLC 1080p 锁定 30 fps、WASAPI 0 underrun、143 条 Vulkan 管线 0 失败，补丁队列见 `patches/windows_x64/`） | **四端同源**：同一套 nxnative HLE、Profile、`gfx_vk.c` Vulkan 回放和 `DM_SAVE` 存档格式 |
| **[valentderah/totk-pc-recomp](https://github.com/valentderah/totk-pc-recomp)** | 单作 AOT（王国之泪 1.1.0 / 1.2.1 / 1.4.3） | MIT | 「playable」，支持 DLSS、FSR、HDR、超宽屏、Mod | 单作特调 |
| **[adriadam10/mkw-recomp](https://github.com/adriadam10/mkw-recomp)** | 单作 AOT（马力欧卡丁车：世界，Switch 2 的 1.0.0 / 1.8.0 / 1.9.0），AArch64 → C，NVN2 → Vulkan | MIT | 能完成比赛；构建时会下载 NVIDIA 的 `nvdisasm` 和 `ptxas`（NVIDIA 许可） | 单作特调 |
| dkb-pc-recomp、ssbu-recomp、smo-recomp、switch2-recomp | 单作或通用 | **GPL-3.0** | — | 只能作为**外部程序**，由用户自行获取和运行，**不拷贝代码、不随包分发** |
| Switch2RECOMP | 通用 | **AGPL-3.0** | — | 不集成 |
| LASRecomp、cruisn-blast-recomp | 单作 | 无许可证或 NOASSERTION | — | 不集成 |

> 你给的调研里提醒过「警惕假仓库」：上表的仓库都经 API 核实存在，而且有实际提交和代码规模。但**是否真能工作，要在 RTX 4060 游戏本上实测**才算数。

---

## 3. 推荐路线

```mermaid
flowchart LR
    W0["W0 实测 (1 周)\n在 4060 游戏本上用原生方式跑:\nkirikae 通用 + totk-pc-recomp / mkw-recomp\n记录帧率、构建耗时、兼容性"] --> W1["W1 Windows 启动器 MVP\n通用引擎: kirikae\n特调抽屉: totk / mkw\n同时出 Android APK (droidplay-core 能在 Windows 上运行)"]
    W1 --> W2["W2 四端同源 (与上游共建)\n参与 droidplay-core x64 宿主 (dynarmic)\n达标后作为第二个通用引擎提供"]
    W2 --> W3["W3 存档互通\nARM64 家族 ↔ Windows 存档迁移工具"]
```

- **短期（W1）**：用现成可玩的引擎，最快把 Windows 端的体验做出来，打出差异化。
- **长期（W2）**：如果 droidplay-core 的 x64 宿主能跑起来，Windows 就能和另外三端共用 Profile、存档和 Vulkan 回放，真正四端同源。两个通用引擎由用户在抽屉里切换；默认用哪个，按实测结果决定。
- **Windows on Arm 不在范围内**（D-008）。droidplay-core 自己有 [plan_windows_arm.md](https://github.com/enjoyerofslop/droidplay-core/blob/main/docs/plan_windows_arm.md)，如果上游做出来，用户可以直接用上游的版本。

---

## 4. Windows 启动器（后续版本）

| 项 | 方案 |
|---|---|
| 目标 | 出 Windows `.exe`（本机运行）和 Android APK（免 JDK `mkapk`/`apksign` + adb 安装），**不需要 Mac** |
| 体验 | 和 macOS 启动器共用设计 Token（`design/tokens.json` → 自动生成 `windows/ui/tokens.css` 与 `design_tokens.rs`）与交互规范 [02-ui-ux-design-spec.md](02-ui-ux-design-spec.md) |
| 技术选型（已定案 · [D-009](05-decision-log.md)） | **Tauri 2（Rust 跨平台核心层 `windows/crates/castnx-core` + 系统 WebView2 + 零打包 ES Module 前端 `windows/ui/`）**。详案与 RTX 4060 验收手册见 [06-windows-w1-design.md](06-windows-w1-design.md) |
| 工具链自动准备 | Windows x64 架构校验（拒绝 WoA）、Vulkan 1.3 运行时检查、Rust（rustup）、Visual Studio Build Tools（MSVC 链接器，需要用户接受微软许可），以及 Android 侧的 Python 3.12+、.NET SDK 10、NDK、CMake、adb 与 `openssl`（免 JDK 与 `build-tools`） |
| 产物 | `%LOCALAPPDATA%\CastNX\exports\windows\<Game>\<game>.exe` + 资源目录，以及 `exports\android\<TID>\<Game>.apk`（及超 2 GiB 时的 `.romfs`）；启动器里点「开始游戏」直接运行 |
| 合规 | 产物包含游戏代码，仅供自用；DLSS、FSR 等 SDK 由引擎自己按其许可在用户机器上下载 |

---

## 5. 风险

1. **AOT 的覆盖率**：间接跳转覆盖不全时，会频繁回退到解释器而掉帧。kirikae 的「记录路径、下次补编」机制可以缓解，但需要多跑几轮。
2. **用户机器上的构建负担**：需要 Rust 和 MSVC（数 GB），首次构建耗时较长。
3. **两套 HLE 的长期维护**：kirikae 和 nxnative 的兼容性问题要分别跟进。这也是 W2（四端同源）有长期价值的原因。
4. **GPL 生态的诱惑**：好几个单作 recomp 是 GPL。必须坚持「外部程序」边界，绝不把代码合进 MIT 仓库。
