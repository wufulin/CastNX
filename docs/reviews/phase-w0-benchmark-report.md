# Phase W0 · RTX 4060 Windows 11 x64 候选引擎实测报告

> 记录时间：2026-12-08 · 测试主机：`wufulin win11`（`NVIDIA GeForce RTX 4060 Laptop GPU` · Windows 11 家庭版 中文版 x64）
> 所有数值均来自实机采集（`D:\CastNX\w0-results\host-profile.json`、`kirikae-pokemon-sword-run1`、`kirikae-pokemon-sword-run2-pgo`），未实测项目明确标注为 **未测**，零编造。

## 1. 测试主机与工具链画像

数据来源：`python -B tools\w0_benchmark.py profile --out w0-results\host-profile.json`（2026-12-08 08:50 UTC）。

| 维度 | 实测值 |
|---|---|
| 操作系统 / 架构 | `Windows 10.0.26200`（Windows 11 家庭版 中文版）/ `AMD64`（D-008 Windows x64 合规：`true`，Windows on Arm：`false`） |
| CPU 逻辑核心 / 内存 | `20` 线程 / `31.63 GiB`（`33,960,439,808` 字节） |
| 独立 GPU / Vulkan | `NVIDIA GeForce RTX 4060 Laptop GPU`（`0x10de`，`PHYSICAL_DEVICE_TYPE_DISCRETE_GPU`）· Vulkan `1.3.278` · 驱动 `555.97`（混合显卡 Optimus 机型，核显为 Intel Iris Xe Graphics Vulkan `1.4.311`） |
| 关键 Vulkan 扩展 | `VK_EXT_external_memory_host`: `true` · `VK_EXT_mesh_shader`: `true` · `VK_KHR_dynamic_rendering`: `true` |
| 数据盘可用空间（`D:`） | `219.4 GiB` / `428.4 GiB`（`C:` 仅剩 ~9.6 GiB，全链路通过 `CASTNX_DATA_DIR=D:\CastNX-Data` 与 `D:\BuildTools` 隔离在 `D:`） |
| 已就绪工具链 | Rust `rustc 1.100.1 (20ddd0171 2026-11-25)` · MSVC `D:\BuildTools`（VS 2022 Build Tools C++）· `.NET SDK 10.0.404`（`D:\CastNX-Data\toolchains\dotnet`）· Python `3.11.9` · OpenSSL（`C:\Program Files\Git\usr\bin\openssl.exe`）· ADB `未装` |

## 2. 候选引擎实测汇总

| 引擎（许可证） | 游戏（TitleID） | 版本 | 构建耗时 | 产物 EXE 大小 | 单轮峰值空间（不含原 XCI） | 启动到 Vulkan / `hid 525` | 帧率 p50 / min | Native 命中率 | 状态 | 备注 |
|---|---|---|---|---|---|---|---|---|---|---|
| `kirikae v0.1.2`（MIT/Apache-2.0） | 《宝可梦 剑》（`0100ABF008968000`） | `v1.0.0`（Pass 1 · 无 `.profile`） | `204.95 s`（冷缓存） | `418.42 MiB`（`438,749,184 B`） | `21.16 GiB`（含解包+`romfs.bin`） | `43.6 s` | `0.0 / 0.0 fps`（首帧前中断） | `2.14%`（40s 采样；10s–40s 中位 `1.13%`） | `booted` | Vulkan 正常挂载 RTX 4060；45.5s 在 `friend:u` cmd 0 桩函数处空指针崩溃，并产出 `1,213 B` `.profile` |
| `kirikae v0.1.2`（MIT/Apache-2.0） | 《宝可梦 剑》（`0100ABF008968000`） | `v1.0.0`（Pass 2 · PGO `.profile`） | `86.44 s`（热 `CARGO_TARGET_DIR`，**2.37× 提速**） | `418.95 MiB`（`439,302,656 B`） | `21.16 GiB` | `3.1 s`（**14.06× 提速**） | 未测（6.3s 首帧前中断） | 未测（10s 统计周期前抵达 `friend:u`） | `booted` | PGO 彻底消除 39.5s 解释器循环；6.3s 抵达同一 `friend:u` cmd 0 桩崩溃点 |
| `kirikae v0.1.2` + MIT `castnx-friend-plugin` | 《宝可梦 剑》（`0100ABF008968000`） | `v1.0.0`（Pass 3 · Pass-1 PGO + 插件） | `44.98 s` | `418.96 MiB`（`439,310,848 B`） | `21.16 GiB` | `3.4 s` | 首帧已呈出（`1 frame`；稳态帧率未测） | `66.99%`（`56.0M` native / `22.4M` interp） | `booted` | 越过 `friend:u` 零崩溃，拉起 `1920×1080` Vulkan 交换链（6 draws / 6 pipelines）并呈出首帧；随后卡在上游 `WaitSynchronization` 未知句柄 `0x20046` |
| `kirikae v0.1.2` + MIT `castnx-friend-plugin` | 《宝可梦 剑》（`0100ABF008968000`） | `v1.0.0`（合并 PGO `254` 项 + 插件） | **`27.14 s`**（**7.55× 提速**） | `419.54 MiB`（`439,922,688 B`） | `21.16 GiB` | `< 10 s` 至首帧 | 首帧已呈出（`1 frame`；稳态帧率未测） | **`100.0%`**（`35,174,463` native / **`0` interp**） | `booted` | 合并 Pass 1+3 `.profile` 实现零解释器回退；第 2 帧阻塞点同为上游 `WaitSynchronization` 句柄 `0x20046` |
| `totk-pc-recomp`（MIT） | 《塞尔达传说：王国之泪》（`0100F2C0115B6000`） | `1.2.1` | 未测 | 未测 | 未测 | 未测 | 未测 | 未测 | 未测 | RTX 4060 已确认满足 `VK_EXT_external_memory_host=true`；待提供本机游戏包后实测 |
| `mkw-recomp`（MIT） | 《马力欧卡丁车世界》 | — | 未测 | 未测 | 未测 | 未测 | 未测 | 未测 | 未测 | RTX 4060 已确认满足 `VK_EXT_mesh_shader=true`；待提供 Switch 2 游戏包后实测 |

## 3. `Cor3Duo/kirikae v0.1.2` 实测细节与工程发现

### 3.1 解密与 ARM64 静态提升率（`kirikae info`）
- 使用本仓补丁后的 `.NET 10` `nx_extract.exe` 解密《宝可梦 剑》本体 XCI（`[0100ABF008968000][v0].xci`，`10,622,726,144` 字节）：产出 ExeFS `6` 个文件（`31.9 MB`）与 RomFS `41,702` 个文件（`9,707.6 MB`）。
- `kirikae info` 首次将 RomFS 打包为 `romfs.bin`（`0x25ee1770c` 字节 = `9.48 GiB`），并扫描 5 个模块共 **`9,795,824` 条 ARM64 指令**：
  - `rtld`：`1,664` words — `96.51%` lifted，`0.06%` SIMD/FP，`3.43%` other
  - `main`：`6,271,128` words — `97.11%` lifted，`0.00%` SIMD/FP，`2.89%` other
  - `subsdk0`：`904,364` words — `98.20%` lifted，`0.00%` SIMD/FP，`1.80%` other
  - `subsdk1`：`1,261,324` words — `98.55%` lifted，`0.00%` SIMD/FP，`1.45%` other
  - `sdk`：`1,357,344` words — `97.07%` lifted，`0.09%` SIMD/FP，`2.83%` other
  - **全代码汇总：`97.39%` lifted，`0.01%` SIMD/FP，`2.59%` other**。

### 3.2 Pass 1 vs Pass 2（`.profile` PGO）实测对比
- **Pass 1（冷缓存、无 `.profile`）**：
  - 构建耗时 `204.95 s`（其中 Cargo `release` 链接 `2m 08s`），产出 `pokemonsword-base.exe`（`438,749,184 B`）。
  - 90s 实机运行中，`guest-81` 在早期初始化落入解释器路径约 `39.5 s`（40s 采样：`8,633,344 native calls, 395,687,936 interpreted`，`2.14%` native），随后成功挂载 **`NVIDIA GeForce RTX 4060 Laptop GPU`**（`4 submits, 1 copy, 2 uploads`），并在 `43.6 s` 抵达 `hid 525`、`45.5 s` 抵达 `friend:u` cmd 0。
  - 同时自动落盘 `pokemonsword-base.profile`（`1,213 B`，记录 40+ 个高频解释器地址如 `bc861b8 (3464)`、`bca0660 (1249)`、`b7c8fe0 (1216)`）及 `pokemonsword-base.coverage.json`（`51,374 B`）。
- **Pass 2（热 `CARGO_TARGET_DIR` + `--profile pokemonsword-base.profile`）**：
  - 构建耗时降至 **`86.44 s`**（比冷构建快 **2.37×**），`pokemonsword-base.exe` 为 `439,302,656 B`。
  - 实机启动抵达 Vulkan 初始化 + `hid 525` 从 **`43.6 s` 骤降至 `3.1 s`（14.06× 提速）**；抵达 `friend:u` cmd 0 从 **`45.5 s` 降至 `6.3 s`（7.22× 提速）**。
  - 结论：`.profile` 二次 PGO 对 Kirikae 商用 3D 大作的启动/热路径效果极显著，CastNX Windows 出包页应把「导入 `.profile` 加速二次重编」保留为显式一键入口。

### 3.3 实测阻塞点与空间优化建议（直接指导 Phase W2）
1. **`friend:u` 服务桩缺失已通过 MIT `--plugin` 解决，推进至 RTX 4060 `1920×1080` 首帧呈出与 `100%` Native 命中**：
   - 新增最小 MIT 插件 [tools/kirikae_plugins/castnx_friend_plugin/src/lib.rs](../../tools/kirikae_plugins/castnx_friend_plugin/src/lib.rs) 与 [stage_plugin.py](../../tools/kirikae_plugins/stage_plugin.py)（向 `kirikae-rt/src/services/mod.rs` 幂等注入 10 行 `services::register` 注册钩子，并实现离线 `IServiceCreator` / `IFriendService` / `INotificationService`）。
   - 实测《宝可梦 剑》完全越过 `friend:u` cmd 0 与 `IFriendService` cmd `10101`（`GetFriendList`），在 RTX 4060 上成功创建 `1920×1080`（`B8G8R8A8_SRGB` / `MAILBOX`）Vulkan 交换链、编译 `6` 条管线、执行 `34` 次 GPU 提交 / `6` 次 draw / `117` 次 clear / `31` 次 copy / `16 MiB` 上传并**呈出首帧**（`display: first frame presented`，`frame000001.png` 为开场黑屏淡入帧）。
   - 合并 Pass 1（`109` 项）+ Pass 3（`147` 项）共 `254` 项 `.profile` 地址后，热重编降至 **`27.14 s`**，且实现 **`35,174,463` native calls / `0` interpreted（`100.0%` Native 执行）**。
   - **重要工程发现**：Kirikae 每次运行只写出当次新落入解释器的地址，CastNX 后续应在多轮 PGO 时自动**合并历次 `.profile`** 而非覆盖。
2. **下一处上游运行时阻塞点（第 2 帧停滞，诚实留待上游修复）**：
   - 首帧呈出后，线程 `guest-83` 在 `nn::os::detail::InterProcessEventImplByHorizon::TryWait` 对未知句柄 `0x20046` 循环调用 `SVC 0x18`（`WaitSynchronization`，每 10 秒约 `1,010 万` 次），其余工作线程挂起在 `WaitProcessWideKeyAtomic`，导致无法推进至第 2 帧（稳态可玩帧率诚实保持 `未测`）。
   - 经排除 `ipc.rs` `copy_handle` 后确认该句柄生命周期问题属 `kirikae-rt` 上游内核/事件子系统范围，遵循 `AGENTS.md` 不在本仓分叉重写上游内核。
3. **解包双份空间开销（~9.5 GiB 可省）**：
   - 实测 `D:\CastNX-Data\w0-dumps\PokemonSword-base` 占用 `20,394,545,355 B`（`18.99 GiB`），原因是 `nx_extract` 解出的松散 `romfs/`（`9.48 GiB`，41,702 文件）与 `kirikae` 打包的 `romfs.bin`（`9.48 GiB`）并存；共享 `CARGO_TARGET_DIR` 占 `1.32 GiB`，单次游戏构建目录占 `0.84 GiB`。
   - **优化**：Phase W2 流水线在 `romfs.bin` 落盘后自动回收松散 `romfs/`（或支持直出 `.dnsp`），可将单款 10 GiB 游戏峰值占用从 `21.16 GiB` 压至 `~11.7 GiB`。

## 4. 存档目录布局核验（为 Phase W3 做准备）

- **`kirikae v0.1.2`**（已直接核验 `runtime/crates/rt/src/.../fs.rs` 源码第 22–75 行）：
  - 优先读取环境变量 **`KIRIKAE_SAVES`** 作为当前游戏存档根目录（与 CastNX `windows_engines.rs` / `w0_benchmark.py` 已注入的 `<CASTNX_DATA_DIR>\saves\<TID>\kirikae` 完全一致）；未设置时默认落在 `<app_data>/kirikae/saves/<title:016x>`。
  - 目录内部子路径包含 `sdcard/`（虚拟 SD 卡挂载点）及各游戏存档分区子目录。
- **`totk-pc-recomp`**：未测（待实机运行确认）。
- **`mkw-recomp`**：未测（待实机运行确认）。

## 5. 同期 W1 Windows 11 x64 原生编译与门禁核验

在 `wufulin win11`（`D:\CastNX`）执行 `tools\windows_verify.ps1` 并启动实机二进制：
- `tools/ci_check.py`：**PASSED**
- `tools/engine.py check`：**PASSED**（9 补丁干净应用）
- `cargo test -p castnx-core -p castnx-core-cli`（MSVC + Rust `1.100.1`）：**26/26 PASSED**
- `cargo build -p castnx-win`：**PASSED**（首次冷编译 `6m 27s`，产出 `D:\CastNX\windows\target\debug\castnx-win.exe`）
- 实机启动 `castnx-win.exe`（`CASTNX_DATA_DIR=D:\CastNX-Data`）：`PID=1824`、`ALIVE=True`、`TITLE=CastNX`，WebView2 运行时正常拉起并在 `CloseMainWindow()` 后干净退出。
- **现场捕获并修复 4 项真机跨平台缺陷**：
  1. 双显卡 Optimus 笔记本 `vulkaninfo --summary` 优先选择 `PHYSICAL_DEVICE_TYPE_DISCRETE_GPU`（RTX 4060 而非 Intel 核显）；
  2. 排除 Git GNU coreutils `link.exe` 避免误报 MSVC 链接器就绪；
  3. 修复 `tools/build_dex_template.py` 与 `patches/android/0005`（`mkapk.py`）在 Windows `WindowsPath` 大小写不敏感排序下 `classes.dex` 模板 SHA-256 漂移问题；
  4. 扩展 `tools/w0_benchmark.py` 的 `parse_kirikae_stats` 兼容 Kirikae v0.1.2 真实日志格式（`native calls, ... interpreted` 与 `without the limit`）。
