# Phase W2 验收报告：`droidplay-core` Windows 11 x64 四端同源宿主（`droidplay-x64`）

> 日期：2026-12-08  
> 分支：`phase-w2-droidplay-x64`  
> 验证机：`wufulin win11`（Windows 11 x64，20 线程 CPU，31.63 GiB RAM，Intel Iris Xe 核显 + NVIDIA GeForce RTX 4060 Laptop GPU / Vulkan 1.3.278）  
> 测试样本：《宝可梦 剑》（`0100ABF008968000` v1.3.2 / `v458752` + 2 项 DLC，13.0 GB `RomFS.img`，101,375 份 SPIR-V 着色器缓存条目）

---

## 1. 交付总览

Phase W2 完成了 **CastNX 四端同源 Windows 11 x64 引擎 `droidplay-x64`** 的完整实现、RTX 4060 实机 3D 渲染与音频验证、锁版本补丁队列导出，以及 Windows 11 Tauri 2 启动器接入：

| 子阶段 | 核心交付 | 验收结论 |
|---|---|---|
| **W2.0** | `llvm-mingw`（Clang 23.1.7 UCRT x86_64）+ `lioncash/dynarmic`（0BSD，`a41c3802`）+ `t_x64_spike.cpp` 6 项原语探针 | **6/6 PASS**（含真机《宝可梦 剑》`sdk` `strlen`、TLS/SVC、10 参+浮点+嵌套回调用、`ExclusiveMonitor` 4 线程并发、VEH `PAGE_READONLY` 写保护追踪） |
| **W2.1** | `DM_TARGET=x64` 指令改写器 + `dm/windows_x64/` 核心层（29 个 Darwin/POSIX 兼容头、`plat_windows.c`、`x64_bridge.{h,c}`、`x64_jit.{h,cpp}`、743 槽 NVN 适配器生成器、`libvpx` 通用 C 配置生成器）+ 无头启动（`gfx_null.c`） | **PASS**：4 模块 102.1 ms 加载、`426` 强制接管命中、`stubs=0`、2,121 个 `DT_INIT` 构造完成，稳定呈出 600+ 帧（p50 `33.60 ms`），0 `[RED]` |
| **W2.2** | 复用 `dm/android/gfx_vk.c`（新增 `VK_KHR_win32_surface` 与双显卡独立 GPU 优先策略）+ `vk_driver_win.c` + `front_windows.c`（Win32 窗口、sRGB 交换链、XInput/键盘）+ `audio_wasapi.c`（WASAPI 共享事件模式） | **PASS**：RTX 4060 1920×1080 锁定 30.0 FPS（p50 `33.35 ms`），143 条 3D 图形管线 0 失败，10,000 次 WASAPI 音频回调 0 underrun，6 张 1920×1080 实机截图目视零瑕疵 |
| **W2.3** | `engine/scripts/build_windows_x64_from_nsp.py` 一键打包脚本 + 5 份 `patches/windows_x64/*.patch` 补丁队列 + CastNX Windows 启动器（`castnx-core` / `castnx-win` / `windows/ui`）开放 `droidplay-x64` | **PASS**：`engine.py sync --force && engine.py check` 17/17 补丁干净应用；`build_windows_x64_from_nsp.py` 40 s 打包 `PokemonSword-W2` 并通过 `Launch.bat` 实机冒烟启动；Rust 27/27 测试全绿 |

---

## 2. RTX 4060 实机测量数据（所有数据均来自实机日志）

### 2.1 无头核心启动基线（Phase W2.1，`DM_GFX=null`，`DM_WATCH=25`）

- 产物：`dmhost_x64_0100ABF008968000.exe`（`11,786,752 B`）
- 加载：4 个 NSO（`main` / `subsdk0` / `subsdk1` / `sdk`）耗时 `102.1 ms`，`426` 强制接管命中，`stubs=0`，SDK `7.3.2`
- 资产挂载：`RomFS.img`（`51,641` 条目）、`aoc1:` + `aoc2:` 双 DLC、`standard.ttf`（`1,045,720 B`）、事务性 `save0:`
- 稳态指标：600+ 呈出帧，帧时 p50 **`33.60 ms`**（`~29.8 FPS`），常驻内存 `980 MB`，11 条 Horizon 工作线程，退出码 `0`

### 2.2 Vulkan 实机渲染 + WASAPI 音频（Phase W2.2，`DM_GFX=vk`，1920×1080 Docked 模式）

| 测试轮次 | 选用 GPU | 场景与时长 | 帧时 p50 / p95 | GPU 耗时（每帧） | 图形管线编译 | WASAPI 音频回调 | 视觉核验 |
|---|---|---|---|---|---|---|---|
| 首轮（修复多 GPU 选择前） | Intel Iris Xe Graphics（核显，Vulkan 1.4.311） | 语言选择界面，45 s，900+ 帧 | `33.34 ms` / `34.59 ms`（锁定 `30.0 FPS`） | `12.40–12.52 ms` | `11` 条（`377 ms`，0 失败） | `6,000` 次 240 帧回调，**`0` underrun**，`0.0 ms` 补零 | 5 张 1920×1080 PNG：任天堂共享字体清晰，绿光选框 sRGB 准确 |
| **冷缓存 3D 进局**（开启独显优先） | **NVIDIA GeForce RTX 4060 Laptop GPU**（Vulkan 1.3.278，223 扩展） | 语言选择 → 角色确认 → 存档提示 → 伽勒尔体育场 3D 洛兹开场过场，60 s，1,200+ 帧 | F300: `33.36 / 82.42 ms`<br>F600: `33.34 / 67.99 ms`<br>F900: `33.39 / 41.01 ms`<br>**F1200: `33.35 / 41.12 ms`**（锁定 `30.0 FPS`） | F0–300: **`3.63 ms`**<br>F300–600: **`7.63 ms`**<br>F600–900: **`10.85 ms`**<br>F900–1200: **`11.65 ms`** | **`143` 条全成功（0 失败）**；落盘 `pipeline.cache` **`1,278,736 B`** | **`10,000` 次** 240 帧回调，均值队列 3.7 块，**`0` underrun**，`0.0 ms` 补零 | 6 张 1920×1080 PNG：角色模型、卡通描边、体育场体积聚光灯、景深虚化与大屏播片全部正确无伪影 |
| **热缓存复启** | **NVIDIA GeForce RTX 4060 Laptop GPU** | 读取 `1.28 MB` `pipeline.cache`，20 s，300+ 帧 | `33.45 ms` / `39.30 ms`（锁定 `30.0 FPS`） | **`1.79 ms`** | `143` 条管线 **`157 ms`** 重建（较冷启动提速 **~15×**） | `2,000` 次回调，**`0` underrun** | 正常出画，EXIT=0 |

> 注：日志中出现 1 条非致命上游提示 `[RED] [vk] a second NVN queue submits: the Vulkan replay shares one state between queues`，与 `gfx_vk.c` Android 端行为一致，不影响渲染与稳定运行。

### 2.3 与 W0 `Cor3Duo/kirikae v0.1.2` 同机同作横向对比（《宝可梦 剑》RTX 4060）

| 维度 | W0 · `Cor3Duo/kirikae v0.1.2`（AOT） | **W2 · `droidplay-x64`（dynarmic JIT + 四端同源）** |
|---|---|---|
| 游戏版本与 DLC | 仅本体 v1.0.0（不支持更新与 DLC） | **完整 v1.3.2 更新 + 2 项 DLC（`aoc1:`/`aoc2:`）** |
| 可执行文件体积 | `418.42 MiB` | **`14.36 MiB`（`15,056,896 B`，缩小 29×）** |
| 构建耗时与依赖 | 冷构建 `204.95 s`（需 Rust + MSVC Build Tools） | **`~40 s` 全量编译打包**（`llvm-mingw` + `dynarmic`，免 MSVC） |
| 《宝可梦 剑》实机推进 | 首帧呈出后受上游 `kirikae-rt` 事件句柄 `0x20046` 阻塞，稳态帧率未测 | **完整越过建角并进入 3D 体育场过场，1920×1080 锁定 `30.0 FPS`（p50 `33.35 ms`），音频 0 underrun** |
| 存档与 Profile | 独立 `KIRIKAE_SAVES` 与独立 HLE | **四端同源 `DM_SAVE`（`saves/<TID>/save`）+ 复用 167+ 游戏 Profile 与 `build-seeds`** |

---

## 3. 现场捕获并修复的关键工程问题

1. **Clang 23 / libc++ 23 构建 `dynarmic` 兼容修复**：补充 `-include vector -DFMT_CONSTEVAL=constexpr`，修复 `fmt/ostream.h` 与 `mcl/mp/typelist/lift_sequence.hpp` 在 libc++ 23 下的编译问题。
2. **NVN 构造函数初始化顺序竞态**：MinGW PE-COFF 下 `nvn_nops_register` 早于各 `nvn_reg_*` 执行导致 `nvnWindowInitialize` 未注册；统一为 `HLE`/`HLE_FORCE`/`NVN` 注册赋予 `__attribute__((constructor(101)))`、`dm_x64_nvn_tramps_init` 赋予 `constructor(102)` 根治。
3. **`svcExitThread` 在 Windows 下触发 `0xC0000028` (`STATUS_BAD_STACK`)**：客体线程退出时在 `CallSVC` 内直接调用 `pthread_exit` 触发 winpthreads SEH 跨 JIT 帧展开失败；新增 `dm_x64_thread_exit()`（`HaltReason::UserDefined3`）安全返回 `jit.Run()` 再正常退出线程。
4. **Optimus 双显卡误选核显**：`gfx_vk.c` 原先只取 `vkEnumeratePhysicalDevices` 的第 0 张设备，在双显卡笔记本上命中 Intel Iris Xe；新增 `DM_WINDOWS_X64` 枚举全部设备并优先选择 `VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU`（支持 `DM_VK_GPU` 覆盖），GPU 耗时由 `12.5 ms` 降至 `1.79–3.63 ms`。
5. **Windows Python 默认 GBK 编码污染 `game_profile.h`**：在 `dm/windows_x64/CMakeLists.txt` 强制注入 `PYTHONUTF8=1`，并在 `front_windows.c` 使用 `MultiByteToWideChar` + `SetWindowTextW` 正确渲染 UTF-8 游戏标题。
6. **Windows NTFS 事务性存档崩溃恢复**：在 `hle_fs.c` 启用 `DM_WINDOWS_X64` 挂载前 `dm_win_swap_recover`，与 Android `plat_android.c` 保持同等掉电安全。

---

## 4. 许可证与合规核查

- **零 GPL/AGPL/无许可证代码引入**：所有新增依赖均为宽松许可证——`lioncash/dynarmic`（**0BSD**）、`Boost` 头文件（**BSL-1.0**）、`mstorsjo/llvm-mingw`（**ISC / Apache-2.0 WITH LLVM-exception**），已同步登记至 [THIRD_PARTY_LICENSES.md](../../THIRD_PARTY_LICENSES.md) 与 [NOTICE](../../NOTICE)。
- **锁版本补丁队列**：5 份逻辑拆分补丁均置于 `patches/windows_x64/` 并登记于 [patches/series](../../patches/series)，通过 `python3 -B tools/engine.py sync --force && python3 -B tools/engine.py check` 干净验证。
- **数据与品牌隔离**：`DM_SAVE` 固定在 `%LOCALAPPDATA%\CastNX\saves\<TID>\save`（或 `CASTNX_DATA_DIR`），打包目录附带 `README-SELF-USE-ONLY.txt` 标明「仅限自用」，不提供分发入口。

---

## 5. 已知局限与后续项

1. **视频硬解（`media_null_win.c` / `AudioConverter`）**：当前 H.264/AAC 播片音频仍走静音回退（游戏内 3D 过场与实时音频均由 WASAPI 正常输出）；后续可接入 Windows Media Foundation（`MFPlat`）提供硬解与 AAC 解码。
2. **裸全局内存（`DM_VK_RAW_GMEM`）**：Windows `VirtualAlloc` 不支持 Linux `MAP_FIXED` 覆盖放置映射，当前在 `DM_WINDOWS_X64` 禁用 `gm_want` 并由 `spv_nophys.h` 安全剔除未用物理指针访问；后续可基于 `VK_EXT_external_memory_host`（RTX 4060 已原生支持）为需要裸全局内存的游戏补齐零拷贝支持。
3. **工具链一键安装器**：当前 `castnx-core` 已支持自动探测 `llvm-mingw`、`dynarmic`、`cmake`、`ninja` 与 `glslc`，后续可在启动器内补齐「一键下载预编译 `llvm-mingw` + `dynarmic` 工具链」动作。
