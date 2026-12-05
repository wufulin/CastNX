# 00 · OmniNX 总体系统架构与品牌隔离方案

## 1. 项目愿景与设计定位

**OmniNX**（*Omni-Platform NX Native Workbench*）是在本地 `NX2Apple` 与 `nxnative` 基础上开展的全新独立二次开发工程。它旨在同时解决当前社区两大痛点：

1. **打破平台壁垒（Apple-Only → Apple + Android 原生全覆盖）**：
   在完整保留 macOS `.app` 与 iPhone/iPad 共享壳/IPA 构建能力的基础上，直接走**路线 B（纯 C `nxnative` 引擎原生移植 Android NDK + Vulkan 直连 + 免 Gradle 直编独立 `.apk`）**，让同一套游戏资产在 Mac、iOS 与 Android 旗舰手机/掌机上原生运行。
2. **重塑桌面交互体验（工程表单风 → S2Arm 主机级零配置体验 + 专业抽屉）**：
   吸收 `S2Arm` 广受好评的**单页主机风 Home + 一键多端勾选出包 + 人话自愈提示**，同时通过底部默认收起的 **「引擎与高级调优」抽屉** 完整保留 `NX2Apple` 独有的单款特调引擎生态（`MacNativeGames`、`Kid with Sword`、`No Lag Kart`、`nxkit`）与老设备兼容开关。

---

## 2. 品牌命名与本机零冲突隔离矩阵

为确保你的开发机可以同时安装并运行原版 `NX2Apple`、`S2Arm` 与二开版 **`OmniNX`** 而不发生任何 UserDefaults 污染、缓存覆盖或签名包名冲突，所有身份标识做如下物理隔离：

| 维度 | 原版 `NX2Apple` | 原版 `S2Arm` | 二开新工程 `OmniNX` |
|---|---|---|---|
| **工程仓库目录** | `/Users/wufulin/Documents/code/NX2Apple` | `/Users/wufulin/Documents/code/S2Arm` | `/Users/wufulin/Documents/code/OmniNX` |
| **桌面应用名称** | `NX2Apple.app` | `S2Arm.app` | `OmniNX.app` |
| **macOS Bundle ID** | `org.nxnative.NSPortBuilder` | `org.s2arm.app` | `org.omninx.mac` |
| **macOS 数据根目录** | `~/Library/Application Support/NS Port Builder/` | `~/Library/Application Support/S2Arm/` | `~/Library/Application Support/OmniNX/` |
| **macOS 编译产物包名** | `org.nxnative.<tid16>` | `org.s2arm.game.<tid16>` | `org.omninx.macgame.<tid16>` |
| **iOS 共享壳 Bundle ID** | `com.nx2apple.shell.<TeamID>` | `org.s2arm.ios.<TeamID>` | `org.omninx.ios.<TeamID>` |
| **Android 产物形态** | *不支持* | 通用壳 `org.s2arm.android` + `.s2arm` | **每款独立 `.apk`**：`org.omninx.game.<tid16>`<br>（可选扩展通用壳 `org.omninx.android`） |
| **Android 外部资源目录** | *不支持* | `/sdcard/Android/media/org.s2arm.android/` | `/sdcard/Android/media/org.omninx.game.<tid16>/` |
| **CLI 自动化控制口** | *无* | `s2armctl` | `omninctl`（支持 AI 助手与自动化测试驾驶） |

> [!TIP]
> **单点品牌配置原则**：代码中不散落硬编码字符串 `"OmniNX"` 或 `"org.omninx"`，统一收敛于 Swift 侧的 `OmniCore/BrandConfig.swift` 与 Python 构建层的 `tools/brand_config.py`，未来如需更换衍生子品牌仅需改一处常量。

---

## 3. 全局四层系统拓扑

```mermaid
flowchart TB
    subgraph Desktop["1. macOS 桌面启动器 (SwiftPM 四层单向架构)"]
        AppLayer["OmniNX (App 装配层)\nLauncherView+Home · ExportView · ExportSessionView · 子弹窗"]
        UILayer["OmniUI (视觉与交互组件层)\nLauncherTheme · 毛玻璃卡片 · 多选平台砖块 · 手柄焦点导航 PadControls"]
        ModelLayer["OmniModel (@MainActor 状态层)\nLibraryStore · ExportQueueStore · AppleDeviceStore · AndroidDeviceStore · ToolchainStore"]
        CoreLayer["OmniCore (纯逻辑与协议服务层)\nBrandConfig · TitleID · SpaceSurvey · ExperienceState · AdbClient · NdkProvisioner"]
        AppLayer --> UILayer --> ModelLayer --> CoreLayer
    end

    subgraph Orchestrator["2. 多端统一构建与打包编排层 (Python + Native CLI)"]
        EngineTool["tools/engine.py\n上游 nxnative 锁版本 + Apple 补丁栈 + Android 扩展树合成"]
        SharedStages["跨端共享预处理阶段\n1. nx_extract 解包 NSP/XCI/NSZ/NUP\n2. RomFS 镜像生成 (romfs.img) 与 build-seeds 归档\n3. dmsh_xlate 着色器拆分与 SPIR-V 生成"]
        ApplePack["Apple 产物管线\nSPIRV-Cross -> MSL -> Metal 离线库\nmacOS .app / iOS DmGame.framework / 单游戏 .ipa"]
        AndroidPack["Android 独立 APK 管线 (build_android_from_nsp.py)\nSPIR-V Vulkan 修正 + NDK clang/lld 交叉编译 libomninx_game.so\n纯 Python mkapk.py 合成 16KB 对齐 + V2/V3 签名独立 .apk"]
        TunedEngines["可选单作特调引擎仓 (仅 Mac/iOS 按需启用)\nMacNativeGames · Kid with Sword · No Lag Kart · nxkit"]
    end

    subgraph Runtime["3. 纯 C 跨平台原生游戏宿主 (dm/)"]
        Rewriter["ARM64 静态指令改写器\ndarwin-arm64 / ios-arm64 / android-arm64 (Bionic TLS + 内存屏障补齐)"]
        CommonHLE["跨平台共用 Horizon HLE 核心\nhle_svc · hle_fs · hle_thread · hle_hid · hle_cheats · save_sync"]
        AppleHost["Apple 平台后端\ndm/gfx/nvn_mtl.m (Metal) · CoreAudio · VideoToolbox · GameController"]
        AndroidHost["Android 平台后端 (dm/android/)\ncompat (VAMM 4K/16K + mremap + SIGSEGV) · gfx_vk (Vulkan + NVN2 + Turnip)\nAAudio · AMediaCodec · JNI Gamepad & 触屏悬浮菜单"]
    end

    CoreLayer --> EngineTool
    CoreLayer --> SharedStages
    CoreLayer --> TunedEngines
    SharedStages --> ApplePack
    SharedStages --> AndroidPack
    ApplePack --> Rewriter
    AndroidPack --> Rewriter
    Rewriter --> CommonHLE
    CommonHLE --> AppleHost
    CommonHLE --> AndroidHost
```

---

## 4. 应用支持目录（`~/Library/Application Support/OmniNX/`）结构设计

为了让「一键出包」「空间清理」与「免重编快刷」干净可控，数据目录规划如下：

```text
~/Library/Application Support/OmniNX/
├── config/
│   ├── preferences.json          # 全局偏好、签名团队、默认导出路径、手柄四键映射
│   └── keystore/
│       └── omninx-user.p12       # 自动为用户本机生成的专属 Android V2/V3 签名密钥（保证同款游戏升级覆盖安装不丢存档！）
├── keys/
│   └── prod.keys                 # 用户导入的解密密钥（校验 SHA/格式后统一存放，出包无需反复选择）
├── library/
│   ├── catalog.json              # 已导入游戏元数据、本体/更新/DLC 路径引用、各平台已出包状态快照
│   └── covers/                   # 异步提取并缓存的 1:1 图标与高清横幅海报
├── toolchains/                   # 按需一键自动准备，绝不污染系统全局环境
│   ├── venv/                     # 隔离 Python 运行环境（nsz, lz4, zstandard, capstone 等）
│   ├── dotnet/                   # 官方 .NET SDK（供 nx_extract 与 dmsh_xlate 使用）
│   ├── android-ndk-minimal/      # 精简版 Android NDK arm64-v8a clang/lld 与 sysroot（约 180MB）
│   ├── platform-tools/           # Google 官方 adb / fastboot（约 10MB）
│   └── turnip-drivers/           # 下载缓存的骁龙 Mesa Turnip 驱动包（.adpkg / .zip），可随包推入手机
├── engines/
│   ├── core/                     # 主引擎树（nxnative pin + Apple 补丁 + dm/android 原生层）
│   └── tuned/                    # 按需拉取的特调引擎（macnativegames / kidwithsword / nolagkart / nxkit）
├── build-seeds/                  # 【三端共用！】每款游戏的持久化构建种子（解包 ExeFS + SPIR-V 缓存 + romfs.img 指纹）
│   └── <TitleID16>/
├── exports/                      # 默认产物输出目录（用户可在设置中改到外接 APFS / exFAT 硬盘）
│   ├── mac/<GameName>.app
│   ├── ios/<GameName>.ipa        # 或直推 iOS 共享壳缓存
│   └── android/<TitleID16>/
│       ├── <GameName> [v1.x].apk # 独立可安装签名 APK（约 18~30 MB）
│       └── <TitleID16>-data/
│           └── romfs.img         # 外置只读游戏资源镜像（与 Mac/iOS 100% 字节级复用！）
└── saves/                        # 本机 Mac 游戏存档 + 从 iOS / Android 同步回来的多版本备份快照
    └── <TitleID16>/
```

---

## 5. 三端「一次解包、处处秒出」与存档互通机制

这是坚持**路线 B（纯 C 同源 `nxnative` 改造）**相比拼凑第三方模拟器/异构引擎最大的结构性红利：

1. **`romfs.img` 跨三端零拷贝复用**：
   - 当用户同时勾选导出 **Mac + iPhone + Android** 时，阶段 1 只解包并打包一次标准 `romfs.img`（带 `.id` 内容哈希回执）。
   - Mac `.app` 通过 APFS `clonefile` 秒级引用（0 额外磁盘占用）；iOS 共享壳与 Android 独立 APK 直接推送同一份 `romfs.img` 到设备端。
2. **着色器中间态（SPIR-V）一次拆分、双端消费**：
   - 阶段 2 运行 `dmsh_xlate` 将游戏中的 NVN / NVN2 控制二进制翻译为标准 SPIR-V 缓存包：
     - **Apple 分支**：跑 `SPIRV-Cross → MSL → xcrun metal` 生成离线 `.metallib`；
     - **Android 分支**：直接对同一份 SPIR-V 跑轻量 `spv_android_fixup` 打入 APK 的 `assets/shaders.spvpack`，省去二次解包与反编译耗时！
3. **`build-seeds` 跨端分钟级快刷**：
   - 删掉几十 GB 的原始 `.nsp`/`.xci` 后，依靠 `build-seeds/<TitleID>` + 已有的 `romfs.img`，后续无论是更新 Mac 版引擎补丁，还是给新买的安卓手机重编一个新版 `.apk`，全程仅需 **30 秒～2 分钟**。
4. **Mac ↔ iOS ↔ Android 原生存档双向同步**：
   - 三端均运行同一份 `dm/host/hle_fs.c` 与 `save_sync.c` 逻辑，存档目录树完全一致：
     - Mac 端：`~/Library/Application Support/OmniNX/saves/<TitleID>/`
     - iOS 端：通过 `devicectl` 读写共享壳容器内对应 `<TitleID>` 存档目录
     - Android 端：通过 `adb pull` / `adb push` 直接读写 `/sdcard/Android/media/org.omninx.game.<tid16>/saves/`（免 Root，因为位于 App 专属 `externalMediaDirs`！）

---

## 6. 引擎仓库组织策略：双层补丁与扩展目录模型

为避免直接把几千个文件硬拷成一坨导致未来无法跟进上游 `seedds/nxnative` 的最新游戏 Profile（上游每周都在新增游戏适配），`OmniNX` 继承并升级 `NX2Apple` 的 `tools/engine.py` 机制：

- `.upstream-ref`：锁定上游 `seedds/nxnative` 提交（起步即对齐最新 `d75d5dce` 447+ 款游戏 Profile，超越旧版 NX2Apple 锁定的 416 款）。
- `patches/apple/`：精选迁移原 `NX2Apple` 对 Mac/iOS 真正有价值的增强补丁（如老款 iPhone BC→ASTC 转码、零 JIT 静态金手指、触屏按键编辑、内存自适应收敛等，剔除旧品牌耦合）。
- `patches/common-hooks/`：极薄的跨平台钩子补丁（仅在 `dm/host/` 与 `dm/gfx/nvn/hle_nvn.c` 中抽出平台无关头文件接口，最小化与上游冲突面）。
- `engine-ext/android/`：**OmniNX 自有的一等公民源码目录**（存放 `dm/android/` 全部 C/C++ 源码、`gfx_vk` Vulkan 后端、`libadrenotools` 封装、JNI 壳代码与 `mkapk.py`）。`tools/engine.py sync` 执行时自动将该目录挂载/同步到 `engine/dm/android/`，上游 `nxnative` 无论怎么升级都**零合并冲突**！
