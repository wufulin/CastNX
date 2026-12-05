# 01 · Android 平台（路线 B）纯 C 原生直编独立 APK 攻坚方案

> **目标定位**：直接基于 `nxnative` 纯 C 架构扩展 `dm/android/` 原生宿主与 **NVN/NVN2 → Vulkan** 直连层，吸收社区先行项目（`enjoyerofslop/droidplay-core`、`shirai91/nx2android`、`mamcjr/Swap2-Native` / `Raphix91/BananaNative` 以及 `jhaizhou-ops/S2Arm/android`）的成熟解法与踩坑经验，在 macOS 上通过**免 JDK / 免 Gradle 的纯 Python `mkapk.py` 管线**一键编译产出**每款游戏独立的 `.apk` + 数据包**。

---

## 一、开源先行项目对标与可吸收技术资产清单

动手前先站在前人肩膀上，明确各开源项目的核心长板与拿来主义边界：

| 开源参考项目 | 核心技术亮点 | OmniNX 吸收与改进点 |
|---|---|---|
| **`enjoyerofslop/droidplay-core`**<br>*(原 `droidnative`)* | 直接从 `nxnative` 分支演化：`scripts/build_android_from_nsp.py`、`dm/android/compat`（Darwin→Android Bionic 兼容头）与 `dm/android/gfx_vk.c`（NVN→Vulkan 纹理、Draw、Compute、Transform Feedback 回放） | **直接对标宿主与构建脚本骨架**：沿用其 `dm/android/` 目录划分思路，将其与上游 `nxnative` 代码解耦为独立扩展模块，避免写死旧版 `nxnative` 无法同步新游戏 Profile |
| **`shirai91/nx2android`** | 1. **`dm/android/apk/mkapk.py`**：免 Java / 免 Gradle / 免 Android SDK，纯 Python 直接拼装资源并完成 APK V2 签名；<br>2. NDK 轻量编译 `build.py`（自动注入 `game_profile.h` + `android_profile.h`） | **直接吸收无感打包方案**：玩家 Mac 上只需一份自动下载的精简版 Android NDK（`clang` + `ld.lld`）与 `adb`，彻底砍掉数 GB 的 Android Studio / JDK / Gradle 依赖 |
| **`Raphix91/BananaNative`** & **`mamcjr/Swap2-Native`** | 1. 率先在骁龙旗舰机跑通 **Switch 2（NVN2）** 着色器 SPIR-V 翻译与描述符映射；<br>2. 落地 `libadrenotools` + `adreno_binder_compat.c` 免 Root 动态加载 Mesa Turnip 驱动 | **吸收 Switch 2 NVN2 兼容与 Turnip 加载链**：内置 `adreno_binder_compat` 修复 Android 14/15/16 上外挂 Turnip 驱动偶发的图形崩溃 |
| **`jhaizhou-ops/S2Arm/android`**<br>*(本地已有完整源码可查)* | 1. 严谨的 Bionic `pthread` TLS 槽位双键自检探针（`native/tsd.c`）；<br>2. `memfd` + `mremap(old_size=0)` 共享内存别名与 39 位低地址预留；<br>3. H.264 NAL 尾部 `0x03` 防竞争预检、按位放松 Pass 等待、BC 纹理 Compute 解码（`nvn_vk_bcdec.c`） | **直接参考其工程级健壮性与测试门禁设计**：用运行时真值探测代替硬编码结构体偏移，补齐非骁龙（天玑 Mali / 原厂驱动）兜底路径 |

---

## 二、目标设备分级策略（Hardware Tiers）

Android 生态碎片化严重，必须在架构与 UI 上明确分级策略（不在启动前盲目封杀，但在 UI 与启动失败页给出清晰硬件诊断）：

| 等级 | 硬件与系统配置 | 图形与纹理路径 | 预期表现 |
|---|---|---|---|
| **Tier S（主力推荐）** | **骁龙 8 Gen 2 / 8 Gen 3 / 8s Gen 3 / 8 Elite**（Adreno 740 / 750 / 830），12GB+ RAM，Android 14+ | **Mesa Turnip 驱动（`libadrenotools` 加载）** 或新版原厂驱动；硬件直通 **BC1–BC7 + ASTC** | 兼容度最高、帧率稳、发热低，通吃 Switch 1 大作与已适配 Switch 2 游戏 |
| **Tier A（兼容支持）** | **骁龙 8+ Gen 1 / 870 / 7+ Gen 2/3**（Adreno 6xx/7xx），8GB–12GB RAM，Android 13+ | 优先挂载 **Turnip 驱动**；8GB 内存机型自动开启纹理 Mip 降级与文件后备内存策略 | 中小型 3D 与独立游戏满帧，大型开放世界需开降内存开关 |
| **Tier B（尽力支持）** | **天玑 9000 / 9200 / 9300 / 9400**（Mali / Immortalis）或三星 Xclipse，Android 14+ | 禁用 `adrenotools`，走原厂 Vulkan 1.1+ 驱动 + **GPU Compute `nvn_vk_bcdec` 实时解码 BC 纹理** | 渲染开销高于骁龙，部分依赖桌面级 Vulkan 扩展的游戏会有画面瑕疵，UI 明确标注「Mali 实验兼容」 |
| **不支持（启动具名提示）** | 32 位系统、小于 6GB RAM、或仅支持 Vulkan 1.0 的老旧 GPU | 初始化 `VkDevice` 时校验失败，弹出可读中文诊断页 | 明确告知缺哪项硬件能力，不静默闪退 |

---

## 三、端到端构建流水线（`build_android_from_nsp.py`）

```mermaid
flowchart LR
    A["1. 解包与归一化\nnx_extract 解 NSP/XCI/NSZ/NUP\n提取 ExeFS + control.nacp + 图标"] --> B["2. RomFS 镜像构建\n生成或复用 romfs.img\n(小游戏可选内嵌 APK)"]
    B --> C["3. NSO 静态指令改写\npatch_nso / rewriter\n目标: android-arm64 ABI"]
    C --> D["4. 着色器离线翻译\ndmsh_xlate -> SPIR-V\nspv_android_fixup 打包"]
    D --> E["5. NDK 宿主链接\nclang + ld.lld (16KB 对齐)\n链入 game_profile.h -> libomninx_game.so"]
    E --> F["6. 免 Gradle 封装 APK\nmkapk.py 注入包名/游戏名/图标\n打包预编 DEX 壳 + Turnip 加载器"]
    F --> G["7. V2/V3 持久化签名\n纯 Python 签入用户专属 Keystore\n输出 <GameName>.apk"]
    G --> H["8. ADB 自动部署 (可选)\nadb install -r 装 APK\nadb push romfs.img 至 media 目录"]
```

---

## 四、六大底层核心模块详细技术设计

### 模块 1：NSO 静态改写器 `android-arm64` 目标适配

Switch NSO 与 Android `arm64-v8a` 虽然同为 AArch64 指令集，但存在 4 处 ABI 级差异必须在改写期根治：

1. **TLS（线程局部存储）寄存器冲突**：
   - Switch Horizon 游戏代码大量执行 `mrs xN, tpidrro_el0`（读取线程专属 TLS 区的命令缓冲、errno 与线程句柄）及 `mrs xN, tpidr_el0`。
   - Linux/Android Bionic 将 `tpidr_el0` 指向 Bionic 内部 `bionic_tls` / `pthread_internal_t`，且用户态无权写 `tpidrro_el0`（或内核用于它途）。
   - **解法**：
     - 改写器扫描所有读写 `tpidrro_el0` / `tpidr_el0` 的指令，改写为跳转到宿主内联快速存取桩 `__dm_tls_get` / `__dm_tls_set`。
     - **严禁硬编码 Bionic TLS 结构体偏移**（不同 Android 版本和厂商 ROM 会改动偏移）！借鉴 `S2Arm/android/native/tsd.c` 的**运行时双键探针法**：进程启动时调两次 `pthread_key_create` 分配两个真实 key，写入魔数后扫描当前 `mrs tpidr_el0` 基址附近的槽位偏移并互相交叉验证；验证通过后，跳板仅需 **2 条指令**（`mrs xN, tpidr_el0` + `ldr xN, [xN, #verified_offset]`）即可实现零函数调用开销的原生级 TLS 读取！验证不通过则自动回退标准 `pthread_getspecific`。
2. **栈指针（SP）与信号栈安全（`android-sp-safe`）**：
   - 部分 Switch 游戏会临时将 `sp` 用作普通基址或留出非 16 字节对齐窗口；而在 Android Linux 上，一旦此时触发 `SIGSEGV`（用于 GPU 内存写追踪），内核若在当前 `sp` 压入信号帧会直接杀死进程！
   - **解法**：宿主每一个线程创建时**强制通过 `sigaltstack` 绑定独立的 64KB 备用信号栈**，所有 `sigaction` 一律带上 `SA_ONSTACK`；同时改写器对修改 `sp` 的异常序列做安全对齐保护。
3. **ARMv8 弱内存序自旋锁与无锁队列加固**：
   - 骁龙 Oryon（8 Elite）与 Cortex-X4/X925 大核乱序执行极其激进，原版 Switch（Cortex-A57）上侥幸不崩的无屏障 `ldxr`/`stxr` 自旋锁在旗舰安卓芯上必现偶发死锁或踩内存。
   - **解法**：改写期按指令形态全局升级：取锁 `ldxr` → `ldaxr`（补 acquire 语义），独占发布 `stxr`/`stxp` → `stlxr`/`stlxp`（补 release 语义），原地置位 bit 15，零指令膨胀。
4. **`svc` 系统调用与 SDK 符号跳板**：
   - 将所有 `svc #0x00..0x7F`（Horizon 内核调用）原位改写为跳向 `dm/host/hle_svc.c` 分发入口，与 Apple 端 100% 共用同一套 SVC 表。

---

### 模块 2：`dm/android/compat` —— Linux/Bionic 虚拟内存（VAMM）与兼容层

新建 `engine-ext/android/compat/`，补齐 `nxnative` 原本依赖 macOS Darwin 的底层原语：

1. **39 位虚拟地址沙箱与 4KB / 16KB 双页大小兼容**：
   - Android `arm64-v8a` 默认启用 39 位（512 GiB）或 48 位虚拟地址空间，且 Bionic 动态链接器启用了高强度 ASLR。
   - **启动首件事**：在加载重型驱动前，用 `mmap(hint, size, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0)` 在 39 位上限以下一次性圈定连续的 Guest 地址池（Heap / Alias / Code 区，通常 8 GiB～32 GiB 虚拟保留区，不占物理 RAM）。
   - **Android 15+ 16KB 页大小硬核兼容**：
     - Google 自 Android 15 起在新旗舰机（如 Pixel 9/10、部分骁龙 8 Elite 机型）支持并推进 16KB OS 页大小（`getpagesize() == 16384`）。
     - 编译期：`ld.lld` 强制加 `-Wl,-z,max-page-size=16384` 且 `mkapk.py` 按 16KB 边界无压缩对齐 ZIP 内的 `.so`。
     - 运行期：像 Apple Silicon（同为 16KB 页！）一样复用 `nxnative` 已有的 **16KB 页粒度对齐与子页软件兜底逻辑**——这也是从 `nxnative`（原生为 Apple 16KB 页设计）移植到 Android 15+ 的天然巨大优势！
2. **零拷贝共享内存与内存别名（替代 Apple `mach_vm_remap`）**：
   - Switch 游戏（尤其是 `nvdrv` 显存池与音频环形缓冲）频繁把同一段物理内存映射到两个不同的虚拟地址。
   - Android 实现：优先使用 Linux `memfd_create("omninx_ram", MFD_CLOEXEC)`（API 30+ 原生支持，或 `ASharedMemory_create`）创建物理内存后备 fd，主区与别名区分别 `mmap(MAP_SHARED, fd, offset)`；对于匿名映射动态别名，使用 Linux 专属 `mremap(src_addr, 0, size, MREMAP_MAYMOVE | MREMAP_FIXED, dst_addr)`。
3. **与 Android ART 和谐共处的 `SIGSEGV` 写追踪（防闪退关键！）**：
   - Android APK 进程内存在 ART 虚拟机（处理 NullPointerException 隐式空指针检查也靠拦截 `SIGSEGV`！）。如果 C 层粗暴直接调 libc 原始 `syscall(__NR_rt_sigaction)` 抢走 `SIGSEGV`，会导致 Java 层偶发离奇崩溃！
   - **铁律**：一律调用 Bionic 标准 `sigaction(SIGSEGV, &sa, &old_sa)`（让 Android `libsigchain` 自动挂接信号链）；在我们的信号处理函数里，先查故障地址 `info->si_addr` 是否落在我们的 Guest VAMM 监控区间内：
     - **是**：解除页写保护、标记 GPU 纹理/缓冲脏位，立刻返回恢复执行；
     - **否**：若不是 Guest 越界，则**原样转发给 `old_sa`** 交还 ART 处理！

---

### 模块 3：`dm/android/gfx_vk` —— NVN / NVN2 → Vulkan 直连后端

Apple 端走的是 `hle_nvn.c` → `nvn_mtl.m`（Metal）；Android 端对接同一套 `hle_nvn.c` 前端，新建 `gfx_vk/` 后端：

1. **着色器直通管线（免 `SPIRV-Cross` 二次耗损）**：
   - `nxnative` 的 `dmsh_xlate` 将 Maxwell / Ampere（Switch 2）GPU 机器码直接反编译为 **SPIR-V**。
   - Android 离线出包阶段新增 `spv_android_fixup`：
     - 修补 Vulkan 1.1 移动端限制（如拆解部分驱动不支持的几何/细分特性、处理 `D24_UNORM_S8_UINT` 在 Adreno/Turnip 与 Mali 上的格式回退 `D32_SFLOAT_S8_UINT`）；
     - 保留 Switch 2 `nvn2.c` 扩展指令与无绑定纹理池映射（对齐 `Swap2-Native` / `S2Arm` 方案）。
   - 出包阶段将全部修补后的 SPIR-V 与 PSO 描述清单（聚合 `nxnative` `dm/games/<tid>/pso_manifest.tsv`）打包为紧凑索引文件 `shaders.vkpack`，首启进游戏后台多线程预热 `VkPipelineCache` 并持久化到手机闪存，实现**第二次启动零编译卡顿**。
2. **纹理压缩与格式转换双引擎**：
   - 探测 `VkPhysicalDeviceFeatures.textureCompressionBC`：
     - **支持（骁龙挂载 Turnip 驱动或部分新驱动）**：BC1～BC7 纹理零拷贝直传 GPU，性能与画质满分；
     - **不支持（天玑 Mali / 旧版原厂 Adreno）**：自动启用内置 Vulkan Compute Shader 解码器（`nvn_vk_bcdec`），在纹理上传 CommandBuffer 中用 GPU 算力毫秒级解压为 `R8G8B8A8` 或转码，彻底告别 CPU 软解掉帧！
3. **呈现与帧率步进（WSI & VSync）**：
   - 对接 `VK_KHR_android_surface`（`ANativeWindow`），处理手机横屏旋转预变换（`preTransform` 硬件旋转免系统合成器二次拷贝掉功耗！）；
   - 使用 Android `AChoreographer` 驱动帧节拍，配合 Android `ADPF`（Android Dynamic Performance Framework `APerformanceHintManager`）向系统内核上报每帧目标耗时，防止大核被手机温控误降频（对应苹果端防 App Nap 机制）。

---

### 模块 4：`libadrenotools` + Mesa Turnip 驱动管理器

骁龙手机玩 Switch 原生移植，**Turnip 驱动是决定神作能否满帧不花屏的灵魂组件**：

1. **编译集成**：在 `engine-ext/android/third_party/libadrenotools` 引入 `libadrenotools` + `liblinkernsbypass` + `adreno_binder_compat`（兼容 Android 14~16 SELinux 与灰名单限制）。
2. **驱动加载优先级**：
   - 启动 `vkCreateInstance` 前读取该游戏的驱动配置：
     1. 用户在手机端四指菜单中手动指定的自定义 `.adpkg` / `.zip` 驱动包；
     2. macOS 出包时随包附带的推荐稳定版 Turnip 驱动（出包抽屉可勾选「随包附带骁龙 Turnip 推荐驱动」）；
     3. 系统原厂 Vulkan 驱动（自动检测非 Adreno 芯片如天玑 Mali 时强制走此项，绝不误调 `adrenotools` 导致 dlopen 崩溃）。

---

### 模块 5：Android NDK 多媒体、输入与游戏内四指悬浮菜单

由于产物是**独立 `.apk`**（没有外部模拟器壳包裹），每款编译出的游戏 APK 自身必须自带丝滑的交互设施：

1. **低延迟音频（`hle_audio_android.c`）**：基于 NDK `AAudio`（`AAUDIO_PERFORMANCE_MODE_LOW_LATENCY`），注册 `AAudioStream_dataCallback` 零分配混音，并监听耳机插拔/蓝牙断开回调自动无缝重建流（防止切蓝牙耳机后静音或崩）。
2. **硬解过场动画（`hle_movie_android.c`）**：基于 NDK `<media/NdkMediaCodec.h>` 硬解 H.264 / VP9 / AV1 视频帧直出硬件 Buffer 转 Vulkan 纹理；内置 H.264 RBSP 尾部 `0x03` 字节容错预检与 `libvpx`/`dav1d` 软解回退，彻底根治安卓常见的“片头播片黑屏/粉屏”。
3. **全功能输入与触屏虚拟手柄**：
   - 物理手柄：原生识别 Xbox、PS DualSense、Switch Pro 及主流 Type-C 拉伸手柄（盖世小鸡、八位堂、雷蛇骑仕），支持连接外设时**自动渐隐触屏虚拟按键**。
   - 触屏虚拟按键：复刻 `NX2Apple` iOS 备受好评的半透明圆润键帽 + **原地双指缩放/拖拽布局编辑器**（布局保存在游戏自身 SharedPreferences）。
4. **游戏内快捷齿轮菜单（右上角微标 ◉ 或四指轻点呼出）**：
   - 顶栏一行极简监控：`60 FPS · 3.4 GB · 38°C`（可开关）
   - 快捷开关：**GPU 驱动切换（系统原厂 ↔ Turnip 驱动导入）**、**内部分辨率（0.75x / 1.0x / 1.5x）**、**金手指实时开关面板**、**编辑虚拟按键布局**、**导出存档 / 分享崩溃诊断日志**。

---

### 模块 6：免 JDK / 免 Gradle 的纯 Python `mkapk.py` 独立 APK 打包器

这是让 macOS 用户获得“S2Arm 级丝滑体验”的关键工程设计——**绝不让玩家去装几个 GB 的 Android Studio！**

1. **引擎内置预编译壳资产（随 OmniNX 发行版附带，仅约 2 MB）**：
   - `apk_template/classes.dex`：极薄的纯 Android SDK Java 启动壳（仅包含 `GameActivity`、`SurfaceView`、文件选择器导入驱动/金手指、悬浮菜单 UI 与 `NativeBridge` JNI 声明，编译期校验 JNI 哈希防错配）。
   - `apk_template/AndroidManifest.bin.tmpl` & `resources.arsc.tmpl`：预编译二进制资源模板。
2. **macOS 用户机出包过程（秒级合成）**：
   - **第 1 步（C 交叉链接）**：调用自动下载的精简版 Android NDK `aarch64-linux-android34-clang` + `ld.lld`，将预编好的宿主静态库 `libomninx_host_android.a` + 当前游戏的改写产物与 `game_profile.o` 链接为 `libomninx_game.so`（带 `-Wl,-z,max-page-size=16384`）。
   - **第 2 步（二进制 Manifest 注入）**：`mkapk.py` 用纯 Python 二进制 AXML 修改器，将包名改为 `org.omninx.game.<tid16_lower>`，应用显示名称改为游戏真实中文/英文名（如 `塞尔达传说 织梦岛`），写入 `game_mode_config.xml` 让手机系统识别为高性能游戏模式。
   - **第 3 步（自适应图标生成）**：将从 Switch `control.nacp` 提取的 `256×256` 游戏封面自动裁切生成 Android Adaptive Icon（前景 + 模糊氛围背景），桌面图标颜值拉满。
   - **第 4 步（16KB 对齐 ZIP 封装 + V2/V3 签名）**：
     - 将 `.so` 按 **16384 字节（16KB）页对齐、`ZIP_STORED`（不压缩，允许 Android `dlopen` 直接 `mmap` 免解压占双倍闪存！）** 写入 APK；
     - 用纯 Python 实现的 **APK Signature Scheme v2 + v3**（基于 `cryptography` 或轻量内置 ECDSA/RSA 模块，零 Java `apksigner` 依赖！）使用用户专属持久化密钥 `omninx-user.p12` 完成签名。
3. **ADB 一键直装与大数据包直推**：
   - 自动执行 `adb -s <serial> install -r "<GameName>.apk"`；
   - 自动创建 `/sdcard/Android/media/org.omninx.game.<tid16_lower>/` 并将复用的 `romfs.img`（及可选 DLC `aoc/`、Turnip 驱动包）高速 `adb push` 到位（显示实时 `MiB/s` 进度条），完成后可一键在手机端拉起游戏！

---

## 五、前人踩坑避坑总表（Top 12 必防深坑）

我们在设计期提前将 `droidplay-core`、`nx2android`、`BananaNative` 与 `S2Arm` 踩过的最痛的 12 个坑列为编码门禁：

| # | 经典深坑现象 | 根本原因 | OmniNX 架构级根治方案 |
|---|---|---|---|
| **1** | Android 15/16 新旗舰机安装后直接提示“应用与设备不兼容”或 `dlopen` 秒崩 | 新机开启 **16KB OS 页大小**，而 `.so` 按默认 4KB ELF 段对齐或 ZIP 内 `.so` 未按 16KB 对齐 | 链接器强绑 `-Wl,-z,max-page-size=16384`，`mkapk.py` 强制 `ZIP_STORED` + 16384 字节对齐，加自动化门禁 `verify_16k.py` |
| **2** | 游戏跑几秒随机报 `java.lang.NullPointerException` 或无故 `SIGSEGV` 闪退 | C 层直接系统调用覆盖了 ART 虚拟机的 `libsigchain` 信号处理链，或信号打在被游戏改乱的 `sp` 上 | 严禁绕过 Bionic `sigaction`；非 VAMM 地址一律沿着 `old_sa` 链式转交；每个宿主线程强制配 64KB `sigaltstack` + `SA_ONSTACK` |
| **3** | 换个品牌手机（如小米 HyperOS / vivo OriginOS）开局即崩在 TLS 读取 | 硬编码了 AOSP 某版本的 `pthread_internal_t` 偏移，厂商 ROM 改了结构体 | 采用启动期双 `pthread_key_create` 魔数扫描自检法动态定位 TLS 槽偏移，失配自动回退 `pthread_getspecific` |
| **4** | Android 14+ 游戏读不到外部的 `romfs.img`，或者弹讨厌的“所有文件访问权限”被国产系统拦截 | 把数据包放在 `/sdcard/OmniNX/` 根目录需要申请高危 `MANAGE_EXTERNAL_STORAGE` 权限 | 统一放在 `/sdcard/Android/media/org.omninx.game.<tid16>/`（`getExternalMediaDirs()`）：**App 自身读写完全免任何权限**，且电脑 MTP / 文件管理器 / `adb push` 全都能直接访问！ |
| **5** | 天玑（Mali GPU）手机或没装 Turnip 的骁龙机一进 3D 画面全黑/花屏/闪退 | 移动原厂驱动不支持桌面级 `BC1–BC7` 纹理硬件解码，或误调了骁龙专属 `libadrenotools` | 启动时先读 `VkPhysicalDeviceProperties.vendorID`（`0x5143` 才是高通 Adreno！非高通严禁加载 Turnip）；无硬件 BC 支持时自动无缝切 `nvn_vk_bcdec` Compute Shader 解码 |
| **6** | 手机锁屏再亮屏，或切后台回微信再切回游戏必黑屏死机 | Android `SurfaceView` 销毁重建了 `ANativeWindow`，而 Vulkan `VkSwapchainKHR` 仍向旧 Surface 提交触发 `VK_ERROR_SURFACE_LOST_KHR` | 渲染线程严格监听 `surfaceDestroyed` 暂停提交，待 `surfaceCreated` 用新窗口句柄热重建 `VkSwapchainKHR` 与 `VkSurfaceKHR`，不销毁 `VkDevice` 与显存池 |
| **7** | 大型开放世界游戏（如王泪/异度）在 8G/12G 手机上初始化 VAMM 虚拟地址报 `ENOMEM` | 晚于 Vulkan 驱动和 ART 预留地址，39 位低地址空间已被碎片化打散，拿不到连续 16GB 区间 | 在 `JNI_OnLoad` 最早期（任何图形驱动加载前）立即完成 39 位低地址 `PROT_NONE` 占位保留 |
| **8** | 玩 5 分钟后从 60 帧暴跌到 22 帧，且单核跑满发热严重 | 1. 游戏忙等自旋锁空转烧核；<br>2. 渲染线程被 Android 调度器塞进小核（能效核） | 1. 改写器识别忙等循环注入 `yield`/短暂退避；<br>2. 接入 Android `ADPF` 性能提示 + 按 CPU 容量绑定大核亲和性 |
| **9** | 横屏游玩时画面虽然正常，但比同类模拟器多耗电 15%～20% | Vulkan Swapchain `currentTransform` 写死 `IDENTITY`，导致手机系统 SurfaceFlinger 每帧用 DPU/GPU 额外旋转 90° | 在 Present Pass 着色器末尾直接乘以 `preTransform` 旋转矩阵，让 Swapchain 原生输出匹配物理屏幕朝向，触发硬件直通合成（HWC Overlay） |
| **10** | 片头 Logo 或 CG 播片粉屏、绿屏或直接卡死 | 游戏传给 `nvdec` 的 H.264 码流 NAL 末尾带规范允许的 `0x03` 防竞争尾字节，部分手机硬解器报错退出 | 送入 `AMediaCodec` 前做轻量 NAL 规范化预检，硬解报错时当场平滑切软解兜底，绝不卡死主进程 |
| **11** | 每次更新 OmniNX 重编 APK，覆盖安装时安卓提示“签名不一致，须先卸载”，导致玩家几十小时存档被连根清掉 | 每次打包用了临时随机证书，或换机器用了公开固定 debug.keystore 撞包 | 首次启动在 `~/Library/Application Support/OmniNX/config/keystore/` 生成唯一持久化 `omninx-user.p12`（支持备份导出），确保玩家所有游戏终生同签名无缝覆盖升级！ |
| **12** | OpenGL 老游戏（部分独立游戏与早期移植作）在安卓上人物贴图缺失或多线程渲染闪退 | 漏了非正方形分块 ASTC（如 `6×5`、`10×8`）格式映射，以及 GL 多上下文并发状态竞争 | 补齐全部 14 种标准 ASTC block 尺寸映射表，并在宿主 GL→VK 层加每上下文互斥保护 |
