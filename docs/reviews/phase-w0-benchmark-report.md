# Phase W0 · RTX 4060 Windows 11 x64 候选引擎实测报告

> 记录时间：2026-12-08（Kirikae） / 2026-12-09（TotK Recomp 1.4.3 NSZ） · 测试主机：`wufulin win11`（`NVIDIA GeForce RTX 4060 Laptop GPU` · Windows 11 家庭版 中文版 x64）
> 所有数值均来自实机采集（`D:\CastNX\w0-results\host-profile.json`、`kirikae-pokemon-sword-run1`、`kirikae-pokemon-sword-run2-pgo`、`totk-pc-recomp-143.json`），未实测项目明确标注为 **未测**，零编造。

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
| `totk-pc-recomp v0.5.3-rc1`（MIT） | 《塞尔达传说：王国之泪》（`0100F2C0115B6000`） | `1.4.3`（本体 + 更新双 `.nsz`） | **`1,841.54 s`**（含 `.nsz` 自动解包 `112.6 s` + 着色器离线转译 `491.9 s` + DLSS `117.9 s`） | `224.94 MiB`（`235,864,064 B`） | **`49.52 GiB`**（完成后安装目录 `18.92 GiB`） | `5.48 s`（`boot: guest starts 1,874 ms`，`start_ms 5481`） | **`52.1` mean / `41.2` 1% low fps**（60 fps 上限，56.4 s 共 `2,935` 帧） | `100%`（纯静态重编译） | `playable` | RTX 4060 独显自动命中；`1920×1200`（16:10 适配 `2560×1600` 屏，场景 `1600×1000`），`302` 条 GPL 快速管线零失败，显存峰值 `2,406 MiB`，DLSS `310.9.1` 已就绪 |
| `mkw-recomp`（MIT） | 《马力欧卡丁车世界》 | — | 未测 | 未测 | 未测 | 未测 | 未测 | 未测 | 未测 | RTX 4060 已确认满足 `VK_EXT_mesh_shader=true`；因无自有 Switch 2 MKW 测试包，按 D-006 同等原则收敛为后续补测（不阻断 W0 验收） |

> **W0 验收结论（2026-12-09）**：已在 RTX 4060 真机完成通用 AOT 引擎（`kirikae v0.1.2`）、四端同源 JIT 引擎（W2 `droidplay-x64`，见 [phase-w2-droidplay-x64-report.md](phase-w2-droidplay-x64-report.md)）及单作特调引擎（`totk-pc-recomp v0.5.3-rc1`，1.4.3 双 `.nsz`）三类代表路径的完整实测与存档布局核验；`mkw-recomp` 诚实保持「未测（缺自有 Switch 2 游戏资产）」，正式关闭 `W0`。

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

## 4. `valentderah/totk-pc-recomp v0.5.3-rc1` 实测细节（《王国之泪》1.4.3 `.nsz`）

### 4.1 `.nsz` 原生输入验证与分阶段耗时（2026-12-09）
- **输入文件**：本体 `v1.0.0` `.nsz`（`16,345,625,721 B` / `15.22 GiB`）+ 更新 `v1.4.3` `.nsz`（`482,436,208 B` / `460.09 MiB`）+ `prod.keys`，直接喂给 `TotK-Setup-0.5.3-rc1-windows` 无头 CLI（`python.exe -u -m installer ... --lang en-US --dlss`，本机未预装 Switch 固件 `registered` 目录故未提取中文字体）。
- **分阶段实测耗时**（来源：`D:\CastNX\w0-results\totk-143-install.log` 与 `totk-install.json`，`0.5.3-rc1+322948ee`，CPU 级别自动识别 `v3` AVX2/FMA）：
  - `check`（含双 `.nsz` 自动解压重加密还原 + 密钥与 1.4.3 哈希校验）：`112.6 s`
  - `kit`（复制 `build-kit/` `654.8 MB`）：`5.3 s`
  - `extract`（合并本体与 1.4.3 RomFS `17,052,625,232 B`、索引 `304,243` 个文件并清理临时 `.nsp`）：`378.2 s`
  - `lift`（AArch64 ExeFS 静态提升为 C）：`137.6 s`
  - `compile`（编译 `429` 个目标文件并链接 `totk.exe` `224.94 MiB`）：`493.7 s`
  - `prepare`（RomFS 补丁 + 离线转译 `46,671` 个着色器 + 打包 `shader-cache.pack` `116,384` 文件）：`491.9 s`
  - `pc_prompts`（键鼠提示贴图）：`75.2 s`
  - `shapes`（检测到 `2560×1600` 16:10 笔记本屏，自动生成 `romfs-patches-1280x800`）：`8.3 s`
  - `dlss`（自动下载 `nvngx_dlss.dll` `310.9.1`，`58.96 MB`）：`117.9 s`
  - `cleanup`：`0.4 s`
  - **总计**：安装器内计时 `1,839.95 s`（外层挂钟 `1,841.54 s` ≈ `30m 42s`）。
- **磁盘空间实测**（3 秒轮询 `D:` 盘可用空间）：
  - 不含原始 `.nsz` 的构建峰值增量：**`49.52 GiB`**（高于普通 NSP 估算的 `36 GiB`，因 `.nsz` 需在临时目录落地还原后的未压缩 `.nsp`，`extract` 完成后立即释放）；
  - 完成后最终安装目录 `D:\CastNX-Data\exports\windows\TotK-143` 占用 **`18.92 GiB`**（`20,314,955,720 B`）。
  - **对 CastNX 启动器的直接指导**：当 `totk-pc-recomp` 的输入包含 `.nsz` / `.xcz` 时，磁盘空间门禁建议按 **`52 GiB`** 峰值预警（而非纯 NSP 的 `36 GiB`）。

### 4.2 RTX 4060 实机试跑实测（`totk.exe`）
- **GPU 与线程调度**：Optimus 混合显卡下自动选中 **`NVIDIA GeForce RTX 4060 Laptop GPU`**（`7,957 MiB DEVICE_LOCAL`，Vulkan `1.3.278`，驱动 `555.97`，`graphicsPipelineLibrary=1`，`shaderFloat64=1`）；自动识别 12 P-core + 8 E-core 混合架构并将主线程/渲染/回放线程绑定至 P-core。
- **启动与渲染性能**（60 秒实机运行，`CloseMainWindow()` 正常退出，零崩溃）：
  - 启动耗时：`boot: guest starts 1,874 ms`，`loading-time.txt` 记录 `start_ms 5481`（`5.48 s`）；
  - 实测帧率：`frametime: exit: 2935 frames in 56.4 s, mean 52.1 fps, 1% low 41.2 fps`（默认上限 `60 fps`，`1920×1200` 16:10 输出 / `1600×1000` 场景分辨率）；
  - 管线与资源：`257/257` 预构建计算管线（`191 ms`）+ `302` 条 GPL 快速链接图形管线，**0 失败**；RTX 4060 实测 GPU 占用 `29%–37%`，显存稳定在 `2,406 MiB / 8,188 MiB`，进程内存 `2.62 GiB`。

## 5. 存档目录布局核验（为 Phase W3 做准备）

- **`kirikae v0.1.2`**（已直接核验 `runtime/crates/rt/src/.../fs.rs` 源码第 22–75 行）：
  - 优先读取环境变量 **`KIRIKAE_SAVES`** 作为当前游戏存档根目录（与 CastNX `windows_engines.rs` / `w0_benchmark.py` 已注入的 `<CASTNX_DATA_DIR>\saves\<TID>\kirikae` 完全一致）；未设置时默认落在 `<app_data>/kirikae/saves/<title:016x>`。
  - 目录内部子路径包含 `sdcard/`（虚拟 SD 卡挂载点）及各游戏存档分区子目录。
- **`totk-pc-recomp v0.5.3-rc1`**（已实机运行验证 `D:\CastNX-Data\exports\windows\TotK-143\profile\`）：
  - 便携式布局落在安装目录内 `<install_dir>\profile\`，实测生成：`account.uid`（`16 B`）、`playtime.txt`、`loading-time.txt`、`save\<32-hex-uid>\`（内含 `album\` 与 `storage\CacheStorageKey.dat`，与原生 Switch 裸存档一致）、`save-backup\<timestamp>\`（每次提交自动滚动备份）与 `save-tx\work\`（事务写入临时目录）。
- **`mkw-recomp`**：未测（待实机运行确认）。

## 6. 同期 W1 Windows 11 x64 原生编译与门禁核验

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
