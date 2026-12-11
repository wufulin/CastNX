# 08 · 自研引擎 `karto-engine` 架构与实施规范

> **状态**：**Phase E0a 建仓切换与 Phase E0b 全量合并（550 Profile，`wufulin/karto-engine@cc99704a9d0f`）已完成 Find X10 + Mac 实机回归**（Win11 RTX 4060 离线待补测、iOS 延后），**Phase E1 Find X10 剖析与闸门 GE1 已达成**（详录见 [phase-e1-profiling-report.md](reviews/phase-e1-profiling-report.md)，E2/E3 优先级与阈值已锁定并回填至 [feature_list.json](../feature_list.json)；决策见 [D-016](05-decision-log.md)）。本文已按 [2026-12-10 独立审阅](reviews/2026-12-10-d016-engine-spec-review.md) 修订。
> **两个目标**：① 降低 Android（Mali / 骁龙）的掉帧与发热；② 增加能玩的游戏数量（nxnative Profile 与 Switch 2）。
> **原则**：先剖析、后优化；Profile 收录数不等于可玩；所有帧率、耗时、电流、温度只写实测值。

---

## 1. 已核实的起点（`droidplay-core@f9c4792d`，2026-12-10）

### 1.1 已经有、复用即可的能力

| 能力 | 位置 | 现状 |
|---|---|---|
| ADPF 性能提示会话 | `dm/android/plat_android.c` | `APerformanceHint`（API 33，通过 dlsym 加载）：每次呈出时上报帧工作时长，跟随帧步进的目标时长；设备过热（`dm_thermal_now() >= 2`）或帧步进温控上限锁 30 fps 时关闭会话；开关 `DM_VK_ADPF_THERMAL` / `_DONE` / `_LOG` |
| 自定义 Vulkan 驱动（Turnip） | `dm/android/vk_driver.c` | `DM_VK_DRIVER`：拷入内部存储后加载，有启动记录与崩溃保护，失败回退系统驱动 |
| 异步录制线程 | `dm/android/gfx_vk_rec.inc` | `DM_VK_RECORDER=1` 时开启；上游注释说明「在更多游戏和设备跑过之前」保持默认关闭 |
| KGSL 频率下限 | `dm/android/gfx_vk_floor.inc` | `DM_VK_GPU_FLOOR`：默认关闭，只有《王国之泪》默认开启 |
| 显示节拍 | `dm/android/gfx_vk_vsync.inc` | `VK_GOOGLE_display_timing` 把帧对齐到 vsync 网格 |
| BC 纹理（Apple 端） | 本仓 `patches/apple/0002` | Metal 计算着色器把 BC1–3 转成 ASTC 4×4；BC4–5 用 GPU 解压；BC6H / BC7 / 3D 纹理走 CPU `bcdec` 兜底；对 alpha 敏感的贴图通过 `nvn_texkey` 保留 RGBA8 |

### 1.2 缺失或可以改进的部分

| 项 | 现状 | 证据 |
|---|---|---|
| 现代 Vulkan 扩展 | 没有使用 `VK_KHR_push_descriptor`、`VK_KHR_dynamic_rendering`、`VK_EXT_extended_dynamic_state{,2,3}`、`VK_EXT_graphics_pipeline_library`，仍用 `vkCreateRenderPass` | `front_android.c` L327–330 只探测这些扩展并写日志；核心文件里没有对应的 `vkCmd*` 调用 |
| Android 上的 BC 纹理 | 无 BC 硬件时由 CPU 解码后存为未压缩格式：BC1→RGBA8（8×）、BC2/3/7→RGBA8（4×）、BC4→R8 与 BC5→RG8（2×）、BC6H→RGBA16F（8×） | `gfx_vk.c` 中的 `bc_target()` |
| 渲染分辨率缩放 | 回放层没有渲染缩放的基础设施 | 核心文件里没有 render scale 相关代码 |
| Profile 与核心代码 | 162 款 `game.tsv`（Switch 2 11 款）；nxnative 已有 541 款（Switch 2 39 款），领先约 2,379 个提交 | GitHub API 实查 |

### 1.3 现有实测基线（来自 [phase-s-spike-report.md](reviews/phase-s-spike-report.md)，OPPO Find X10）

- 《歧路旅人 2》城镇：帧时 p50 `34.65–38.97 ms`，`GPU p50 9.84–11.22 ms`，`NVN submit+present p50 24.05–25.28 ms`，`TOTAL PSS 3.41 GiB`。
- 《宝可梦 剑》：锁定 30 fps，`GPU p50 16.36–22.55 ms`，首启 575 条管线累计编译 `8.42 s`。

> [!IMPORTANT]
> `NVN submit+present` **包含帧节拍休眠**。上游注释里的例子：「约 43 ms 工作 + 在此休眠 7 ms → `submit+present p50 49.7 ms`」。所以 24 ms 不能直接当作 CPU 提交开销，真正的瓶颈要由 E1 剖析确定。

---

## 2. 仓库拓扑与上游同步

```mermaid
flowchart TB
    NX["seedds/nxnative (MIT)\nHLE · NVN/NVN2 · 541 game.tsv"]
    DP["enjoyerofslop/droidplay-core (MIT)\nAndroid / Windows 移植修复"]
    subgraph KE["wufulin/karto-engine (MIT)"]
        TrNX["跟踪分支 upstream-nxnative"]
        TrDP["跟踪分支 upstream-droidplay"]
        Main["main\n固化 18 项 Karto 补丁 + 自研改动"]
    end
    subgraph KA["wufulin/Karto (MIT)"]
        Pin[".upstream-ref 锁定 karto-engine SHA"]
    end
    NX --> TrNX -->|"分批 merge"| Main
    DP --> TrDP -->|"按需 merge / cherry-pick"| Main
    Main -->|"通用修复回馈"| DP
    Main -->|"锁定 SHA"| Pin
```

- **E0a 切换时一起改的地方**：`.upstream-ref`、[brand_config.py](../tools/brand_config.py) 和 `windows/crates/karto-core/src/brand.rs` 里的 `UPSTREAM_REPO_URL`、[AGENTS.md](../AGENTS.md) 引擎红线、README 与 00 / 01 / 04 文档。`patches/series` 清空，`tools/engine.py` 保留，只用于锁定 SHA 和临时热修；Swift / Rust / Python 三端的 stamp key 算法不变。
- **每次合并都要过的接口守卫**：
  1. 用 `patch_nso.py` 的 `DM_TARGET=apple|android|x64` 三种目标改写同一批样本；
  2. `dm/host` 新增的 Darwin API 要在 `dm/android/compat/` 和 `dm/windows_x64/compat/` 补上垫片；
  3. 重新生成 Windows x64 的 HLE / NVN 适配器（`gen_x64_adapters.py`），确保没有漏项；
  4. 运行 `tools/verify_profiles.py`，三种目标都要能生成 `game_profile.h`。
- **上游关系**：通用修复继续向 droidplay-core 与 nxnative 提 PR（droidplay-core 维护者仍在审阅 Karto 的 PR）。补丁被上游合入后，下一次同步时从 `karto-engine` 里去掉对应的重复改动。

---

## 3. 分阶段计划

> 工期是粗估，E0b 第一批合并完成后重新校准。没有达到闸门就不进入下一阶段。

| 阶段 | 粗估工期 | 交付内容 | 闸门 |
|---|---|---|---|
| **E0a · 自立底座** | 1～2 周 | 1. 建立 `wufulin/karto-engine`（MIT），把 18 项补丁原生固化进主干，**不引入任何上游新提交**；<br>2. Karto 主仓切换到锁定 `karto-engine`，同步修改 AGENTS 红线、品牌常量、README 与 00 / 01 / 04 文档 | **GE0a**：产物行为与 `v0.5.0` 一致——Find X10（APK）、RTX 4060（`.exe`）、Mac（`.app`）、iPhone 15（共享壳）都能出包进局，用《歧路旅人 2》《宝可梦 剑》做回归；`DM_SAVE` 存档四端互通；五大门禁全绿 |
| **E0b · 分批合并 nxnative** | 4～8 周 | 1. 约 2,379 个提交分 8～12 批合并，每批约 200～300 个提交，按子系统切分；<br>2. 新增 `tools/verify_profiles.py`；<br>3. 生成按平台区分的兼容目录 `profiles_index.json`（规则见第 5 节） | **GE0b**（每一批都要过）：Android / Mac / Win x64 / iOS 四个目标编译通过；上游 `dm/tools/tests` 通过；两款回归游戏在 Find X10 / Mac / RTX 4060 上不退化。<br>**全部合完后**：`verify_profiles.py` 对全部 `game.tsv` 在三种目标下零失败；用户自有游戏中凡是新收录了 Profile 的，**全部在 Find X10 上实测并如实记录**（能进局 / 能玩 / 失败） |
| **E1 · 剖析** | 约 1 周 | 1. 按第 4 节规程，在 Find X10 上采集《歧路旅人 2》城镇与《宝可梦 剑》球场的 Perfetto 系统 trace、simpleperf 调用栈和 Mali GPU 计数器（或 AGI）；<br>2. 按线程拆分 guest / 回放 / 录制 / 完成 / 呈出各自的 CPU 时间与等待时间；<br>3. 产出 `docs/reviews/phase-e1-profiling-report.md` | **GE1**：报告给出两款游戏各自的主瓶颈（必须有 trace 证据），并据此锁定 E2 的候选优先级和 E2 / E3 的量化阈值，回填到 [feature_list.json](../feature_list.json) |
| **E2 · Vulkan 回放优化** | 4～8 周（按 E1 结论调整） | 只做 E1 证实有收益的项，候选：<br>1. 用 `VK_KHR_push_descriptor` 处理热路径描述符；<br>2. 用 `VK_KHR_dynamic_rendering` 替代 RenderPass，并做附件 load / store 剪枝（减少 TBDR 瓦片写回）；<br>3. 用 `VK_EXT_extended_dynamic_state{,2,3}` + `VK_EXT_graphics_pipeline_library` 减少 PSO 数量和编译卡顿；<br>4. 异步录制改为**按游戏 allowlist 默认开启** | **GE2**：E1 报告定位的主瓶颈指标，在同场景下较 E1 基线下降 **≥ 25%**（目标线，可在 E1 报告中修订）；帧率 p50 / p95 不低于基线；RTX 4060 与 Find X10 截图零视觉回归。**每一项都要有独立开关**（例如 `DM_VK_PUSH_DESC=0`），并且能按设备或驱动自动关闭 |
| **E3 · 移动端降耗** | 3～5 周 | 1. 把 `apple/0002` 的 BC1–3→ASTC 4×4 算法（`bc2astc_body.inc`）移植为 GLSL / SPIR-V 计算着色器，沿用 `nvn_texkey` 的 alpha 敏感规则；<br>2. 若实测 Find X10 支持 `textureCompressionETC2`，评估 BC1→ETC2 RGB8（同为 0.5 B/px）；<br>3. BC4 / 5→EAC R11 / RG11 只作为**可选的有损转码**，必须先过画质闸门；BC6H / BC7 保持现有解码方式；<br>4. 用第 4 节规程评估并调参现有 ADPF；按需补 `AThermal_getThermalHeadroom` 预测；<br>5. 桌面启动器加骁龙 Turnip 驱动的导入 UI（引擎侧已具备）。<br>新逻辑都写在 `karto-engine` 里，并保留开关 `DM_VK_BC_MODE=astc\|decode` | **GE3**：<br>- 纹理内存：`gfx_vk_memreport` 报告中被转码部分的显存下降 **≥ 70%**（RGBA8 4 B/px → ASTC 1 B/px，理论值 75%）；<br>- 画质：转码贴图与 `bcdec` 参考解码相比 PSNR **≥ 38 dB**，低于阈值的贴图自动回退；<br>- 功耗：按第 4 节规程，同场景较 `v0.5.0` 基线，平均放电电流下降 **≥ 10%** 或 15 分钟电池温升下降 **≥ 1.5 °C**，且帧率 p50 不低于基线（目标线，可在 E1 报告中修订）；<br>- Turnip：只验收启动器 UI 和包结构金样测试，真机标注「待 Adreno 真机补测」 |
| **E4 · Switch 2 与兼容目录** | 2～3 周 | 1. 39 款 Switch 2 Profile 与动态 60 GB 分配器在 Android 39 位地址空间下的验证；<br>2. `gfx_vk_mesh` 与 `gfx_vk_meshemu` 在 E2 新管线下用 `spirv-val` 做离线全量校验；<br>3. Mac 与 Win11 启动器接入 `profiles_index.json`，按第 5 节规则显示徽章 | **GE4**：内置着色器和样本着色器 100% 通过 `spirv-val`；启动器的徽章与 `profiles_index.json` 及实测记录一致；五大门禁全绿。没有自有 Switch 2 游戏时，**不写任何 Switch 2 实机结论** |

### 3.1 不在本轮范围

- **渲染分辨率缩放**（例如 900p 档、过热时自动降分辨率）：回放层没有这套基础设施，需要单独立项评估。把游戏切到 Handheld 模式只是改变运行模式（游戏自己会调整 LOD），不能等同于渲染倍率。
- **骁龙（Adreno）专项性能调优**：没有测试机，等补充设备后再立项。
- **Windows x64 性能改造**：本轮只保证 E0 合并后功能不退化。

---

## 4. 测量规程（E1～E3 通用）

| 项 | 要求 |
|---|---|
| 设备状态 | 飞行模式（adb 用 USB 连接）、屏幕亮度固定 50%、关闭自动亮度、起始电量 80%～90%、测试期间不充电（`dumpsys battery unplug`）、记录环境温度（目标 25 ± 2 °C） |
| 场景 | 每款游戏使用同一份存档、同一个地点、同一套操作；先热身 2 分钟（管线缓存已经热） |
| 时长与次数 | 每组 15 分钟，重复 3 次，取中位数；对照组为同一游戏的 `v0.5.0` APK |
| 帧率与耗时 | 引擎日志中的帧时 p50 / p95、`GPU p50`、各线程 CPU 时间（Perfetto） |
| 电流 | `/sys/class/power_supply/battery/current_now` 以 1 Hz 采样后取平均（采样口径在 E1 报告中固定） |
| 温度 | `dumpsys thermalservice` 中的电池 / 机身温度，分别在第 0 分钟和第 15 分钟记录 |
| 内存 | `dumpsys meminfo <pkg>` 的 `TOTAL PSS` / `GL mtrack`，以及 `gfx_vk_memreport` |
| 记录 | 原始 trace 与日志保存在本机数据目录，不提交到仓库；报告只引用数值和文件名 |

---

## 5. 兼容性标注规则

| 标签 | 适用平台 | 判定条件 |
|---|---|---|
| **已实测可玩** | 按平台分别判定 | 本仓在该平台的测试设备上实测进局，并有报告 |
| **Profile 已收录 · 本平台未验证** | Android / Windows / iOS | 命中 `karto-engine` 的 `game.tsv`，但没有在该平台实测 |
| **nxnative Profile** | Mac | 命中 `game.tsv`（nxnative 的调校目标就是 Apple 路径） |
| **通用模式** | 全部 | 没有 Profile，走默认改写，提示存在兼容风险 |

- **禁止**把 Profile 收录数宣传成「可玩数量」。对外只说「收录 N 款 Profile」和「已实测 M 款」。
- 安卓端可以参考 droidplay-core 的 Game Status，但必须注明来源和测试设备。

---

## 6. 许可证与红线

- `karto-engine` 全仓 MIT，保留 nxnative、droidplay-core、bcdec（MIT / Unlicense）、libadrenotools（BSD-2-Clause）、dynarmic（0BSD）等上游的版权声明，并同步更新 [THIRD_PARTY_LICENSES.md](../THIRD_PARTY_LICENSES.md) 与 `NOTICE`。
- **禁止**引入 GPL / AGPL / Apache-2.0 / 无许可证源码（[D-012](05-decision-log.md)），**包括 ARM `astc-encoder`（Apache-2.0）**。ASTC 转码只用本仓 MIT 的 `bc2astc` 实现。
- 如果参考 AMD FidelityFX CAS（MIT）实现锐化，需要登记到 THIRD_PARTY_LICENSES。
- 数据隔离、品牌标识、`DM_SAVE` 路径规则保持不变（见 [00-master-architecture.md](00-master-architecture.md) 第 4 节）。

---

## 7. 风险

| 风险 | 应对 |
|---|---|
| nxnative 合并冲突远超预期 | 按批合并、每批回归；某个子系统冲突过大时，暂停在上一批并先回馈上游 |
| E1 剖析发现瓶颈在 guest 代码而不在回放层 | E2 缩小范围，优先做 PSO / 管线编译和 E3 降耗；如实更新目标 |
| Mali 驱动对 GPL / dynamic_rendering 的支持有缺陷 | 每项保留开关，按驱动版本自动关闭 |
| ASTC 转码出现画质伪影 | PSNR 闸门 + `nvn_texkey` 规则 + 按游戏关闭 |
| 只有一台安卓测试机 | 报告中写明设备，结论不外推到其他 GPU |
