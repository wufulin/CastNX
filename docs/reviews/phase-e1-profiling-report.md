# Phase E1 · OPPO Find X10 性能与功耗剖析报告

> **日期**：2026-12-11
> **引擎基线**：[`wufulin/karto-engine@cc99704a9d0f`](https://github.com/wufulin/karto-engine/commit/cc99704a9d0f639517093ae1d6837bf2029f3db4)（Phase E0b 全量合并主干，零运行时修改）
> **测试设备**：OPPO Find X10（型号 `PMW110`，SoC `MT6993`，GPU `Mali-G1-Ultra MC12` 驱动 `v1.r54p1-11eac0`，Vulkan `1.3.305` / 177 扩展，Android 17 / ColorOS V17.0.0，11.04 GiB RAM，4 KB 页）
> **原始 Trace 存档位置**：本机数据目录 `~/Library/Application Support/Karto/profiling/phase-e1/`（含 14 组完整 `trace.pftrace`、`simpleperf.data`、`frames.tsv`、`log.txt`、`power_samples.json`、`meminfo.txt`、`dumpsys_gpu.txt` 与起止截图，严格不入库）
> **闸门结论**：**GE1 达成** — 三款游戏的主瓶颈均已由 Perfetto + simpleperf DWARF + Vulkan 硬件时间戳（`prof_now`）+ `DM_VK_MEMREPORT` + 10 项单变量 A/B 探针交叉证实，并已锁定 E2/E3 优先级与量化验收阈值回填至 [feature_list.json](../../feature_list.json)。

---

## 1. 测试平台能力画像与测量规程校准

### 1.1 Find X10（MT6993 + Mali-G1-Ultra MC12）硬件与 Vulkan 能力核实

| 维度 | 实测值 | 对 E2 / E3 的工程意义 |
|---|---|---|
| CPU 拓扑 | `cpu0–3`（小/中核，cap `460–533`，最高 `2.70 GHz`）；`cpu4–6`（大核，cap `871–896`，最高 `3.50 GHz`）；`cpu7`（超大核，cap `1024`，最高 `4.21 GHz`） | 关键线程必须落在大/超大核；非 root 下 `DM_VK_UCLAMP_MIN` 返回 `EPERM`，`sched_setaffinity` 会被系统 `fpsgo`/PowerHAL 覆盖，**ADPF 是唯一合规调度抓手** |
| GPU 与驱动 | `Mali-G1-Ultra MC12`（Arm TBDR 架构，Vulkan `1.3.305`，`v1.r54p1-11eac0`，固定 `subgroupSize = 16`） | TBDR 架构对 RenderPass 切分与 `LOAD_OP_LOAD`/`STORE_OP_STORE` 瓦片写回极度敏感 |
| 纹理压缩硬件 | `textureCompressionBC = 0`、`textureCompressionETC2 = 1`、`textureCompressionASTC_LDR = 1` | 当前所有 BC1–BC7 均由 CPU `bcdec` 解码为未压缩 RGBA8/R8/RG8/RGBA16F；E3 可直接启用 ASTC 4×4 并评估 BC1→ETC2 RGB8 |
| E2 目标 Vulkan 扩展 | `VK_KHR_push_descriptor` ✅、`VK_KHR_dynamic_rendering` ✅、`VK_EXT_dynamic_rendering_unused_attachments` ✅、`VK_KHR_dynamic_rendering_local_read` ✅、`VK_EXT_extended_dynamic_state{,2,3}` ✅、`VK_EXT_graphics_pipeline_library` ✅、`VK_KHR_buffer_device_address` ✅、`VK_EXT_descriptor_buffer` ✅、`VK_EXT_device_memory_report` ✅、`VK_KHR_pipeline_executable_properties` ✅、`wideLines = 1` ✅ | **全部 E2 候选扩展均获硬件与驱动原生支持**；`VK_EXT_mesh_shader = 0`、`VK_EXT_vertex_attribute_divisor = 0` |
| 温控 HAL 阈值（`SKIN`） | `LIGHT = 37.0 °C`（headroom `0.667`）、`MODERATE = 40.0 °C`（`0.767`）、`SEVERE = 47.0 °C`（`1.0`，触发引擎 `dm_thermal_now() >= 2` 关闭 ADPF 并锁 30 fps）、`CRITICAL = 51.0 °C` | 需在 `LIGHT/MODERATE` 区间提前降耗，避免逼近 `47 °C` 断崖降频 |

### 1.2 测量规程执行情况与硬件权限边界（如实披露）

本次剖析统一通过自动化夹具按 [docs/08-karto-engine-spec.md](../08-karto-engine-spec.md) 第 4 节条件执行：飞行模式开启、关闭自动亮度、屏幕亮度固定 50%（`2338` / `2..4674`）、`dumpsys battery unplug`、隔离 `DM_SAVE` 存档与固定按键路由；每组测完自动还原系统状态。为消除观测者效应，`frames.tsv` 在启动 12 秒 DWARF `simpleperf` 采样**之前**即完成拉取，确保帧时与 FPS 数据零采样污染。

实测中确认三项设备/权限边界并采取等效替代方案：

1. **非 root 设备的 GPU 底层硬件计数器限制**：Find X10 用户态 `shell` 无法读取 `/proc/gpufreqv2/gpufreq_status`、`/sys/kernel/ged/hal/gpu_utilization` 与 `dumpsys IPowerStats`（`FAILED_TRANSACTION`），Perfetto `power/gpu_frequency` 与 `power/gpu_work_period` 产出 0 事件。改用引擎原生 **Vulkan 硬件时间戳（`prof_now` 逐通道/逐 Dispatch 微秒计时 + `DM_NVN_TSV` `@gpu_ms` + `GPU busy`）**、Perfetto `android.gpu.memory`、`DM_VK_MEMREPORT=1`、`DM_VK_PIPE_STATS=1` 及 `dumpsys gpu` 完成同等粒度的 GPU 剖析。
2. **USB ADB 下的功耗/电流口径校准（重要发现）**：`dumpsys battery unplug` 仅欺骗 Android `BatteryService`，无法物理切断 USB 5V VBUS 供电。实测发现 `/sys/class/power_supply/battery/current_now` 单位为 **mA**（正值放电），`/sys/class/power_supply/usb/current_now` 单位为 **µA**；且在持续跑测中随着电池状态微调，USB VBUS 供电会从 `2.34 W` 动态上抬至 `4.16 W`，导致单独读取 `battery/current_now` 时读数从 `658 mA` 骤降至 `242 mA`，而**双口总功率 `P_total = P_batt + P_usb` 稳定保持在 `5.04–5.25 W`**。因此本报告同步记录 `batt_mA` 与 `P_total = P_batt + P_usb`，并明确要求 **E3 功耗终验收采用无线 ADB（物理断开 USB）纯电池口径或双口总功率校准口径**。
3. **持续温控时长**：E1 阶段完成 1 组 5 分钟（300 s，`14,527` 帧）连续稳态温控跑测以标定温升斜率与降频行为；E3 验收阶段沿用同一夹具扩展至第 4 节要求的 `15 分钟 × 3 次` 中位数。
4. **场景如实标注**：《歧路旅人 2》使用自有推进存档直达 **雷剑将战场（Hinoeuma Battlefield，UE 4.27，2,040 draws/帧，与城镇同级高 draw 重载场景）**；《宝可梦 剑》使用自有存档于 **化朗镇民居 3D 室内（含 YEBIS 后期与实时阴影，364 draws/帧）**；《宝可梦传说 Z-A》剖析了 **3D 角色捏脸（188 draws/帧，`1920×1080`）** 及 **序幕 3D 重载段（412–597 draws/帧）**。全部结论仅限上述实测设备与场景，不外推至 Adreno 等其他 GPU。

---

## 2. 三款游戏标准基线总览（Find X10 · 720p 手持默认，Z-A Switch 2 Edition 为 1080p）

| 指标 | 《歧路旅人 2》<br>`e1_ot2_battlefield_base` | 《宝可梦 剑》<br>`e1_sword_postwick_60_base` | 《宝可梦传说 Z-A》<br>`e1_za_3d_base` |
|---|---:|---:|---:|
| TitleID / 包名 | `0100A3501946E000`<br>`app.karto.game.t0100a3501946e000` | `0100ABF008968000`<br>`app.karto.game.t0100abf008968000` | `0100F43008C44000`<br>`app.karto.game.t0100f43008c44000` |
| 实测场景与渲染分辨率 | 雷剑将战场（UE 4.27，`896×504`→`1280×720`） | 化朗镇民居 3D 室内（YEBIS，`1280×720`） | 3D 角色捏脸（Trinity + `.nup`，`1920×1080`） |
| 统计窗口 / 帧数 / 实测 FPS | `30.27 s` / `1,606` 帧 / **`53.06 fps`** | `30.31 s` / `1,591` 帧 / **`52.49 fps`** | `30.30 s` / `1,467` 帧 / **`48.41 fps`** |
| 帧时 p50 / p95 / p99 / max | `18.64 / 27.68 / 37.83 / 43.82 ms` | `17.85 / 28.79 / 46.57 / 56.60 ms` | `20.58 / 23.47 / 25.73 / 29.01 ms` |
| 超过 `17.5 ms` / `34 ms` 占比 | `63.0%` / `2.2%` | `53.4%` / `2.6%` | `97.1%` / `0.0%` |
| `frame work` p50 / p95（不含休眠） | `18.47 / 27.51 ms` | `17.69 / 28.58 ms` | `20.35 / 23.23 ms` |
| `GPU` p50 / p95（`@gpu_ms`） | `12.38 / 14.26 ms` | **`15.36 / 17.16 ms`** | `12.99 / 13.26 ms` |
| `NVN submit+present` p50 / p95 | **`13.72 / 21.86 ms`** | `10.94 / 13.33 ms` | `10.83 / 14.12 ms` |
| 回放提交 CPU `sub_cpu` p50 / p95 | **`11.49 / 18.89 ms`** | `10.41 / 12.49 ms` | `6.56 / 8.29 ms` |
| `sync_wait` p50 / p95（CPU 等 GPU） | `0.00 / 0.00 ms` | **`3.63 / 9.65 ms`** | `0.00 / 0.00 ms` |
| 每帧 Draws / RenderPasses（p50） | **`2,040`** / `86` | `364` / **`366`** | `188` / `74` |
| `prof_now` 活跃 GPU / 切分续传占比 | `12,974 µs` / **`35` 续传 `6,813 µs`（`52.5%`）** | `14,375 µs` / **`324` 续传 `10,831 µs`（`75.3%`）** | `12,523 µs` / `8` 续传 `3,836 µs`（`30.6%`） |
| `mprotect` 耗时 / 写保护缺页（30 s） | `267.1 ms` / `13,916` | `111.9 ms` / `1,570` | **`1,220.9 ms`** / **`17,760`** |
| `TOTAL PSS` / `Graphics` / `GL mtrack` | `3,217 MB` / `1,374 MB` / `52.1 MB` | `1,281 MB` / `548 MB` / `52.1 MB` | `1,530 MB` / `538 MB` / `52.1 MB` |
| `DM_VK_MEMREPORT` 存活 / `image memory` | `1,290.6 MB`（`28,929` 对象）/ **`966 MB`**（`2,059` 张） | `483.3 MB`（`9,653` 对象）/ `235 MB`（`338` 张） | `511.0 MB`（`3,913` 对象）/ `272 MB`（`171` 张） |
| 累计新建 PSO / 编译耗时 / 驱动 Scratch | `206` 条（`2,569 ms`）/ `0 B` | `286` 条（`2,187 ms`）/ `0 B` | `145` 条（`3,630 ms`）/ `0 B` |
| 电池均值电流 / `P_total`（`P_batt+P_usb`） | `657.8 mA` / **`5.25 W`**（`2.91 + 2.34 W`） | `436.1 mA` / **`4.26 W`**（`1.93 + 2.33 W`） | `43.1 mA` / `2.40 W`（`0.19 + 2.21 W`） |
| 窗口 `SKIN` / `SOC` 温度区间 | `34.1–34.8 °C` / `54.3–59.4 °C` | `35.1–35.3 °C` / `50.8–54.5 °C` | `33.8–33.9 °C` / `42.8–49.0 °C` |
| `[RED]` 报错次数 | **`0`** | `2`（含 `op 59 is not replayed`） | **`643` 行**（累计 `>630,000` 次 `nvn_piece_record_bad`） |

> **说明**：三款游戏中 `DM_VK_PIPE_STATS` 均证实 Mali-G1-Ultra 驱动着色器 **Scratch Memory 为 `0 B`**，排除着色器寄存器溢出导致的高延迟问题。

---

## 3. 分游戏深度剖析（Trace 证据链）

### 3.1 《歧路旅人 2》（UE 4.27 · 雷剑将战场）：主瓶颈在 `NVN queue replay` 单线程 CPU

#### 3.1.1 Perfetto 线程 CPU / 等待 / 核簇分布（窗口 `18.13 s`，总活跃 `2.36` 核）

集群实测均频：`cpu0–3` **`1,216 MHz`**、`cpu4–6` **`1,594 MHz`**（最高 `2,700`）、`cpu7` **`1,919 MHz`**（最高 `2,900`）。

| 线程 | 角色 | CPU 耗时（占窗口） | `cpu0–3` / `cpu4–6` / `cpu7` | Runnable 等待 | Sleeping | 上下文切换 |
|---|---|---:|---:|---:|---:|---:|
| `NVN queue replay` (`21672`) | Vulkan 回放 | **`11,884.8 ms` (`65.6%`)** | `0.0% / 57.8% / 42.2%` | `744.2 ms` | `5,492.5 ms` | `25,898` |
| `0x1002 GameThread` (`21594`) | UE4 游戏逻辑 | `6,533.3 ms` (`36.0%`) | `85.5% / 13.4% / 1.1%` | `1,959.2 ms` | `9,631.6 ms` | `17,494` |
| `0x1019 RenderThread` (`21749`) | UE4 渲染提交 | `5,462.1 ms` (`30.1%`) | `76.1% / 21.6% / 2.4%` | `2,299.6 ms` | `10,357.0 ms` | `28,846` |
| `0x1018 RHIThread` (`21671`) | UE4 RHI | `3,933.5 ms` (`21.7%`) | `79.7% / 17.1% / 3.2%` | `1,794.0 ms` | `12,392.7 ms` | `16,529` |
| `vk-done` (`21673`) | Vulkan 完成回收 | `3,225.9 ms` (`17.8%`) | `84.6% / 14.1% / 1.3%` | **`3,284.0 ms`** | `11,615.2 ms` | **`30,922`** |
| `mali-event-hand` (`21545`) | Mali 驱动事件 | `1,544.1 ms` (`8.5%`) | `0.0% / 16.9% / 83.1%` | `1,056.6 ms` | `15,526.0 ms` | **`67,178`** |
| `TaskGraph` ×3 (`21631/33/34`) | UE4 并行任务 | `4,401.6 ms` 合计 | `97.4% / 2.5% / 0.1%` | `4,708.7 ms` | — | `25,477` |

#### 3.1.2 `simpleperf` DWARF 调用栈热点（`8,136` 采样，0 丢帧；`NVN queue replay` 占全进程周期 **`43.87%`**）

| `NVN queue replay` 热点函数 | Children 占比 | Self 占比 | 代码定位与根因 |
|---|---:|---:|---|
| `stage_set` | **`35.34%`** | `4.15%` | 每帧写入 **`3,272` 个描述符集**（1,153 万次累计调用，100% 重写全布局） |
| `libGLES_mali.so`（合计） | **`33.99%`** | — | Mali Vulkan 驱动录制与提交开销（含 `QueueSubmit` `6.60%`、描述符/绘制录制） |
| `gc_get` + `bind_vbufs` | **`19.47%`** | `1.89%` | 几何体缓存查表（`10.18%`）与逐 draw 顶点缓冲绑定（`9.29%`） |
| `draw_view`（含 `nvn_hm_get`） | **`10.11%`** | `5.88%` | 纹理/视图哈希表查表（`nvn_hm_get` 总占 `7.10%`） |
| **`tbuf_view`** | **`10.00%`** | `0.28%` | `dm/android/gfx_vk_draw.inc:3031-3052` **每次 draw 现查 `vkGetPhysicalDeviceFormatProperties` + `ar_alloc`/`memcpy` + `vkCreateBufferView`**，再由 `vk-done` 逐个 `vkDestroyBufferView`（导致 `vk-done` 花费 `13.21%` 在 `je_free`、`61.41%` 在 Mali 回收！） |
| `ucopy`（`__memmove_aarch64_simd`） | **`9.44%`** | `1.71%` | UBO 环形区拷贝（`__memmove` 线程总计 `10.83%`） |
| `chunk_submit` / `QueueSubmit` | **`8.22%`** | `0.06%` | `MID_DRAWS=64` 导致每帧约 **`~32` 次 `vkQueueSubmit`**（`155,507` 个命令缓冲，引发 `mali-event-hand` `67,178` 次/18 s 上下文切换） |
| `rp_start` + `rp_end` | `6.37%` | `0.14%` | 86 个通道（其中 35 个为 `MID_DRAWS=64` 硬切分续传） |

#### 3.1.3 `prof_now` Mali GPU 通道拆解与隐性浪费（Frame 5942，`93` 条记录，`12,974 µs` 活跃 / `16,712 µs` 首尾跨度）

- **4 个 UE4 主通道被 `MID_DRAWS=64` 切成 36 片**：`#38` GBuffer（`896×504`，6 色附件 + 深度，499 draws → **8 片 `2,698 µs`**）、`#17` BasePass（552 draws → **9 片 `1,523 µs`**）、`#4` PrePass（499 draws → **11 片 `1,431 µs`**）、`#29` ShadowMap（`800×800`，326 draws → **8 片 `978 µs`**）。**35 个切分续传通道合计 `6,813 µs`，占整帧 GPU 活跃时间 `52.5%`！**
- **216 万次无消费精准遮挡查询**：累计发起 `2,165,068` 次 `precise` 遮挡查询、`1,750,421` 次 `samples-passed` 写回、`2,528,663` 次宿主重置，其中 **被 `render_cond` 读取的次数为 `0`**！A/B 探针 `DM_VK_OCCLUSION=0` 实测立省 **`-19.1%` GPU 活跃时间**（`12,974 → 10,496 µs`）。
- **结论**：《歧路旅人 2》是**典型高 draw-call CPU 回放受限**（`sync_wait = 0.00 ms`，1080p Docked 下 Mali GPU 仍稳在 `12.04 ms`），优化优先级为：`stage_set`（`VK_KHR_push_descriptor`）+ `tbuf_view` 缓存 + `DM_VK_RECORDER=1` 并行录制 + `dynamic_rendering` 减切分。

---

### 3.2 《宝可梦 剑》（Game Freak 3D + YEBIS · 化朗镇民居）：单一 Bug 引发的 GPU + CPU 双重雪崩

#### 3.2.1 实锤根因：`OP_LINE_WIDTH`（op 59）缺失 `draw_state_is()` 导致每帧 324 次冗余 TBDR 瓦片回写

引擎运行日志直接捕获 `[dm] [RED] [vk] command op 59 is not replayed on Vulkan: skipped`。源码核验确认：
- `dm/gfx/nvn/nvn_mtl.m:22947-22950, 23264` 将 `OP_LINE_WIDTH`（59）、`OP_DEPTH_BOUNDS`（64）、`OP_PATCH_SIZE`（58）、`OP_VP_SWIZZLE`（46）均作为通道内状态处理，**绝不结束渲染通道**；
- 而 Android Vulkan 端 `dm/android/gfx_vk_draw.inc:1241-1249` 的 `draw_state_is()` **漏掉了上述 4 个 op（及 `OP_BEGIN`）**，导致 `dm/android/gfx_vk.c:2667` 在《宝可梦 剑》几乎每一次 draw 前执行 `rp_end()`！
- 加之 `dm/android/gfx_vk_draw.inc:1467-1478` 所有 RenderPass 硬编码 `LOAD_OP_LOAD + STORE_OP_STORE + VK_IMAGE_LAYOUT_GENERAL` 及两条 `ALL_COMMANDS ↔ ALL_GRAPHICS` 全管线外部子通道依赖，每一次虚假切分都在 Mali-G1-Ultra TBDR 架构上强制把整张颜色+深度瓦片刷回 DRAM 再重新加载！

**双证据量化代价（同一帧 `prof_now` + DWARF `simpleperf`）**：

- **GPU 侧（`prof_now` Frame 2552）**：`364` 个 draw 被打碎成 **`366` 个 RenderPass**，其中 **`324` 个同帧缓冲续传片耗时 `10,831 µs / 14,375 µs`（占整帧 GPU 时间的 `75.3%`!!）**：
  - `#159`（`1280×720`）：113 draws → **113 片**（`4,161 µs`）
  - `#49`（`1280×720`）：109 draws → **110 片**（`3,104 µs`）
  - `#272`（`1280×720`）：59 draws → **59 片**（`2,717 µs`）
  - `#4` 阴影（`1024×1024`）：44 draws → **45 片**（`1,067 µs`）
  - 叠加 `sync_wait p50 = 3.63 ms / p95 = 9.65 ms`，CPU 频繁等待 Mali GPU 排空；切到 1080p Docked 后像素量 `2.25×`，`GPU p50` 飙升至 **`18.00 ms`**、电池电流翻倍至 **`901.1 mA`（`6.29 W`）**。
- **CPU 侧（`simpleperf` DWARF，`6,212` 采样；`NVN queue replay` 占全进程周期 `44.27%`）**：
  - **`rp_start`（`18.05%`）+ `rp_end`（`12.14%`）= `30.19%`** 的整个回放线程 CPU 全部耗在无意义的 RenderPass 开关上！
  - `libGLES_mali.so` 合计占回放线程 **`53.60%`**，`gpudIsEnabled`（MediaTek/Mali 每 Vulkan 调用钩子）因 732 次/帧 `Begin/EndRenderPass` 被放大至 **`5.34%`**；
  - 其余主要热点：`stage_set` `18.12%`（`687` 描述符集/帧）、`ucopy` `6.65%`、`nvn_hm_get` `6.14%`、`bf_pipeline` `4.43%`、`gc_get + bind_vbufs` `6.60%`、`chunk_submit` `3.12%`。

#### 3.2.2 隐藏调度 Bug：ADPF 会话漏掉 `NVN queue replay` 线程

Perfetto 揭示《宝可梦 剑》窗口内（`22.80 s`）`NVN queue replay`（`tid=23762`）耗 CPU `12,213.2 ms`（`53.6%` 忙），却有 **`22.8%` 落在小/中核 `cpu0–3`（均频 `995 MHz`）**、`75.5%` 落在 `cpu4–6`（均频仅 **`1,129 MHz`**），超大核 `cpu7` 仅占 **`1.7%`**。查日志发现：
```text
[dm] [hint] performance hint session made for threads 23739, 23763: target 16.667 ms
```
`23739` 是 guest `main thr`，`23763` 是 `vk-done`，**占用 44.3% 周期的 `NVN queue replay`（`23762`）全程未被纳入 ADPF 会话！** 原因位于 `dm/android/gfx_vk.c:2493-2517` 与 `dm/android/plat_android.c:247-249`：《宝可梦 剑》每帧仅 1 次 `mtl_sub_begin`，异步回放偶尔跨过 present 边界导致单帧 `g_hint_tid` 抖动，反复将 `g_hint_same` 清零、永远无法满足 `HINT_STABLE` 连续帧门限来重建会话。

---

### 3.3 《宝可梦传说 Z-A》（Trinity + Switch 2 Edition `.nup`）：TBI `0xb4` 截断 Bug + 调度饥饿 + 零绘制 Clear 通道

#### 3.3.1 P0 正确性/性能双重 Bug：`ctl_e()` ARM64 Scudo TBI 顶字节溢出（精准定位到比特位）

在 `dm/gfx/nvn/nvn_obj.h:138` 中：
```c
static inline uint64_t ctl_e(unsigned kind, const void *addr, uint64_t len) {
    return (uint64_t)kind << 62 | (len >> 3) << 44 | (uint64_t)(uintptr_t)addr >> 3;
}
```
该编码假定 `addr < 2^47` 且**未对 `addr` 的高 17 位做掩码**。在 Android 11+ ARM64 Scudo 堆（`PRIVATE_FLAG_ALLOW_NATIVE_HEAP_POINTER_TAGGING`）下，`hostseg_take()` 返回的堆指针携带顶字节 TBI 标签 **`0xb4`**（如 `0xb40000726e997400`）：
- 右移 3 位后，`0xb4 << 53` 变成 `0x16800 << 44`，直接按位或污染 `bits 60..44` 的 `len >> 3` 字段！
- 导致每个 piece 的长度被恒定多加 **`0xb4000 = 737,280` 字节**，与实测日志逐字节吻合：
  - `738,752 - 1,472 = 737,280`（`0xb4000`）
  - `738,824 - 1,544 = 737,280`（`0xb4000`）
  - `738,968 - 1,688 = 737,280`（`0xb4000`）
- 后果：110 秒内触发 **`>630,000` 次 `nvn_piece_record_bad`**（`dm/gfx/nvn/hle_nvn.c:1589`），`simpleperf` 证实 `0x1012 RenderWorker` 有 **`33.55%`** 周期耗在 `nvn_queue_submit`（自身遍历 `14.53%` + `cap_rec_fields` `11.90%` + `nq_snapshot_object` `11.56%`），并在序幕 3D 场景（412–597 draws/帧）使帧时飙至 `47.2–49.0 ms`（`NVN submit+present 44.1 ms`、`sub_cpu 22.6 ms`）且跳弃命令片引发画面黑屏。
- **单行根治方案（留待 E2 P0 落地）**：`((uint64_t)(uintptr_t)addr & ((UINT64_C(1) << 47) - 1)) >> 3`（同步检查 `ctl_handle_ok`）。

#### 3.3.2 其余三项实测热点（3D 捏脸 `e1_za_3d_base`，`1920×1080`，`48.41 fps`）

1. **Guest 多线程集体锁死小核低频**：Perfetto（`27.36 s`）显示 `0x1001 main thr`（`5,844 ms`，99.6% 在 `cpu0–3`）、`0x1012 RenderWo`（`5,601 ms`，97.5% 在 `cpu0–3`）、`0x100f JobThrea`（`5,115 ms`，99.5% 在 `cpu0–3`）以及另 3 个 worker 全部挤在均频仅 **`771 MHz`** 的 `cpu0–3`，各自承受 **`3.6–4.4 s`** Runnable 排队等待！整机仅耗 **`2.40 W`**（`SKIN 33.8 °C`），ADPF 会话 `{26048, 26114, 26115}` 反而把 `main thr`（`25990`）踢出。
2. **零绘制 Clear-Only RenderPass 开销显著**：`simpleperf` 显示 `NVN queue replay`（占全进程 `30.65%`）中 `rp_start`（`13.27%`）+ `rp_end`（`8.33%`）= `21.60%`、`stage_set` `16.86%`、**`clear_color_pass`（`9.53%`）+ `clear_ds_pass`（`2.40%`）= `11.93%`**、`tf_capture` `8.83%`；`prof_now` 显示单帧有 7 个 `draws = 0` 的纯清屏 RenderPass（含 4 个 `32×32` 8-MRT/3D 体积清屏耗时 `1,297 µs`，外加 `960×540` 与两个 `1024×1024` 合计 **`1,814 µs`**），切到 `VK_KHR_dynamic_rendering` + `LOAD_OP_CLEAR` 可直接合并消除。
3. **写保护缺页与 `mprotect`**：30 秒内发生 **`17,760` 次写保护缺页**、`mprotect` 累计 **`1,220.93 ms`**（均值 `0.83 ms/帧`），日志显示 `9,118` 次属于「贴图同页旁路写入（未触发重传）」，是后续内存页粒度优化的重点线索。

---

## 4. 受控单变量 A/B 探针矩阵（10 组实机对照）

每组仅改变 **1 个环境变量**，沿用完全相同的存档、按键路由与设备规程；同步列出窗口 `SKIN` 温度与均频以剥离温控干扰。

| 组别 | 单一变量 | FPS | 帧时 p50 / p95 | GPU p50 | `sub_cpu` p50 | `sync_wait` p50 | Passes / Draws | `P_total`（`batt_mA`） | `SKIN °C` | 核心结论与对 E2/E3 的决策意义 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| **OT2 基线** | 默认（`MID=64`） | `53.06` | `18.64 / 27.68` | `12.38` | `11.49` | `0.00` | `86 / 2,040` | `5.25 W` (`658`) | `34.1–34.8` | 720p 手持基线（`prof_now 12,974 µs`） |
| **OT2 A/B-1** | `DM_VK_MID_DRAWS=512` | `51.86` | `19.32 / 26.78` | `13.14` | `13.39` | `0.00` | **`60`** `/ 2,040` | **`4.59 W`** (`509`) | `34.6–35.2` | `prof_now` 活跃 GPU **降 `-13.2%`**（`11,257 µs`）、切分续传 `35→9`、整机功耗 **降 `-0.66 W` (`-12.6%`)**、命令缓冲减半；但单独推迟首次提交降低 CPU/GPU 重叠，**必须配合 `dynamic_rendering` 与 `recorder` 使用中等阈值（192–256）** |
| **OT2 A/B-2** | `DM_VK_SET_REUSE=1` | `51.69` | `19.29 / 27.74` | `12.00` | **`12.24`** (`+0.75`) | `0.00` | `86 / 2,040` | `5.08 W` (`620`) | `35.6–36.4` | 尽管 **56.2%** 描述符集成功复用（`3,272→1,437` 写入/帧），软件哈希查表 + 动态 UBO 抵消净收益使 `sub_cpu` 反升 `+0.75 ms` → **直接证实应跳过软复用，直上 `VK_KHR_push_descriptor`** |
| **OT2 A/B-3** | `DM_VK_RECORDER=1` | **`54.28`** | **`18.24`** `/ 28.01` | `12.80` | **`10.94`** | `0.00` | `86 / 2,040` | `5.77 W` (`779`) | `37.0–37.6` | 在更热机身（`LIGHT` 边界、大核低 `74 MHz`）下仍逆势提速，ADPF 上报帧工作均值从 `18.71 → 15.80 ms`（**`-15.6%`**），超 16.67 ms 帧数 `191→146`；代价 `+0.52 W`（`vk-record` 占 52% 单大核） → **证实高 draw 游戏应纳入 `DM_VK_RECORDER=1` allowlist** |
| **OT2 A/B-4** | `DM_VK_OCCLUSION=0` | `50.40` | `19.69 / 28.89` | **`11.37`** (`-8.2%`) | `12.56` | `0.00` | `89 / 2,055` | **`4.70 W`** (`538`) | `37.4–37.9` | `prof_now` 活跃 GPU 骤降 **`-19.1%`**（`12,974 → 10,496 µs`）、功耗降 `-0.55 W`；FPS 受 CPU 与热降频制约未涨 → **E2 应实现未消费遮挡查询自动跳过（`DM_VK_OCCLUSION=auto`）** |
| **OT2 A/B-5** | `DM_FPS_TARGET=30` | `28.87` | `34.52 / 56.53` | `25.50` | `22.72` | `0.00` | `86 / 2,039` | **`3.09 W`** (`189`) | `37.9–38.0` | 整机功耗直降 **`-41.1%`**（`-2.16 W`）；MT6993 响应 33.3 ms ADPF 目标主动压低 CPU/GPU 频点，使同 draw 耗时翻倍（证实 DVFS 高度响应 ADPF 目标） |
| **OT2 A/B-6** | `DM_VK_PIN=0x80` | `52.11` | `19.17 /` **`25.52`** | `12.10` | `11.98` | `0.00` | `86 / 2,039` | `5.22 W` (`655`) | `38.3–39.2` | 虽 `sched_setaffinity(0x80)` 返回成功，Perfetto 证实回放线程仍有 **`52.9%`** 被系统 `fpsgo`/PowerHAL 迁回 `cpu4–6`（p95 微降） → **不依赖 CPU 亲和绑核** |
| **OT2 A/B-7** | `DM_VK_UCLAMP_MIN=800` | `52.05` | `19.03 / 28.17` | `12.11` | `12.13` | `0.00` | `86 / 2,039` | `5.15 W` (`642`) | `39.0–39.6` | 内核直接拒绝 `sched_setattr`（**`Operation not permitted`**） → **非 root 安卓不可用 `uclamp`，E3 专攻 ADPF 修复** |
| **OT2 A/B-8** | `DM_OPMODE=1`（Docked） | `49.03` | `20.21 / 29.20` | **`12.04`** | `13.12` | `0.00` | `86 / 1,973` | **`6.77 W`** (`771`) | `40.2–41.1` | 渲染分辨率升至 `1152×648`（`1.65×` 像素），Mali GPU 通过拉升频点维持 `12.04 ms`（`prof_now 12,458 µs`），代价功耗飙升 **`+1.52 W`**、`SKIN` 破 `41 °C`、`image memory` 仅 `+39 MB`（`966→1,005 MB`，反推 OT2 `966 MB` 中 **>900 MB 为场景采样纹理**） |
| **剑 基线** | 默认（720p） | `52.49` | `17.85 / 28.79` | `15.36` | `10.41` | `3.63` | `366 / 364` | `4.26 W` (`436`) | `35.1–35.2` | GPU + CPU 双受限于 op-59 引发的 324 次通道切分 |
| **剑 A/B-9** | `DM_VK_RECORDER=1` | `51.64` | `18.46 / 29.43` | `15.36` | **`7.88`** (`-24.3%`) | `3.58` | `366 / 364` | `4.30 W` (`460`) | `36.6–37.0` | 回放 CPU 降 **`-24.3%`**、上报帧工作降 `16.83→14.71 ms`，但因 Mali GPU 卡死在 `15.36 ms`（`sync_wait 3.58 ms`）FPS 零收益 → **证实在修复 op-59 前不应为 GPU 受限游戏默认开 `RECORDER`** |
| **剑 A/B-10** | `DM_OPMODE=1`（Docked） | `49.29` | `18.96 / 28.72` | **`18.00`** (`+2.64`) | `10.62` | **`5.59`** | `352 / 351` | **`6.29 W`** (`901`) | `38.6–38.9` | `1920×1080`（`2.25×` 像素）下 324 次 TBDR 切分耗时增至 `11,575 µs`，GPU 破 16.67 ms 线、`image memory` `+163 MB`（`235→398 MB`）、整机功耗暴涨 **`+2.03 W`**、电池电流翻倍 |

---

## 5. 5 分钟持续温控与功耗稳态跑测（`e1_soak_ot2_5min`）

在《歧路旅人 2》雷剑将战场连续运行 300 秒（热身 108 秒后统计 **`14,527` 帧**，`0 [RED]`），以 1 Hz 采样电池、USB VBUS 与温控 HAL：

| 分钟段 | 帧数 | FPS | 帧时 p50 / p95 | GPU p50 | `sub_cpu` p50 | `P_total`（`P_batt + P_usb`） | `SKIN °C` | `BATTERY °C` | `SOC °C` | Thermal Status |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| M1 (`0–60 s`) | `2,865` | `47.77` | `20.68 / 29.73 ms` | `11.75 ms` | `13.42 ms` | `4.83 W` (`1.06 + 3.77`) | `39.35–40.54` | `36.7–36.8` | `58.4–64.3` | `1` (LIGHT) |
| M2 (`60–120 s`) | `2,922` | `48.71` | `20.16 / 29.79 ms` | `11.95 ms` | `13.03 ms` | `4.74 W` (`1.13 + 3.61`) | `40.46–41.22` | `36.8–37.1` | `59.1–66.6` | `1` |
| M3 (`120–180 s`) | `2,854` | `47.61` | `20.50 / 31.22 ms` | `11.85 ms` | `13.30 ms` | `5.00 W` (`0.83 + 4.16`) | `41.02–41.50` | `37.1–37.3` | `59.2–68.0` | `1` |
| M4 (`180–240 s`) | `2,923` | `48.73` | `20.11 / 30.08 ms` | `11.82 ms` | `12.93 ms` | `5.34 W` (`1.18 + 4.16`) | `41.38–41.87` | `37.3–37.6` | `60.7–68.3` | `1` |
| M5 (`240–300 s`) | `2,962` | `49.40` | `20.00 / 29.10 ms` | `11.90 ms` | `13.03 ms` | `5.28 W` (`1.13 + 4.15`) | `41.85–42.25` | `37.6–37.9` | `61.3–68.0` | `1` |
| **5 分钟全段** | **`14,527`** | **`48.43`** | **`20.29 / 30.08 ms`** | **`11.85 ms`** | **`13.14 ms`** | **`5.04 W` (`1.07 + 3.97`)** | **`39.35→42.25` (`+2.90 °C`)** | **`36.7→37.9` (`+1.2 °C`)** | **`58.4→68.3`** | **`1`（未破 `47 °C`）** |

- **稳态漂移与内存稳定性**：机身跨过 `40 °C` 后，帧率稳定在 `48.43 fps`（较冷机 `53.06 fps` 下降 `-8.7%`，差额 `+1.65 ms` 与 `sub_cpu` 增量 `11.49 → 13.14 ms` 精确相等；Mali GPU 维持 `11.85 ms` 无退化）；连续 `20,489` 帧后 `TOTAL PSS` 为 `3,200 MB`（冷机 `3,217 MB`），**零内存泄漏**。

---

## 6. 锁定的 E2 / E3 优化优先级与量化验收阈值（回填 `feature_list.json`）

### 6.1 Phase E2（Vulkan 回放优化）执行排序

| 优先级 | 优化项（每项均配独立开关 + 驱动黑名单自动回退） | 对应 E1 实测证据 | 预期收益 |
|---|---|---|---|
| **P0.1** | 补齐 `draw_state_is()` / `draw_state_op()` 对 `OP_LINE_WIDTH`（调用 `vkCmdSetLineWidth`，Mali `wideLines=1`）、`OP_DEPTH_BOUNDS`、`OP_PATCH_SIZE`、`OP_VP_SWIZZLE`、`OP_BEGIN` 的通道内处理（开关 `DM_VK_STATE_NO_BREAK=0`） | 剑每帧 324 次虚假通道切分消耗 `75.3%` GPU（`10.83 ms`）与 `30.2%` 回放 CPU | 剑通道数 `366 → ≤ 50`，GPU 降 `≥ 35%`、CPU 降 `≥ 30%`，消除 op-59 `[RED]` |
| **P0.2** | 修复 `dm/gfx/nvn/nvn_obj.h:138` `ctl_e()` ARM64 TBI 指针高 17 位掩码（`((uintptr_t)addr & ((1ULL << 47) - 1)) >> 3`） | Z-A 因 `0xb4` 顶字节泄露触发 `>630,000` 次 `nvn_piece_record_bad` 与序幕丢件 | Z-A `nvn_piece_record_bad` 归 `0`，解锁完整 3D 场景渲染并消除 `RenderWorker` `33.6%` 提交瓶颈 |
| **P1.1** | `tbuf_view()` 格式能力缓存 + 按 `(addr, size, fmt, dirty_gen)` 复用 `VkBufferView`（开关 `DM_VK_TBUF_CACHE=0`） | OT2 `tbuf_view` 占回放 CPU `10.00%`，并引发 `vk-done` `13.21%` `je_free` 与 Mali 销毁抖动 | OT2 回放 CPU 降 `~8–10%`，显著压低 `vk-done` 抢占与切换 |
| **P1.2** | `VK_KHR_dynamic_rendering` + `VK_EXT_dynamic_rendering_unused_attachments` 替代 `vkCreateRenderPass`，实现 `LOAD_OP_CLEAR`/`DONT_CARE` 与 `STORE_OP_DONT_CARE` 剪枝、细粒度管线屏障（移除 `ALL_COMMANDS` 全屏障）并调优 `MID_DRAWS`（192–256）（开关 `DM_VK_DYNAMIC_RENDERING=0`） | OT2 35 片切分占 `52.5%` GPU、Z-A 7 个空清屏通道耗 `1.8 ms` GPU 与 `11.9%` CPU | 降低 TBDR 带宽与 GPU 活跃时间 `15–30%`，消除 Z-A 空清屏通道 |
| **P1.3** | 未消费精准遮挡查询自动跳过/降级（`DM_VK_OCCLUSION=auto`，当 `render_cond` 零读取时关闭 `precise` 写回） | OT2 216 万次未读遮挡查询消耗 `19.1%` Mali GPU 活跃时间与 `0.55 W` | OT2 等 UE4 作品省 `~15–19%` GPU 耗时与 `~0.5 W` 功耗 |
| **P2.1** | 热路径采用 `VK_KHR_push_descriptor`（`vkCmdPushDescriptorSetKHR`，Mali-G1-Ultra 原生支持；开关 `DM_VK_PUSH_DESC=0`） | OT2 `stage_set` 占 `35.34%`（`3,272` 套/帧），且 `DM_VK_SET_REUSE=1` 实测反慢 `+0.75 ms` | 直砍 OT2 头号热点 `stage_set`，目标回收 `15–22%` 回放 CPU |
| **P2.2** | `DM_VK_RECORDER=1` 按游戏特征 allowlist 默认开启（高 draw CPU 受限作品如 OT2；GPU 受限作品待 P0/P1 后按实测准入） | OT2 开启后上报帧工作降 `-15.6%`；剑在未修 op-59 前 FPS 零收益 | OT2 结合 P1/P2.1 后稳冲 `60 fps` 档位 |
| **P3.1** | `VK_EXT_extended_dynamic_state{,2,3}`（`DM_VK_EDS=0`）+ `VK_EXT_graphics_pipeline_library`（`DM_VK_GPL=0`） | 三款游戏首启管线编译仍需 `2.19–3.63 s`（Spike 剑 `8.42 s`） | 减少动态状态引起的 PSO 变体与首次遇绘卡顿 |

### 6.2 Phase E3（移动端降耗与调度）执行排序

1. **E3.1 · Vulkan BC1–3→ASTC 4×4 计算着色器转码 + BC1→ETC2 RGB8 评估**：直接复用本仓 MIT `dm/gfx/tex/bc2astc_core.h` 与 `nvn_texkey` alpha 敏感回退规则，接入 Android `gfx_vk.c`（`DM_VK_BC_MODE=astc|decode`）。OT2 `966 MB` `image memory` 中 >900 MB 为采样纹理（Docked 仅增 `39 MB` 渲染目标），收益空间极大。
2. **E3.2 · ADPF 会话线程集合修复与热余量预测**：修复 `hint_frame()` 在单提交异步抖动下漏加 `NVN queue replay`（剑）以及踢出 guest 主渲染/主线程（OT2/Z-A）的缺陷，并接入 `AThermal_getThermalHeadroom` 提前平滑调频（不再押注已证伪的 `DM_VK_UCLAMP_MIN`/`DM_VK_PIN`）。
3. **E3.3 · 桌面启动器 Turnip 驱动导入 UI**：仅验收启动器 UI 与包结构金样单测（标注「待 Adreno 真机补测」）。

### 6.3 锁定的量化验收阈值（GE2 & GE3）

- **GE2（OPPO Find X10，同场景与 `e1_profile.py` 规程）**：
  - **《歧路旅人 2》（雷剑将战场 720p）**：`sub_cpu p50` 较 E1 基线（冷 `11.49 ms` / 热稳态 `13.14 ms`）下降 **≥ 25%**（冷 ≤ `8.6 ms` / 热 ≤ `9.8 ms`）；`frame p50` ≤ **`17.0 ms`（≥ `58.5 fps`）**、`frame p95` ≤ **`22.0 ms`**，`0 [RED]`；
  - **《宝可梦 剑》（化朗镇民居 3D 室内 720p / 1080p）**：每帧 RenderPass 从 `366` 降至 **≤ `50`**；`GPU p50` 较基线（`15.36 ms` / `18.00 ms`）下降 **≥ 35%**（720p ≤ `10.0 ms` / 1080p ≤ `12.0 ms`）；`sub_cpu p50` 较 `10.41 ms` 下降 **≥ 30%**（≤ `7.3 ms`）；720p 稳锁 **≥ `59.0 fps`**，`0 [RED]`；
  - **《宝可梦传说 Z-A》（3D 捏脸与序幕）**：`nvn_piece_record_bad` 降至 **`0`**、3D 序幕正确出画；3D 捏脸 `frame p50` ≤ **`17.0 ms`**；
  - 每一项优化提供独立关闭开关且支持按驱动版本自动禁用；Find X10 与 RTX 4060（上线复测）截图零视觉回归。
- **GE3（OPPO Find X10，第 4 节 15 分钟 × 3 次中位数 + 无线 ADB 纯电池或 `P_total` 双口校准口径）**：
  - **显存**：`DM_VK_MEMREPORT` / `image memory` 中被转码 BC1–3 纹理部分显存下降 **≥ 70%**；
  - **画质**：转码贴图相对 `bcdec` 参考解码 **PSNR ≥ 38 dB**，低于阈值自动回退；
  - **功耗与温升**：同场景较基线平均整机功耗 `P_total`（或纯电池放电电流）下降 **≥ 10%**（目标 OT2 720p ≤ `4.6 W`、剑 720p ≤ `3.8 W`）**或** 15 分钟 `SKIN`/`BATTERY` 温升下降 **≥ 1.5 °C**，且帧率 p50 不低于基线；
  - **Turnip**：仅验收桌面启动器 UI 与包结构金样单测（待 Adreno 真机补测）。

---

## 7. 原始证据索引（本机数据目录，不提交入库）

目录：`~/Library/Application Support/Karto/profiling/phase-e1/`

| 目录名 | 内容摘要 |
|---|---|
| `e1_ot2_battlefield_base/` | OT2 雷剑将战场标准基线（Perfetto + simpleperf DWARF + `prof_now` + `MEMREPORT` + `PIPE_STATS` + 1 Hz 功耗温度 + 截图） |
| `e1_sword_postwick_60_base/` | 宝可梦 剑 化朗镇民居 3D 室内标准基线（全套同上，含 `op 59` 324 次切分铁证） |
| `e1_za_3d_base/` | 宝可梦传说 Z-A 3D 捏脸标准基线（全套同上，含 TBI `0xb4` 630k+ 故障与 `RenderWorker` DWARF 证据） |
| `e1_ab_ot2_{mid512,setreuse,recorder,occl0,30fps,pin_cpu7,uclamp800,docked}/` | OT2 8 组受控单变量 A/B 对照全套日志、Perfetto 与 `prof_now` |
| `e1_ab_sword_{recorder,docked}/` | 宝可梦 剑 2 组受控单变量 A/B 对照全套日志、Perfetto 与 `prof_now` |
| `e1_soak_ot2_5min/` | OT2 5 分钟持续温控与功耗稳态跑测（`14,527` 帧 + 257 条 1 Hz 遥测） |
| `scene_prep/` | 场景路线标定与 Z-A 序幕 412–597 draws 重载段日志 |
