# 07 · Phase W2：`droidplay-core` Windows 11 x64 四端同源宿主设计与验证计划

> **状态**：**W2 已在 RTX 4060 Windows 11 x64 真机全部完成验收**（报告见 [phase-w2-droidplay-x64-report.md](reviews/phase-w2-droidplay-x64-report.md)）；并已按 **D-011** 成为 Windows 11 x64 **默认通用引擎**。
> 对应决策：[05-decision-log.md](05-decision-log.md) D-001、D-002、D-008、D-010、D-011；总体路线见 [04-windows-spec.md](04-windows-spec.md)；上游蓝图见 `enjoyerofslop/droidplay-core/docs/plan_windows_x64.md`。

---

## 1. 目标与边界

- **目标**：在 `droidplay-core` 引擎树内落地 `dm/windows_x64/`（通过 `patches/windows_x64/` 补丁队列管理并优先回馈上游），使 Windows 11 x64 复用与 macOS / iOS / Android 完全同源的 `dm/host` HLE、167+ 游戏 Profile、`build-seeds` / `RomFS.img`、`gfx_vk.c` Vulkan 回放及 `DM_SAVE` 存档格式，并在 CastNX Windows 启动器中作为默认通用引擎（`droidplay-x64`，D-011）供用户使用。
- **硬边界**：
  - 仅支持 **Windows 11 x64**（D-008，不涉及 Windows on Arm）。
  - 严禁拷贝 GPL / AGPL / 无许可证代码；全部新增依赖严格限定宽松协议：`lioncash/dynarmic`（0BSD）、`Boost` 头文件（BSL-1.0）、`mstorsjo/llvm-mingw`（ISC / Apache-2.0 WITH LLVM-exception）。
  - 绝不编造帧率/耗时数据；每个里程碑均以 RTX 4060 实机日志与验收截图为准。

---

## 2. 架构设计

```mermaid
flowchart TB
    subgraph Guest["Switch ARM64 Guest Code (DM_TARGET=x64)"]
        NSO["NSO / NRO 模块 (CUTS / OBS / FRAME_STEP 保留;\nx18 / tpidr / svc / cntpct 由 dynarmic 原生执行)"]
        Tramp["8-byte 桥接桩表\nsvc #(0x4000+id); ret"]
    end

    subgraph JIT["x64_jit.cpp (lioncash/dynarmic 0BSD)"]
        MainJit["每线程 A64::Jit (fastmem_pointer = 0, 1:1 地址空间)\nExclusiveMonitor · tpidr_el0 · tpidrro_el0 · GetCNTPCT"]
        NestJit["可重入嵌套 Jit 池 (宿主回调 Guest 专用, 哨兵 LR)"]
        VEH["Windows VEH (先于 dynarmic SEH 捕获 PAGE_READONLY → nvn_dirty)"]
    end

    subgraph Bridge["x64_bridge.c + gen_x64_adapters.py"]
        HLEAdapt["1,149 个 HLE / libc 适配器\n(1,060 个纯 GP + 21 个 FP/小结构体 + 64 个 libc)"]
        NVNAdapt["477 个 NVN 适配器 (由 nvn_protos.h 自动生成)"]
        SVCGate["Horizon SVC (0x00..0x7F) + OBS/SPIN 门直连 gate_dispatch / svc_dispatch"]
    end

    subgraph Host["复用 droidplay-core 原生 x64 C 宿主"]
        DMHost["dm/host/*.c (loader · hle_svc · hle_thread · hle_fs · hle_hid · hle_audio · ...)"]
        DMGfx["dm/gfx/nvn/*.c + dm/gfx/tex/*.c + dm/android/gfx_vk.c (Win32 Surface)"]
        WinPlat["dm/windows_x64/: compat/ · plat_windows.c · front_windows.c · audio_wasapi.c · vk_driver_win.c"]
    end

    NSO --> MainJit
    NSO -->|"PLT / 函数指针 / NVN"| Tramp --> MainJit
    MainJit -->|"CallSVC(0x00..0x7F / 0x3Fxx)"| SVCGate --> DMHost
    MainJit -->|"CallSVC(0x4000+id)"| HLEAdapt --> DMHost
    MainJit -->|"CallSVC(0x4000+nvn_id)"| NVNAdapt --> DMGfx
    DMHost -->|"dm_x64_call_guest()"| NestJit --> NSO
    DMHost --> WinPlat
    DMGfx --> WinPlat
    VEH -.-> DMGfx
```

### 关键设计决策

1. **为什么选用 `llvm-mingw`（`x86_64-w64-mingw32` UCRT）**：
   - `dm/host/*.c` 广泛使用 GNU C11 特性（`__attribute__((cleanup))`、`_Atomic`、`__thread`、语句表达式、`section` 链接段）以及 69 个文件中的 POSIX `<pthread.h>` / `<unistd.h>` / `<dirent.h>`。
   - `llvm-mingw` 原生提供 `clang`（`-std=gnu11`）、`clang++`（`-std=c++20` 编译 `dynarmic`）、`lld` 与 `winpthreads`，零 UAC 解压即用，同时完整链接 Win32 API（`kernel32`、`user32`、`gdi32`、`ole32`、`xinput1_4`、`vulkan-1`）。
2. **1:1 地址空间（`fastmem_pointer = 0`）+ VEH**：
   - `droidplay-core` 的 C 宿主直接解引用 guest 指针，也会把宿主静态区/堆指针（如 `g_argv`、`dm_fps_state`、HLE 缓冲区）传给 guest。
   - 核实 `dynarmic` 源码 `a64_interface.cpp` 确认 `fastmem_pointer = std::optional<uintptr_t>(0)` 会将 `r13` 置 `0`，使每次 guest 访存编译为单条 x64 寻址指令并保持 1:1 宿主指针语义；同时 `dynarmic` 的代码缓存按需提交页面，多线程不膨胀物理内存。
   - `AddVectoredExceptionHandler(1, ...)` 排在 `dynarmic` 的帧级 SEH（`RtlAddFunctionTable`）之前，优先把 `PAGE_READONLY` 写异常交给 `nvn_dirty.c` 解锁并 `EXCEPTION_CONTINUE_EXECUTION`。
3. **统一 8 字节 Bridge 桩与最小适配面**：
   - 实盘扫描全仓确认：1,085 个 `HLE`/`HLE_FORCE`/`HLE_FORCE_BIG` 入口中 **0 个**变参函数、**1,045 个**为 0～8 个通用寄存器参数、**15 个**为 9～12 个通用寄存器参数、仅 **21 个**涉及 `float`/小结构体；477 个 NVN 原型中仅 **18 个**涉及 `float`。
   - 所有跨边界调用统一落到 `svc #(0x4000 + id); ret`（8 字节），无需在 guest 侧生成复杂汇编跳板；`HLE_FORCE_BIG` 在 x64 上天然运行在宿主大栈上，不再需要 `hle_bigstack.c` 的 ARM64 切栈汇编。
4. **可重入宿主 → Guest 调用**：
   - 因 `dynarmic::A64::Jit::Run()` 不可递归，线程首次进入 guest 使用主 `Jit`；若在 HLE 回调内部需要再次调用 guest（如 `nn::os::CreateSystemEvent`、`nn::fs::IsMounted`、音频/字体/模块初始化），从线程/全局嵌套池借用小型 `Jit`（继承当前 `SP`/`TPIDR`/`TPIDRRO`/`X18`，设 `LR = SENTINEL_ADDR`）执行至返回哨兵后归还。
5. **与 ARM64 端差异**：
   - 着色器复用 `spv_build.py` 产出的 SPIR-V，但面向桌面 RTX 4060 跳过 Adreno 专用改写；
   - `DM_SAVE` 严格指向 `%LOCALAPPDATA%\CastNX\saves\<TID>\save\`（与 macOS / Android / iOS 的 `dm/host` 存档完全同源互通）。

---

## 3. 分阶段实施与闸门

| 阶段 | 交付内容 | 实机验证门禁（RTX 4060 Win11） |
|---|---|---|
| **W2.0 · Spike** | 安装便携 `llvm-mingw` + 编译 `libdynarmic.a` + 运行 `t_x64_spike.exe` | 5 项全绿：① 纯 ARM64 与真 NSO 函数执行；② `svc` 回调；③ 8 字节桥接（GP / >8 栈参 / float / 重入回调）；④ 多线程 `ExclusiveMonitor` + `tpidr`/`cntpct`；⑤ VEH 捕获 fastmem `PAGE_READONLY` 写故障并继续执行 |
| **W2.1 · Core + Bridge** | `DM_TARGET=x64`、`dm/windows_x64/` CMake + `compat/` + `plat_windows.c` + `x64_jit.cpp` + `x64_bridge.c` + `gen_x64_adapters.py` + `gfx_null.c` | 《宝可梦 剑》（`0100ABF008968000`）在 Win11 无头跑通 `_init_libc0 → nnosInitialize → nninitStartup → DT_INIT → nnMain` 并进入 NVN 帧循环 |
| **W2.2 · Vulkan + Win32** | `gfx_vk.c` Win32 适配、`vk_driver_win.c`、`front_windows.c`、`audio_wasapi.c`、`media_windows.c` | 《宝可梦 剑》在 RTX 4060 `1920×1080` Vulkan 实机出画进局，采集真实截图、稳态帧率、GPU/CPU 耗时与 `DM_SAVE` 存档落盘 |
| **W2.3 · 打包与启动器集成（已完成）** | `build_windows_x64_from_nsp.py`、`patches/windows_x64/` 补丁队列、CastNX Windows 启动器集成 `droidplay-x64`（并在 D-011 后收敛为默认通用引擎） | `tools/ci_check.py`、`tools/engine.py check`、Python/Rust/Swift 全量测试通过，`castnx-win.exe` 可直接使用 `droidplay-x64` 出包并启动运行 |
