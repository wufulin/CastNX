# 独立审阅：D-016 与 08-karto-engine-spec.md（2026-12-10）

> [!NOTE]
> **审阅快照**：本文记录的是 D-016 与 08 文档**修订前**的问题。所有 P0 / P1 / P2 项已于同日在 [05-decision-log.md](../05-decision-log.md) 与 [08-karto-engine-spec.md](../08-karto-engine-spec.md) 中修订；以现行文档为准。

> 审阅对象：[05-decision-log.md](../05-decision-log.md) 中的 D-016，以及 [08-karto-engine-spec.md](../08-karto-engine-spec.md)（均为未提交的工作区改动）
> 方法：逐条对照锁定的 `droidplay-core@f9c4792d` 源码（`gfx_vk.c`、`gfx_vk_draw.inc`、`gfx_vk_rec.inc`、`gfx_vk_pool.inc`、`front_android.c`、`plat_android.c`、`vk_driver.c`）、GitHub API 上的 PR / 分支状态、`seedds/nxnative` 的 compare 结果，以及本仓补丁与实测报告。

## 0. 结论

**方向可以保留，但当前文本不能作为 E0 的开工基线。**「自有 MIT 引擎树 + 直连 nxnative」在许可证上成立，目标也合理。问题出在立项依据：有几条事实错误，性能根因没有经过剖析，「可玩数量」的说法夸大，工期又明显偏乐观——这正是 2026-12-05 审核批评过首版方案的同一类问题。

| 级别 | 数量 | 摘要 |
|---|---|---|
| P0 阻断 | 3 | 立项依据有事实错误；性能根因未经剖析、GE1 指标没有依据；「可玩数量 3.3×」夸大 |
| P1 重要 | 8 | 工期低估、红线文档冲突、BC→ASTC 细节、分辨率档位不可行、GE2 无法量化等 |
| P2 次要 | 5 | 措辞与遗漏 |

---

## 1. P0 阻断

### P0-1 立项依据有事实错误

| 文档里的说法 | 核查结果 | 证据 |
|---|---|---|
| D-016：droidplay-core「停更」，Karto 的上游 PR「长期未合」 | **不成立**。`main` 最后一次提交在 11-24（距今 16 天），但维护者 `enjoyerofslop` **12-06、12-08 仍在逐条审阅**我们的 #565 / #567 并提出具体意见。三个 PR 才开了 4～5 天。仓库共有 449 个分支，我们自己的 #569 / #570（Windows x64）也还开着 | `gh api …/issues/565/comments`、`…/567/comments` |
| D-016 背景②与 08 §3.3①：「缺少 ADPF / AThermalManager 温控闭环」，要新写 `karto_thermal.c` | **不成立**。`plat_android.c` 已经实现了 `APerformanceHint` 会话（API 33，通过 dlsym 加载）：每次呈出时上报帧工作时长，跟随帧步进的目标时长；在 `dm_thermal_now() >= 2` 或帧步进温控上限锁 30 fps 时关闭会话；还提供 `DM_VK_ADPF_THERMAL` / `_DONE` / `_LOG` 开关 | `plat_android.c` L68–125；`gfx_vk.c` L2475–2481 |
| 08 §3.3③：Turnip 加载与崩溃回退要做 | **宿主侧已经有了**：`vk_driver.c` 已实现 `DM_VK_DRIVER`、拷入内部存储、启动记录与崩溃保护、回退系统驱动。缺的只是启动器 UI | `gfx_vk.h` 中的 `vk_driver_*` 声明 |
| BC 纹理在 CPU 上展开「统一膨胀 4×」 | **倍数写错**。实际映射：BC1→RGBA8 是 **8×**；BC2/3/7→RGBA8 是 **4×**；BC4→R8、BC5→RG8 是 **2×**；BC6H→RGBA16F 是 **8×** | `gfx_vk.c` 中的 `bc_target()`（L1461） |

**修正**：D-016 背景改写成「`main` 16 天无新提交；Karto 的 5 个 PR 在审」。E2 的温控部分改为「评估并调参现有 ADPF + 按需补 AThermal headroom 预测」；Turnip 部分改为「只做启动器 UI」。

### P0-2 性能根因没有经过剖析，GE1 指标没有依据

- **`NVN submit+present` 不等于 CPU 提交开销。** 上游自己的注释表明，这个指标**包含帧节拍的休眠时间**：
  - Odin 2 的例子：每帧约 43 ms 工作 + 在这里休眠 7 ms，`submit+present p50` 为 49.7 ms（`gfx_vk.c` L2845）；
  - 录制器的例子：回放 17.3 ms，而 `submit+present p95` 是 28.3 ms（`gfx_vk_rec.inc` L8）。

  所以 Find X10 上《歧路旅人 2》的 24 ms 不能直接当成「CPU 提交瓶颈」，GE1 的「≤ 12 ms」也就没有依据。
- **「逐 Draw 分配描述符」也没有证实。** 7 个核心文件里 `vkAllocateDescriptorSets` 一共只出现 7 次，`gfx_vk_pool.inc` 本身就是池化设计。
- **《宝可梦 剑》在 Find X10 上已经锁定 30 fps，`GPU p50` 为 16–22 ms**，以 GPU 为主。E1 的提交优化对它收益有限。
- 关于 Vulkan 扩展：`front_android.c` L327–330 只是**探测这些扩展并打日志**，核心文件里没有找到 `vkCmdPushDescriptorSetKHR`、`vkCmdBeginRendering`、`vkCmdSet*EXT` 的调用。「没有使用这些扩展」大致成立，但我只查了 7 个核心文件。

**修正**：在 E1 之前插入一个剖析阶段（E0.5），用 Perfetto + simpleperf + Mali 硬件计数器（或 AGI），按线程拆开 guest / replay / recorder / completion / present 各自的耗时，再根据剖析结果定 GE1 的指标和 E1 的优先级。

### P0-3 「可玩游戏 3.3×」夸大，违反「不编造」原则

- 541 是 nxnative 的 `game.tsv` 数量，这些 Profile 是**按 Apple Metal 路径调校的**。droidplay-core 只保留 162 款，是因为 Android 的 Vulkan 回放需要逐作修复。**合入 Profile ≠ 在 Android 上可玩。**
- 39 款 Switch 2 也是一样，而且 Find X10 不支持 `VK_EXT_mesh_shader`。
- 08 §4.2 的三层徽章里，「官方 Profile 已适配（541 款）」如果出现在 Android / Windows 的游戏卡上，会误导用户。

**修正**：徽章按平台区分——Apple 端显示「nxnative Profile」；Android / Windows 端显示「Profile 已收录 · 本平台未验证」，并接入 droidplay 的 Game Status。E 阶段的成功指标改成「Find X10 上实测能进局的款数」，而不是 Profile 数。

---

## 2. P1 重要

1. **工期严重低估**
   - nxnative 自 11-09 起已领先约 **2,379 个提交、≥ 300 个文件**（compare API 只返回前 300 个文件）。这大约是上一次 626 个提交合并的 4 倍，而且要跨过 254 个 Android 文件、`dm/windows_x64` 和 18 项补丁。E0 写「1 周」不现实。
   - `gfx_vk.c` + `gfx_vk_draw.inc` 合计约 **800 KB**，E1 要更换描述符模型和 RenderPass 模型，写「1～2 周」也不现实。
   - 合并基点 `04811a634b7f` 是我推断的：droidplay-core 不是 GitHub fork，compare 返回 404，所以 2,379 是近似值。
   - **建议**：把 E0 拆成 E0a（建自有仓 + 固化补丁，不碰上游）和 E0b（分批 merge nxnative，每一批都过三端回归）。
2. **治理文档与 D-016 冲突**
   - [AGENTS.md](../../AGENTS.md#L18) 的红线仍然写着「锁定版本的 droidplay-core + 补丁队列」。
   - 以下文档仍把 droidplay-core 当作底座：README（7 处）、README.en（5 处）、00 文档（13 处）、01 文档（10 处）、04 文档（4 处）。
   - `brand_config.py` 和 `brand.rs` 里的 `UPSTREAM_REPO_URL` 仍指向 droidplay-core。
   - 现在是两套规则并存。**AGENTS 红线必须在 E0 之前改掉。**
3. **BC→ASTC 方案的细节有误**
   - `apple/0002` 实际上**只做 BC1–3→ASTC**（`bc2astc_body.inc`，Metal kernel），BC4–7 是有意保留解压的，而且 `nvn_texkey` 会让对 alpha 敏感的贴图保持 RGBA8。08 文档写「移植 apple/0002 的 BC1/3/7→ASTC」与事实不符：BC7→ASTC 是新工作，画质风险高；`shaders/bc_to_astc4x4.comp` 这个文件名是虚构的，实际需要把 MSL 移植到 GLSL / SPIR-V。
   - BC4/5→EAC「数学精度对齐」不成立：两者的插值方案不同，这是有损转码。
   - BC1 转 ASTC 4×4 会让每像素从 0.5 B 变成 1 B，ETC2 RGB8（0.5 B/px）带宽更省。但 Find X10 是否支持 `textureCompressionETC2` 在 spike 报告里**没有记录**，需要实测。
   - 许可证：要写明**禁止使用 ARM astc-encoder（Apache-2.0）**；CAS 如果参考 AMD FidelityFX（MIT），需要登记到 THIRD_PARTY_LICENSES。
4. **分辨率档位做不到**
   - 回放层没有渲染缩放的基础设施：核心文件里找不到 render scale 相关代码。
   - 「720p」只能靠把游戏切到 Handheld 模式，这会改变游戏自己的 LOD 和逻辑，不是渲染倍率。
   - 「900p」不是 Switch 的任何一种模式。
   - 温控 SEVERE 时「平滑降倍率」需要一整套新的分辨率缩放系统，应该移出 E2 单独立项。
5. **GE2 无法量化**
   - 「显著下降」没有阈值，也没有测量方法。
   - 需要写清楚：固定场景、亮度、环境温度、起始电量，开飞行模式；每组 15 分钟 × 3 次；用 `batterystats` 取平均电流、用 `thermalservice` 取温度；对照组是同一游戏的 `v0.5.0` APK。
6. **不宜全局默认开启异步录制**
   - 上游注释明确说要等「更多游戏和设备跑过」再默认开启。
   - 应改为按游戏 allowlist 开启，并保留回退。
7. **骁龙路径无法验证**
   - D-006 里没有 Adreno 测试机。
   - `feature_list.json` 中 E2 的验收项包含 Turnip，应该拆出去：E2 只交付启动器 UI 和包结构测试。
8. **GE0 漏了 iOS**
   - `apple/0002`～`0004`（共享壳）需要回归验证。

---

## 3. P2 次要

- 「Vulkan 1.0 同步提交模型」这个说法不准：引擎已经在用 `Features2`，有完成线程、分块提交和可选的录制线程。应改为「未使用 push_descriptor / dynamic_rendering / EDS / GPL」。
- GPL（graphics pipeline library）在 Mali 上的驱动质量参差不齐，需要按设备提供开关。
- D-016 没有交代与上游的关系。建议继续回馈 droidplay-core（维护者是活跃的），这样可以降低自有分叉的维护成本。
- 没有说明 `droidplay-x64` 这个引擎 ID（Rust 与 UI 中都在用）要不要改名，以及引擎 stamp key 变化后用户本地已有的构建缓存如何失效。
- 既有缺陷：`tools/engine.py export --scope` 的可选值里缺 `windows_x64`。

---

## 4. 成立的部分（保留）

- 许可证判断正确：nxnative、droidplay-core、bcdec、libadrenotools、dynarmic 都可以纳入 MIT 树。
- 保持 `DM_SAVE` 布局不变，四端存档继续互通。
- 诚实验证边界的写法（「待真机补测」）是对的，只需要套用到徽章和 GE2 上。
- 「不用补丁队列、改用自有主干」在维护成本上确实更优。
