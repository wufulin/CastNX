# 03 · OmniNX 分阶段工程实施计划与任务拆解清单（WBS）

> **执行原则**：先稳底座与界面契约，再逐层点亮 Android 纯 C 原生链路；每一阶段都有独立可运行、可自动化回归的交付物与门禁，绝不闭门写几个月才第一次联调。

---

## 一、总体里程碑路线图（Phase 0 → Phase 4）

```mermaid
flowchart LR
    P0["Phase 0 (2~3天)\n基线迁移与品牌隔离\n跑通 Mac/iOS 原有引擎"] --> P1["Phase 1 (5~7天)\nS2Arm 风主机 UI 重构\n+ 底部折叠调优抽屉"]
    P1 --> P2["Phase 2 (7~10天)\nAndroid NDK 自动工具链\n+ Bionic VAMM & 改写器"]
    P2 --> P3["Phase 3 (10~14天)\nNVN/NVN2 -> Vulkan 直连\n+ Turnip 驱动与纹理解码"]
    P3 --> P4["Phase 4 (5~7天)\n免 Gradle mkapk.py 签名\n+ 四指悬浮菜单 & 真机验收"]
```

---

## 二、逐阶段任务拆解（精确到目录、文件与验收门禁）

### Phase 0：工程基线导入与品牌/数据彻底隔离

**阶段目标**：基于本地 `NX2Apple` 与最新 `nxnative`（`d75d5dce`）建立干净可编译的 `OmniNX` 代码基线，与本机原版 `NX2Apple`、`S2Arm` 实现 100% 物理隔离。

| 任务 ID | 工作内容 | 关键文件落点 | 验收判据（Definition of Done） |
|---|---|---|---|
| **F0.1** | 建立单点品牌配置，隔离 Bundle ID、应用名、环境变量前缀与数据根目录 | `frontend/Sources/OmniCore/BrandConfig.swift`<br>`tools/brand_config.py` | 全仓 grep 不存在硬编码写入 `NS Port Builder` 或 `org.nxnative.NSPortBuilder` 的路径 |
| **F0.2** | 迁移 `tools/engine.py` 并升级 `.upstream-ref` 至最新 `nxnative`（447+ 款 Profile），拆分 `patches/apple/` 与 `engine-ext/android/` 挂载机制 | `.upstream-ref`<br>`tools/engine.py`<br>`patches/series` | `python3 tools/engine.py sync` 与 `python3 tools/engine.py check` 零冲突全绿通过 |
| **F0.3** | 迁移 SwiftPM 四层包结构（`OmniCore` / `OmniModel` / `OmniUI` / `OmniNX`）及 iOS 共享壳工程，确保 Mac 与 iOS 原有构建能力完好 | `frontend/Package.swift`<br>`shell/` | `swift test --package-path frontend` 全绿；所有 Swift 文件 `< 800` 行 |

---

### Phase 1：macOS 主机风极简界面 + 折叠调优抽屉落地

**阶段目标**：按你审核确认后的 [`02-ui-ux-design-spec.md`](02-ui-ux-design-spec.md) 与交互原型，完成桌面端全面换装——主干如 S2Arm 般丝滑零配置，抽屉完整保留多引擎特调王牌。

| 任务 ID | 工作内容 | 关键文件落点 | 验收判据（Definition of Done） |
|---|---|---|---|
| **F1.1** | 落地 `LauncherTheme` 视觉 Token、系统毛玻璃分层、无句号精简文案规范与手柄/键盘焦点引擎 | `OmniUI/LauncherTheme.swift`<br>`OmniUI/PadControls.swift` | 120Hz 滚动零掉帧；方向键、肩键 `LB/RB`、扳机 `RT` 全界面可操作 |
| **F1.2** | 重写单页主机风 `LauncherView+Home`：横向缩放封面画廊、`HomeBackdrop` 海报淡入、内联伸缩拼音/中文搜索、拖入文件按 `TitleID` 自动归并本体/更新/DLC | `OmniNX/LauncherView+Home.swift`<br>`OmniNX/HomeBackdrop.swift`<br>`OmniNX/HomeSearchControl.swift` | 拖入混乱混合目录可自动合并为单张游戏卡；切换游戏背景过渡平滑 |
| **F1.3** | 实现 `ExportView` 一键多端出包页（Mac / iOS / Android 三张多选大卡）+ 默认折叠的 **`EngineTuningDrawer`（引擎与高级调优抽屉）** | `OmniNX/ExportView.swift`<br>`OmniNX/EngineTuningDrawer.swift`<br>`OmniCore/ExportPlan.swift` | 新手 2 次点击即可启动多端构建；选中王泪/时之笛/马车世界时抽屉折叠摘要自动提示对应特调引擎 |
| **F1.4** | 实现 `ExportSessionView` 里程碑 ETA 进度页，以及 `WelcomeOnboardingSheet`、`GameSettingsSheet`（三端存档互推）、`FreeSpaceSheet`（存档加锁保护）、`GlobalSettingsSheet` | `OmniNX/ExportSessionView.swift`<br>`OmniNX/GameSettingsSheet.swift`<br>`OmniNX/FreeSpaceSheet.swift` | 多平台连续构建共享一次解包；空间清理页「游戏存档」强制锁定不可误删 |

---

### Phase 2：Android 免 Studio 工具链与纯 C 宿主 / 改写器点亮

**阶段目标**：打通玩家无感工具链配置，并在 Android `arm64-v8a` 上跑通不带重图形渲染的纯 C 改写模块装载、TLS、虚拟内存与文件系统自检探针 APK。

| 任务 ID | 工作内容 | 关键文件落点 | 验收判据（Definition of Done） |
|---|---|---|---|
| **F2.1** | 实现免 Android Studio 工具链管理：按需自动下载解压精简版 Android NDK（`clang` + `ld.lld` + sysroot）与 Google `platform-tools`（`adb`），实现 `AndroidDeviceStore` USB 设备实时探测 | `OmniCore/NdkProvisioner.swift`<br>`OmniCore/AdbClient.swift`<br>`OmniModel/AndroidDeviceStore.swift` | 在未安装 JDK / Android Studio 的纯净 Mac 上一键配齐 NDK 与 `adb`，正确识别手机型号与授权态 |
| **F2.2** | 扩展 ARM64 静态指令改写器支持 `android-arm64`：实现双键魔数自检 Bionic TLS 快速跳板、64KB `sigaltstack` 保护、`ldxr`→`ldaxr` / `stxr`→`stlxr` 屏障升级 | `engine-ext/android/rewriter/`<br>`patches/common-hooks/` | 改写器金样单测全绿；在小米/vivo/三星真机上 TLS 读写探针 100% 命中并验证回退路径 |
| **F2.3** | 实现 `dm/android/compat` Linux/Bionic 宿主核心：`JNI_OnLoad` 早期 39 位低地址 VAMM 预留、4KB/16KB 页大小自适应、`memfd_create`+`mremap` 共享内存别名、链式兼容 ART `libsigchain` 的 `SIGSEGV` 脏页追踪 | `engine-ext/android/compat/vamm_android.c`<br>`engine-ext/android/compat/sigchain_guard.c`<br>`engine-ext/android/compat/tsd_bionic.c` | 合成自检探针 APK 在 Android 14（4KB 页）与 Android 15/16（16KB 页）真机上跑通全部内存、信号与 RomFS 读取测试 |

---

### Phase 3：NVN / NVN2 → Vulkan 直连渲染后端与 Turnip 驱动挂载

**阶段目标**：参考 `droidplay-core`、`Swap2-Native` 与 `S2Arm/android/native/`，打通 Switch 1（NVN / OpenGL / Vulkan）与 Switch 2（NVN2）在安卓 Vulkan 上的高性能直连画面输出。

| 任务 ID | 工作内容 | 关键文件落点 | 验收判据（Definition of Done） |
|---|---|---|---|
| **F3.1** | 实现离线 + 在线着色器链路：复用 `dmsh_xlate` SPIR-V 输出，编写 `spv_android_fixup` 修补移动端 Vulkan 差异，打包 `shaders.vkpack` 并实现设备端多线程 `VkPipelineCache` 预热与落盘 | `engine-ext/android/gfx_vk/vk_shader_pack.py`<br>`engine-ext/android/gfx_vk/vk_pipe_warm.c` | Vulkan Validation Layers (VVL) 零 Error；二次启动游戏管线缓存命中率 > 98% |
| **F3.2** | 实现 `gfx_vk` 命令回放、描述符池、按位放松 Pass 同步屏障、`preTransform` 硬件旋转呈现、`AChoreographer` 节拍与 Android `ADPF` 大核性能提示 | `engine-ext/android/gfx_vk/vk_backend.c`<br>`engine-ext/android/gfx_vk/vk_wsi_android.c`<br>`engine-ext/android/compat/adpf_hint.c` | 锁屏/切后台回桌面再切回游戏 `VkSwapchainKHR` 热重建不黑屏、不崩 |
| **F3.3** | 集成 `libadrenotools` + `liblinkernsbypass` + `adreno_binder_compat` 支持骁龙免 Root 加载 Mesa Turnip 驱动；同时实现 `nvn_vk_bcdec` Compute Shader 实时解码 BC1–BC7 纹理兜底原厂/天玑驱动 | `engine-ext/android/third_party/libadrenotools/`<br>`engine-ext/android/gfx_vk/nvn_vk_bcdec.c` | 骁龙真机成功挂载 Turnip 原生硬解 BC 纹理；关闭 Turnip 或在 Mali 机上自动切 Compute 解码画面正确 |

---

### Phase 4：多媒体、游戏内四指菜单、免 Gradle `mkapk.py` 与全链路验收

**阶段目标**：完成纯 Python 独立 `.apk` 签名生成器与游戏内交互闭环，跑通代表性 Switch 1 / Switch 2 游戏矩阵。

| 任务 ID | 工作内容 | 关键文件落点 | 验收判据（Definition of Done） |
|---|---|---|---|
| **F4.1** | 实现 Android NDK `AAudio` 低延迟音频（含蓝牙重连）、`AMediaCodec` 硬解视频（含 H.264 `0x03` 预检 + 软解回退）、物理手柄 + 可拖拽缩放虚拟触屏按键 + 游戏内四指快捷菜单 | `engine-ext/android/host/audio_aaudio.c`<br>`engine-ext/android/host/movie_mediacodec.c`<br>`engine-ext/android/app-shell/` | 过场 CG 播片无粉屏/卡死；四指呼出菜单可热开关金手指、编辑按键与切换 Turnip 驱动 |
| **F4.2** | 开发预编译 DEX 壳模板与免 Java/Gradle 纯 Python `mkapk.py`：动态二进制 `AndroidManifest.xml` 包名/标题改写、自适应高清图标合成、16KB 页对齐无压缩 `.so` 写入、持久化 `omninx-user.p12` APK V2/V3 签名 | `engine-ext/android/apk/mkapk.py`<br>`engine-ext/android/apk/apk_sign_v2v3.py`<br>`scripts/build_android_from_nsp.py` | 产出的独立 `.apk` 通过 `verify_16k_align` 与 Android 14~16 安装校验；二次重编同游戏可直接 `adb install -r` 覆盖安装保留存档 |
| **F4.3** | 联调 macOS 启动器「一键同出三端」+ ADB 自动安装与 `/sdcard/Android/media/org.omninx.game.<tid16>/romfs.img` 推送 + Mac/iOS/Android 三端存档双向互推验收 | `OmniModel/ExportQueueStore.swift`<br>`OmniCore/SaveSyncService.swift` | 4 类标杆游戏（2D 独立作 / Unity 作 / 第一方 3D NVN 大作 / Switch 2 作）在 Mac 与骁龙真机双端实测进局可玩，存档互推读档成功 |

---

## 三、关键风险评估与工程预案

1. **风险：玩家手机型号五花八门，天玑 Mali 闭源驱动缺失桌面级 Vulkan 扩展导致部分大作崩溃**
   - **预案**：启动时采集 `VkPhysicalDeviceFeatures2` 与 `vendorID`；缺扩展时具名记录降级（不盲目强调导致驱动段错误），并在桌面出包页与手机游戏内悬浮窗清晰标示「骁龙 Adreno + Turnip 为主力满血支持，Mali 为实验兼容」。
2. **风险：未来上游 `seedds/nxnative` 大改 `dm/host` 导致二开合并困难**
   - **预案**：严格执行 [`00-master-architecture.md`](00-master-architecture.md) 第 6 节的隔离架构——所有 Android 代码独立存放在 `engine-ext/android/`，对上游公共文件仅维持不超过 5 个极薄钩子补丁，`tools/engine.py bump` 升级上游成本极低。
3. **风险：大型游戏（15GB+ `romfs.img`）首次通过 USB 2.0 数据线推送到安卓手机耗时较长**
   - **预案**：增大 ADB socket 传输分块缓冲（对标 80+ MiB/s USB 3.0 吞吐），在 `ExportSessionView` 实时展示 `MiB/s` 与进度，且一旦首次推完 `romfs.img`，后续重编升级 `.apk` 校验到手机端已有同哈希 `romfs.img` 时**自动跳过数据推送（仅更新 20MB APK，3 秒完成！）**。
