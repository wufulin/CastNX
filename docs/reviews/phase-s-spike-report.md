# Phase S · Spike 实测报告（闸门 G1）

> 对应计划：[03-implementation-plan.md](../03-implementation-plan.md) · [01-android-spec.md](../01-android-spec.md) 第 6 节 · [05-decision-log.md](../05-decision-log.md) D-001 / D-004 / D-006
>
> 原则：**只记录实测值与实时日志证据，不编造任何数字**；不在仓库中提交游戏文件、密钥、存档、APK 或派生二进制。

## 1. 实测环境基线

| 项 | 值 |
|---|---|
| 启动日期 | 2026-12-05 |
| 构建主机 | Apple Silicon Mac（macOS 26.7.3，24 GB 内存，系统盘当前剩余 22 GiB） |
| 引擎检出 | `enjoyerofslop/droidplay-core` @ `f9c4792d9a86ba67381562739c069f40d037943f`（2026-11-24） |
| Android 工具链 | Python 3.14 `.venv`（`lz4`/`capstone`/`fonttools`/`zbic`/`zstd`）、.NET SDK `10.0.404`（`dmsh_xlate` 启动验证通过）、OpenJDK `21.0.12`、Android SDK（`NDK 28.2.13676358`、`CMake 3.22.1`、`build-tools 36.0.0`、`platforms/android-35`、`adb 1.0.41`） |
| Mac 工具链（S6） | Xcode `27.2`、`Apple metal 32023.922`、`zstd`、`glslangValidator`、仓库内 `spirv-cross` |
| 验证手机 | OPPO Find X10（`PMW110`，MT6993 / Mali-G1-Ultra MC12 / Android 17 / ColorOS V17.0.0） |
| 隔离策略 | Spike 期间通过 [spike_run.py](../../tools/spike_run.py) 将 `HOME` 沙箱至 `engines/.spike-home/`，不读写本机 NX2Apple / S2Arm / DroidPlay / nxnative 数据目录 |

---

## 2. 验收清单与进度（闸门 G1：S2～S6 全部通过）

| # | 检查项 | 状态 | 实测结论 / 关键指标 |
|---|---|---|---|
| S1 | Find X10 设备画像 | ✅ 完成 | MT6993 · `Mali-G1-Ultra MC12` · 4 KB 页 · Vulkan 1.3.305（177 扩展）· Android 17 / ColorOS V17.0.0 · RAM 11.04 GiB（可用 4.39 GiB）· `/data` 剩余 177.65 GiB |
| S2 | `droidplay-core --game-apk` 出 2D 游戏 APK | ✅ 完成 | 《歧路旅人 2》v1.1.1（`0100A3501946E000`）：总耗时 `264 s`（另含 `.nsz` 解压 `12 s`），产出 `331 MB` APK + `5.5 GB` 外置 `.romfs`（13,980 个着色器全部翻译、0 失败；APFS 零拷贝克隆） |
| S3 | ColorOS 上 `adb install` 与 `.romfs` 寻址验证 | ✅ 完成 | `adb install -r` 弹出 ColorOS `InstallGuideActivity` 确认后成功；`5.5 GB` `.romfs` 推至 `Android/obb/<pkg>/main.1.<pkg>.obb`（实测 `37.7 MB/s`，`149 s`），首启免手选自动挂载进画面 |
| S4 | 2D 游戏进局 | ✅ 完成 | 运河布莱因实机进局：HD-2D 体积光/景深/水面/文字渲染完整无错色，局内 `frame p50 34.65–38.97 ms`（约 `26–29 fps`，`GPU p50 9.84–11.22 ms`，瓶颈在 `submit+present 24.05–25.28 ms`），`TOTAL PSS 3.41 GiB`，0 报错 |
| S5 | 3D 游戏进局（Mali） | ✅ 完成 | 《宝可梦 剑》1.3.2（`0100ABF008968000`，含 2 项 DLC / 41,516 着色器）：用 `spv.zip` 压缩补丁突破 2 GiB APK 限制（`948 MB` APK + `12.12 GiB` OBB）；Find X10 3D 进局锁稳 `30 fps`（`frame p50 32.92–33.23 ms`，`GPU p50 16.36–22.55 ms`，首启 575 管线累计编译 `8.42 s`，`PSS 1.70 GiB`，0 报错） |
| S6 | 同一棵 `droidplay-core` 树出 Mac `.app` | ✅ 完成 | 复用《歧路旅人 2》已解包缓存构建 `7.6 GB` Mac `.app`（总耗时 `779 s`，13,980 个 Metal 着色器全量编过），Apple M5 Pro 实机启动 `1920×1080` 出画正常（`GPU p50 5.63–5.87 ms`，`submit+present p50 1.99–2.03 ms`，0 报错） |
| S7 | Mac ↔ 手机独立 APK 存档往返 | ✅ 完成 | 手机暂停菜单 `[导出存档]` 产出 `75 KB` `latest.zip`（`MJSaveData1` + `MJSystemData`）→ Mac `.app` 精准加载槽位 1 进卡纳尔布来因并写出全新槽位 2（`MJSaveData2`，`22:29`）→ 推至手机 `import/` → 手机 `[导入存档]` 自动备份 `pre-import-*.zip` 并冷启原子换档进局 |
| S8 | 包名隔离后两款独立游戏 APK 同机共存 | ✅ 完成 | `io.github.wufulin.castnx.game.t0100a3501946e000`（`356 MB`）与 `io.github.wufulin.castnx.game.t0100abf008968000`（`956 MB`）使用 `castnx-user.p12` 签名、4/4 `.so` 通过 `ZIP_STORED` + 16 KB 对齐门禁，两款 CastNX 与原版两包四包同机共存零冲突 |

---

## 3. 分项实测记录

### S1 · Find X10 设备画像

> 采集命令：`python3 tools/spike_profile.py profile --json-out engines/.spike-home/s1-find-x10.json`
> 采集时间：`2026-12-05T15:58:36+08:00`

| 字段 | 实测值 |
|---|---|
| 设备名称 / 型号 | OPPO Find X10（`PMW110` / `OP659BL1`） |
| 系统版本 | Android 17（API 37） / ColorOS `V17.0.0` |
| 内核 | `Linux 6.12.69-android16-6-g5fd39602326e-ab16372235-4k` (`aarch64`) |
| `ro.board.platform` / SoC | `mt6993` / `Mediatek MT6993`（8 cores） |
| ABI 列表 | `arm64-v8a`（纯 64 位） |
| `getconf PAGE_SIZE` | `4096` bytes |
| GPU（Vulkan / GLES） | `Mali-G1-Ultra MC12`（`0x13b5:0xe8800010`）；`OpenGL ES 3.2 v1.r54p1` |
| Vulkan 版本 / 驱动 | Instance `1.4.0` / Device `1.3.305` / driver `226496512`（`0xd801000`），设备扩展 `177` 项 |
| 内存（Total / Available） | `11.04 GiB` / `4.39 GiB` |
| `/data` 存储（总计 / 剩余） | `215.1 GiB` / `177.65 GiB`（已用 18%） |

#### Vulkan 关键特性与扩展（Mali 路径核对）

- **需重点关注的硬件约束**：
  - `textureCompressionBC = False`：无硬件 BC 纹理，必须走软件/计算解码（会提高常驻内存占用，叠加 Android 17 进程内存上限需在 S5 实测监控）；
  - `vertexPipelineStoresAndAtomics = False`：不支持顶点阶段写 Storage，依赖 `VK_EXT_transform_feedback` 或 `droidplay-core` 的片段阶段回退路径；
  - `sparseBinding = False` / `sparseResidencyImage2D = False`：无稀疏纹理支持；
  - `maxComputeSharedMemorySize = 32768` bytes（32 KB）；
  - 缺失扩展：`VK_EXT_mesh_shader`、`VK_EXT_color_write_enable`。
- **已具备的关键特性与扩展**：
  - `fragmentStoresAndAtomics = True`、`geometryShader = True`、`tessellationShader = True`、`shaderInt64 = True`、`maxColorAttachments = 8`、`minStorageBufferOffsetAlignment = 64` bytes；
  - 已支持：`VK_KHR_dynamic_rendering`、`VK_KHR_push_descriptor`、`VK_KHR_buffer_device_address`、`VK_KHR_shader_float16_int8`、`VK_KHR_8bit_storage`、`VK_KHR_16bit_storage`、`VK_KHR_maintenance4/5`、`VK_EXT_extended_dynamic_state{,2,3}`、`VK_EXT_vertex_input_dynamic_state`、`VK_EXT_transform_feedback`、`VK_EXT_custom_border_color`、`VK_EXT_depth_clip_enable`、`VK_EXT_provoking_vertex`、`VK_EXT_index_type_uint8`、`VK_EXT_robustness2`、`VK_EXT_graphics_pipeline_library`、`VK_EXT_descriptor_buffer`、`VK_EXT_scalar_block_layout`、`VK_EXT_line_rasterization`、`VK_EXT_primitive_topology_list_restart`、`VK_EXT_host_query_reset`、`VK_EXT_subgroup_size_control`。

### S2 · `droidplay-core --game-apk` 产出 2D 游戏 APK

- **测试游戏**：《歧路旅人 2 / OCTOPATH TRAVELER II》（`0100A3501946E000`，本体 `v0` + 更新 `v131072` 1.1.1，精准命中正式 Profile，UE 4.27 / NVN）。
- **构建命令**：
  ```bash
  python3 tools/spike_run.py android "<decompressed-nsp-dir>" -k "<prod.keys>" --game-apk --out "$PWD/exports/spike-s2" --progress lines
  ```
- **分阶段实测耗时**（总计 **`264 s` / 4 分 24 秒**，另前置 `nsz -D` 解压 2 个 `.nsz` 耗时 `12 s`）：
  1. `build nx_extract`：`0:00`
  2. `extract v131072`：`0:09`（284 files，5.5 GB）
  3. `rewrite`（`main` / `subsdk0` / `sdk`）：`2:16`
  4. `shader split`：`0:14`（13,980 shaders）
  5. `shaders for Vulkan`：`0:40`（**13,980 translated, 0 failed, 0 skipped**）
  6. `Android host`（NDK 编译 `libdmhost_0100A3501946E000.so`）：`0:16`
  7. `game app`（着色器打包 + APK 封装签名）：`0:44`
- **产物与校验**：
  - `OCTOPATH TRAVELER II.apk`：**`331 MB`**（包名 `org.nxnative.game.t0100a3501946e000`，`minSdk=29` / `targetSdk=34`，APK Signature Scheme v3 验签通过）；
  - `OCTOPATH TRAVELER II.romfs`：**`5.5 GB`**（同卷 APFS 走 `cp -c` 零拷贝克隆，不翻倍占盘）；
  - **16 KB 对齐实测发现**：`libdmhost_0100A3501946E000.so` 的 ELF `PT_LOAD` 段均已 `0x4000`（16 KB）对齐，`zipalign -c -P 16 -v 4` 返回 `Verification successful`；但原版 `build_apk.py` 写入 `.so` 时使用 `ZIP_DEFLATED`（压缩）且 Manifest 设 `extractNativeLibs="true"`，未按未压缩 `ZIP_STORED` + 16 KB 偏移存放（`spike_profile.py verify-apk` 准确检出该差异，留待 P0.2 补丁加固）。
- **前置/上游发现（已记入第 4 节）**：
  1. 原版 `--check` 未检查 `nsz` 包，遇到 `.nsz` / `.xcz` 时运行期才报错（P1.3 隔离 `.venv` 必须默认安装 `nsz>=5.0`）；
  2. **上游 Bug**：`build_android_from_nsp.py:1920` 在 `fam = unpack(fam)` 解压 `.nsz` 后未重新计算 `have = bi.nsp_versions(fam)`，导致更新包仍把原始 `.nsz` 传给 `nx_extract` 崩溃（Spike 通过指向解压后的 `nsp/` 目录绕过，不改原版引擎树；后续可直接向上游提交 1 行修复 PR）。

### S3 · ColorOS 安装与外置 `.romfs` 寻址

- **`adb install -r` 行为（ColorOS `V17.0.0` / Android 17）**：
  - 执行 `adb install -r "OCTOPATH TRAVELER II.apk"` 后，手机端立即拉起系统确认页 `com.oplus.appdetail/.model.guide.ui.InstallGuideActivity`，用户在手机端确认后 `adb install` 返回 `Success`。
- **超 2 GB 外置 `.romfs` 自动寻址实测**：
  - 查阅 `GameStart.java` 发现原版已内置 `getObbDirs()` 优先寻址（`Android/obb/<pkg>/main.<versionCode>.<pkg>.obb`）。
  - 在 Android 17 / ColorOS V17.0.0 上直接执行 `adb shell mkdir -p /sdcard/Android/obb/org.nxnative.game.t0100a3501946e000` 并 `adb push` `5,869,756,997` 字节（`5.5 GB`）：实测速率 **`37.7 MB/s`**，耗时 **`148.7 s`**，字节数完全一致。
  - 启动 `GameStart` 后自动解压 `spv.zip` 并**免手选文件直接挂载 OBB**，顺利跳转 `GameActivity`（对 P0.3 的直接收益：无需为 `.romfs` 自动寻址改动 `GameStart.java`，`adb push` 到 OBB 路径即可免权零交互闭环）。

### S4 · 2D 游戏进局

- **测试场景**：《歧路旅人 2 / OCTOPATH TRAVELER II》v1.1.1（`0100A3501946E000`），完成初始设置、选角并进入卡斯蒂篇「运河布莱因」城镇可操作场景（含存档碑）。
- **画质与稳定性（截图实测）**：
  - HD-2D 体积光、移轴景深、建筑砖瓦纹理、水面、角色像素立绘与顶栏 `≡` 暂停菜单 / 2D 虚拟手柄渲染均完整准确，无黑屏、偏色或花屏；
  - 累计运行至 `frame 35700`，**`0` 条 `[RED]` 错误，`0` 次闪退**；新增管线 `122 / 122` 后台编译成功 + `24` 同步编译（`0 failed`）。
- **`Mali-G1-Ultra MC12` 实测性能**：
  - 菜单 / 初始设置：`frame time p50 16.48–16.88 ms`（**~60 fps**），`GPU p50 8.23–11.97 ms`，驻留内存 `1,398 MB`；
  - 城镇实机进局（`frame 35100–35700`，Docked 1080p）：
    - `frame time p50`：**`34.65 – 38.97 ms`**（**约 `26 – 29 fps`**，注：Switch 原版为 `30 fps`），`p95`: `62.65 – 64.95 ms`；
    - `GPU p50`：**`9.84 – 11.22 ms`**（`GPU busy 10.28 – 12.24 ms/frame`）——`Mali-G1-Ultra MC12` GPU 余量充足；
    - `NVN submit+present p50`：**`24.05 – 25.28 ms`**——当前帧率瓶颈在 CPU 侧回放提交，而非 Mali GPU；
    - 内存占用：`TOTAL PSS 3,575,984 KB`（**`3.41 GiB`**，`Native Heap 1.47 GiB` + `GL mtrack 1.52 GiB`，`resident 3,627 MB`，`2,206` 张纹理），距离 Android 17 的 8 GiB 进程上限仍有充足空间。
- **操控提示**：本作仅接收手柄输入（不响应纯触屏点击），需使用虚拟手柄 `2D` / `3D` 布局或外接手柄。

### S5 · 3D 游戏进局（Mali 路径）

- **测试游戏**：《宝可梦 剑 / Pokémon Sword》v1.3.2（`0100ABF008968000`，`v0` `.xci` `9.9 GB` + `v458752` 更新 `2.9 GB` + 2 项 DLC，Game Freak 引擎 / NVN，共 `41,516` 个着色器 / `101,375` 个 `spv/` 文件）。
- **构建与关键瓶颈突破**：
  - 首次全量构建 `[1/8]～[7/8]` 耗时 **`206 s`**（解包 `0:15` · 改写 `0:09` · 2 项 DLC `0:00` · 着色器拆分 `0:24` · **41,516 / 41,516 Vulkan 着色器翻译 `2:11`、0 失败** · NDK 宿主 `0:08`）。
  - **原版限制暴露**：原版 `pack_spv` 将 `spv.zip` 按未压缩 `ZIP_STORED` 写入（`2.83 GiB`），触及无 ZIP64 APK 的 `1.94 GiB` 上限导致 `[8/8]` 拒包。
  - **验证修复**（在隔离测试树 `engines/droidplay-core-s5` 上验证，原版 `GameStart.java` 零改动且通过 JDK 21 `test_gamestart_unpacks_the_packers_shaders`）：将 `spv.zip` 内部改为 `ZIP_DEFLATED`（`compresslevel=1`，实测 `32.4 s` 将 `2.83 GiB` 压至 **`0.88 GiB`**），外层 APK 改为 `ZIP_STORED` 避免二次压缩；最终 `[8/8]` 仅用 `37 s` 产出 **`948 MB` 独立 APK**（v3 验签通过）+ **`12.12 GiB` `.romfs`**（APFS 零拷贝克隆）。
- **USB 传输完整性发现与装机**：
  - 单次流式推送 `948 MB` APK 与 `12.12 GiB` `.romfs` 时，USB/ADB 链路实测出现静默字节错（长度不变但 SHA-256 失配，触发 `INSTALL_PARSE_FAILED_NO_CERTIFICATES`）；改为 **64 MiB 分片 + 逐片 SHA-256 校验重传** 后，APK 15/15 片一次过，`.romfs` 194 片以 **`36.0 MiB/s`（`344.7 s`）** 送达并自动重传修复了 **3 次**静默位错（Chunk 003 / 088 / 146）。
  - ColorOS `InstallGuideActivity` 确认安装成功；首次冷启 `GameStart` 仅用 **`26 s`** 解压全部 `101,375` 个压缩着色器并免手选挂载 `12.12 GiB` OBB 进游戏。
- **3D 实机进局实测（OPPO Find X10 · `Mali-G1-Ultra MC12`）**：
  - 画面核验：简体中文捏人、输入名字（软件键盘 Applet 正常唤起）并进入化朗镇室内 3D 场景，人物模型、家具光照、阴影、纹理与触控层渲染完整，无花屏/黑块/偏色；
  - 连续运行至 `frame 9600`（约 6 分钟），**`0` 条 `[RED]` 错误，`0` 次闪退**；
  - 首启管线编译：**`575` 条图形管线累计耗时 `8,416 ms`（`8.42 s`）**、`1,033` 个着色器模块 `43 ms`，其中 `219 / 219` 后台异步编译 + `67` 同步编译（`0 failed`）；
  - 3D 局内性能（`frame 9000–9600`）：
    - `frame time p50`：**`32.92 – 33.23 ms`**（**锁稳 `30 fps`**，与 Switch 原版一致），`p95`: `40.51 – 45.72 ms`；
    - `GPU p50`：**`16.36 – 22.55 ms`**（`GPU busy 17.07 – 20.38 ms/frame`）；
    - `NVN submit+present p50`：**`14.82 – 17.22 ms`**；
    - 内存占用：`TOTAL PSS 1,782,078 KB`（**`1.70 GiB`**，`resident 1,907 MB`，`456` 张纹理）。

### S6 · 同一棵树构建 Mac `.app`

- **构建命令**（复用 S2 的同一棵 `engines/droidplay-core` 与同一份 `v131072` 解包目录）：
  ```bash
  python3 tools/spike_run.py mac "<decompressed-nsp-dir>" -k "<prod.keys>" \
    --platform mac-app --bundle-id io.github.wufulin.castnx.macgame.0100a3501946e000 \
    --gpu none -o "$PWD/exports/spike-s6/OCTOPATH TRAVELER II.app" --progress lines
  ```
- **分阶段实测耗时**（总计 **`779 s` / 12 分 59 秒**）：
  - `extract`：复用 S2 缓存（跳过）；
  - `rewrite`：`2:00`；
  - `shader split`（含构建 Mac Oodle 宿主）：`0:39`（13,980 shaders）；
  - `Mac shaders`（`Apple metal 32023.922` 全量首次编译 13,980 份，无缓存）：`9:28`（13,980 / 13,980 就绪）；
  - `Mac host`：`0:00`；
  - `Mac app`（APFS 克隆打包 + ad-hoc 签名）：`0:37`，产出 **`7.6 GB`**（`CFBundleIdentifier = io.github.wufulin.castnx.macgame.0100a3501946e000`）。
- **本机运行验证（Apple M5 Pro，沙箱 `HOME` + `DM_SAVE` 完全隔离）**：
  - 次启管线预热 `837` 行在 15 线程下仅耗时 **`0.31 s`**（复用已缓存 `297` 条基线）；
  - `DM_NVN_SHOT` 实机捕获 `1920×1080` 渲染帧正常，无 `[RED]` 错误，`SIGTERM` 优雅退出码 `0`；
  - 实测性能：`GPU p50 5.63 – 5.87 ms`，`NVN submit+present p50 1.99 – 2.03 ms`（受后台窗口/初始界面垂直同步限制 `frame time p50 34.46 – 34.95 ms`）。
  - **结论**：同一棵 `droidplay-core` 树可同时产出 Android 独立 APK 与 macOS `.app` 并共用解包缓存，证明 ARM64 家族同源架构成立。

### S7 · Mac ↔ 手机存档往返

- **实现验证（直接作为 P0.3 原型）**：在隔离测试树 `engines/droidplay-core-s78` 中新增 `GameAppSaves.java` 并接入 `GameStart.java` 与 `Gamepad.java`，为独立游戏 APK 的暂停菜单 `≡` 补齐 `Export or import the save…`（导出至免权限 `Android/media/<pkg>/export/`，导入自 `Android/media/<pkg>/import/`，确认后安全退出并在下次 `GameStart` 加载 `libdmhost` 前完成自动备份 + `Saves.install` 原子换档）。
- **去程实测（手机 → Mac）**：
  - 在 Find X10 上运行 CastNX 版《歧路旅人 2》（`io.github.wufulin.castnx.game.t0100a3501946e000`），切换简体中文并保存至槽位 1（`22:14`），通过暂停菜单导出至 `Android/media/io.github.wufulin.castnx.game.t0100a3501946e000/export/latest.zip`（`75,166` 字节，内含 `MJSaveData1` `4.0 MB` + `MJSystemData` `12 KB` + `xattrs.tsv` + `README.txt`）。
  - `adb pull` 至 Mac 并解压入隔离存档目录 `engines/.spike-home/saves/0100A3501946E000/`，启动 S6 构建的 Mac `.app`：跳过初始设置，读取界面精准识别简体中文槽位 1（`赫巴兰多地区 · 卡纳尔布来因 · LV.1 卡斯蒂 · 22:14`），点击读取后直接进入卡纳尔布来因 1080p 实机画面。
- **返程实测（Mac → 手机）**：
  - 在 Mac `.app` 局内操控卡斯蒂于存档碑写出全新槽位 2（`MJSaveData2`，`3.8 MB`，`22:29`），打包为 `mac-roundtrip.zip`（`147,197` 字节）推入手机 `Android/media/io.github.wufulin.castnx.game.t0100a3501946e000/import/`。
  - 在手机端暂停菜单点「导入存档 → 确认导入并关闭」后冷启：实测自动生成导入前安全备份 `export/pre-import-0100A3501946E000-20261205-223416.zip`（`75,166` 字节），原子换档后手机端成功读取并进入卡纳尔布来因实机场景，**双向存档往返闭环通过**。

### S8 · 包名补丁后两款游戏共存

- **补丁配置（直接作为 P0.2 原型）**：
  - 包名前缀改为 `io.github.wufulin.castnx.game.t<tid16>`；
  - 签名密钥切换至私有 PKCS12 密钥 `castnx-user.p12`（`CN=CastNX User`，指纹 `278fea1e…`），不触碰 `~/.android/nxnative-debug.jks`；
  - `build_apk.py` 写入 `lib/arm64-v8a/*.so` 时改为 `ZIP_STORED`（配合 `zipalign -P 16`），保留 `extractNativeLibs="true"` 兼容 `libadrenotools`。
- **产物体积与 16 KB 对齐门禁（`python3 tools/spike_profile.py verify-apk`）**：
  - `OCTOPATH TRAVELER II.apk`（`356 MB`，重封 `46.2 s`）：`io.github.wufulin.castnx.game.t0100a3501946e000` — **4/4 `.so` `ZIP_STORED` + 16 KB 偏移对齐 PASS**（`0x1c000` / `0xb9c000` / `0xbf0000` / `0xc34000`）。
  - `Pokémon Sword.apk`（`956 MB`，重封 `79.1 s`）：`io.github.wufulin.castnx.game.t0100abf008968000` — **4/4 `.so` `ZIP_STORED` + 16 KB 偏移对齐 PASS**（`0x2c000` / `0xbac000` / `0xc00000` / `0xc44000`）。
- **同机安装验证（OPPO Find X10 · Android 17 / ColorOS V17.0.0）**：
  - 经 64 MiB 分片校验推送（0 重传）并先后 `pm install -r`，均返回 `Success`，无 `DUPLICATE_PERMISSION` 或 `CONFLICTING_PROVIDER`；
  - `pm list packages` 实测四包并存：`io.github.wufulin.castnx.game.t0100a3501946e000`、`io.github.wufulin.castnx.game.t0100abf008968000` 以及原版两包 `org.nxnative.game.*` 全部共存互不干扰。
  - 额外捕获 ColorOS 安装确认超时错误码：`Failure [-99]`（输入 P1.6 失败恢复卡片精准提示「安装确认超时或已取消」+ `[重新安装]`）。

---

## 4. 闸门 G1 结论

- 结论：**✅ Phase S 全部 8/8 项（S1～S8）及闸门 G1 全部通过，正式放行进入 Phase P0！** 路线 B′（基于锁定版本 `droidplay-core` + 补丁队列，同时覆盖 OPPO Find X10 `Mali-G1-Ultra MC12` 与 Apple Silicon Mac）已获完整端到端真机闭环验证，且 P0.2 / P0.3 的核心补丁原型均已在真机上跑通。
- 发现的上游/工程风险项（已沉淀上游 PR 或输入 P0/P1 实施）：
  1. **上游 Bug（已提交 PR #564）**：`scripts/build_android_from_nsp.py:1920` 在 `fam = unpack(fam)` 后未刷新 `have = bi.nsp_versions(fam)`，导致含更新包的 `.nsz` 组合直接失败。已附上回归测试并提交上游 PR：[enjoyerofslop/droidplay-core#564](https://github.com/enjoyerofslop/droidplay-core/pull/564)（114/114 通过）。
  2. **独立 APK 超 2 GiB 着色器上限突破（已提交 PR #565 + 纳入 P0.3）**：原版 `pack_spv` 未压缩 `spv.zip`，导致《宝可梦 剑》（`2.83 GiB`）等大作无法用 `--game-apk` 打包。改为 `spv.zip` 内部 `ZIP_DEFLATED(level=1)` + 外层 APK `ZIP_STORED` 后体积缩至 `0.88 GiB`（3.2×），已提交上游 PR：[enjoyerofslop/droidplay-core#565](https://github.com/enjoyerofslop/droidplay-core/pull/565)（JDK 21 全量 113/113 零跳过通过 + Find X10 真机验证）。
  3. **USB/ADB 大文件传输静默损坏防护（输入 P1.4 `AdbClient` 硬要求）**：在 macOS `adb 37.0.1` + Find X10 USB 链路上，单次推送 `948 MB` APK 与 `12.12 GiB` `.romfs` 均实测出现长度一致但 SHA-256 失配的静默位错。CastNX 的 `AdbClient` 必须强制走 **分片 + 逐片 SHA-256 校验重传**（APK 推送到 `/data/local/tmp` 校验后再 `pm install -r`；`.romfs` 校验后直接落入 `Android/obb/<pkg>/main.<ver>.<pkg>.obb`）。
  4. **OBB 免手选寻址与暂停菜单存档闭环（已在 S7 原型验证，直接沉淀为 P0.3）**：Android 17 / ColorOS V17.0.0 允许 `adb` 直接写入 `/sdcard/Android/obb/<pkg>/main.1.<pkg>.obb` 且原版 `GameStart.java` 自动挂载；`GameAppSaves.java` 在独立 APK 暂停菜单里实现 `Android/media/<pkg>/{export,import}` 双向导出/导入、自动导入前备份与 `GameStart` 冷启前原子换档，真机双向读档已闭环。
  5. **ColorOS 安装确认超时错误码（输入 P1.6）**：ColorOS `InstallGuideActivity` 无人确认超时返回 `Failure [-99]`，进度页失败恢复卡片可直接映射到「手机端安装确认超时或已取消」+ `[重新安装]`。
  6. **工具链缺项（输入 P1.3）**：`droidplay-core --check` 未检测 `nsz>=5.0`，但社区常见 `.nsz`/`.xcz` 格式必须预装 `nsz`；同时 P1.4 预检需把 `.nsz` 解压空间（约 2.5× 压缩包体量）纳入本机剩余空间估算。
  7. **16 KB 对齐细节（已在 S8 原型验证，直接沉淀为 P0.2）**：`build_apk.py` 写入 `.so` 改为 `ZIP_STORED` + `zipalign -P 16`（同时保留 `extractNativeLibs="true"` 兼容 `libadrenotools`），已实测通过 `spike_profile.py verify-apk` 与 Android 17 真机安装运行。
