<div align="center">

# OmniNX

**把你的 Switch 1 / Switch 2 游戏，以纯原生 ARM64 形态一键带到 Mac、iPhone/iPad 与 Android**

<p>
  <strong>简体中文</strong> · <a href="README.en.md">English</a> · <a href="docs/00-master-architecture.md">系统架构</a> · <a href="docs/01-android-route-b-spec.md">Android 攻坚规范</a> · <a href="docs/02-ui-ux-design-spec.md">UI 设计规范</a> · <a href="docs/03-implementation-plan.md">实施路线图</a>
</p>

<p>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-f3efe6?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Host-macOS_15%2B_(Apple_Silicon)-7cc4fa?style=flat-square" alt="macOS Host" />
  <img src="https://img.shields.io/badge/Targets-macOS_%C2%B7_iOS_16%2B_%C2%B7_Android_14%2B-3ddc84?style=flat-square" alt="Targets" />
  <img src="https://img.shields.io/badge/Execution-Static_ARM64_(Zero_JIT)-ff9e64?style=flat-square" alt="Zero JIT" />
  <img src="https://img.shields.io/badge/Graphics-Direct_Metal_%26_Vulkan_(Turnip)-34d399?style=flat-square" alt="Graphics" />
</p>

</div>

---

> [!IMPORTANT]
> **合规与自备资产声明（Bring Your Own Game）**：
> **OmniNX** 是一个纯工具链与宿主兼容层开源项目，**不包含、不提供、也不支持下载任何受版权保护的游戏文件（NSP / XCI / NSZ / NUP）、系统固件或解密密钥（`prod.keys`）**。用户必须使用从合法自有的实体游戏卡带与主机中提取的自备资产。本项目与 Nintendo Co., Ltd. 没有任何隶属、赞助或授权关系。

---

## 一、OmniNX 是什么？

传统的跨平台游玩依赖运行时模拟器（CPU 动态重编译 / JIT），在移动设备上受限于发热、功耗以及 iOS 严苛的无 JIT 沙盒限制。

**OmniNX**（*Omni-Platform NX Native Workbench*）走的是**静态指令改写 + 图形 API 直连**的原生移植路线：在构建期直接将 Switch 1 / Switch 2 的 64 位（AArch64）`.nso` 程序模块静态改写为目标系统的原生代码，由纯 C 轻量级 Horizon 服务宿主接管系统调用，并将图形指令直接翻译至苹果 **Metal** 或安卓 **Vulkan**。

在产品与工程形态上，OmniNX 融合了社区三大流派的核心长板：

- **S2Arm 级主机风零配置交互**：告别繁琐的文件槽位与编译器开关表单——单页沉浸式封面画廊、拖入即自动归并本体/更新/DLC、一键勾选多平台连续出包、全界面手柄直控与“不做防御性拦截”的人话自愈提示。
- **NX2Apple 多引擎单作特调生态**：在极简出包页底部保留默认折叠的 **「引擎与高级调优」抽屉**——新手全程零配置一键直出；进阶玩家点开即可针对《王国之泪》《时之笛 (Switch 2)》《马力欧卡丁车：世界》切换社区专版特调引擎（`MacNativeGames` / `Kid with Sword` / `No Lag Kart`）。
- **纯 C 路线 B 安卓独立 `.apk` 直编管线**：无需安装数 GB 的 Android Studio、JDK 或 Gradle！仅靠自动按需拉取的精简版 Android NDK 与纯 Python `mkapk.py` 打包器，秒级合成 **16KB 页对齐 + V2/V3 永久签名的独立桌面游戏 `.apk`**，内置高通骁龙 **Mesa Turnip** 免 Root 驱动挂载器。

---

## 二、核心能力亮点

| 维度 | OmniNX 设计方案 |
|---|---|
| **三端一键同出** | 同一款游戏一次勾选 **macOS (`.app`)** + **iPhone/iPad（共享壳 `.framework` 或独立 `.ipa`）** + **Android（独立 `.apk` + 数据包）**，共享同一次解包与 SPIR-V 着色器拆分 |
| **免 Gradle 直编 APK** | 纯 Python `mkapk.py` 动态注入 `org.omninx.game.<tid16>` 独立包名、自适应高清桌面图标、16KB 页对齐无压缩 `.so` 封装与用户专属持久化密钥签名（覆盖更新永不丢存档） |
| **骁龙 Turnip 满血驱动** | 集成 `libadrenotools` + `liblinkernsbypass`，骁龙 Adreno 机型免 Root 热挂载 Mesa Turnip 驱动原生硬解 `BC1–BC7` 纹理；天玑 Mali 或原厂驱动自动回退 Vulkan Compute 实时纹理解码 |
| **三端存档与种子互通** | Mac、iOS、Android 三端共享纯 C `dm/host` 文件系统布局，原生存档零转换双向互推；共享 `romfs.img` 与 `build-seeds` 构建种子，删掉原始 NSP 后仍可 1 分钟快刷更新 |
| **安卓游戏内四指菜单** | 每款编译出的独立 `.apk` 内置半透明毛玻璃悬浮抽屉（四指轻点或边缘内滑呼出）：实时 FPS/PSS 内存监控、触屏按键原地缩放拖拽编辑、Turnip 驱动切换、秒级热生效金手指 |
| **物理级品牌与目录隔离** | 独立包名 `org.omninx.*` 与独立数据目录 `~/Library/Application Support/OmniNX/`，与本机原有的 `NX2Apple`、`S2Arm` 100% 隔离共存、互不污染 |

---

## 三、支持平台与硬件分级

### 1. 构建宿主机（桌面启动器）
- **macOS 15.0 (Sequoia) 及以上**，**Apple Silicon（M1 / M2 / M3 / M4 及后续芯片）**
- 内存建议 16 GB 及以上；支持将游戏导出库与构建种子（`build-seeds`）放置在高速外接 APFS / exFAT 固态硬盘

### 2. 目标游玩终端

| 目标终端 | 系统与硬件要求 | 产物与安装形态 |
|---|---|---|
| **Mac** | Apple Silicon，macOS 15+（原生 Metal 3 直连） | 独立 `<GameName>.app`，出包后在启动器内直接点击「开始游戏」运行 |
| **iPhone / iPad** | iOS / iPadOS 16+（A17 Pro / M1+ 原生硬解 BC；老机型可选 BC→ASTC 4x4 兼容转码） | 轻量 `DmGame.framework` 推入单壳共享 App（免占 3 个免费签名名额），或导出独立自签 `.ipa` |
| **Android（主力 Tier S）** | **高通骁龙 8 Gen 2 / 8 Gen 3 / 8s Gen 3 / 8 Elite**（Adreno 740+），12GB+ RAM，Android 14+ | **每款游戏独立 `.apk`** + `/sdcard/Android/media/org.omninx.game.<tid>/romfs.img`（免存储权限，支持 Turnip 驱动与永久签名） |
| **Android（兼容 Tier A/B）** | 骁龙 8+ Gen 1 / 7+ Gen 2（Adreno 6xx/7xx）或 **天玑 9000+**（Mali/Immortalis，走 Compute BC 解码实验兼容） | 同上；仅支持 Vulkan 1.0 的老旧 GPU 或 32 位系统将在启动时具名提示原因 |

> **指令集边界说明**：OmniNX 面向 **64 位（AArch64）** Switch 1 与 Switch 2 游戏；由于现代 Apple Silicon 与旗舰 Android 芯片均已移除硬件 32 位 ARMv7 执行态，纯 32 位游戏及部分 36 位窄地址游戏不在原生直跑支持范围内。

---

## 四、总体架构全景

```mermaid
flowchart TB
    subgraph Frontend["1. macOS 极简主机风启动器 (SwiftPM 四层隔离架构)"]
        App["OmniNX (应用层): 主机风 Home · 一键多端出包页 · 默认折叠调优抽屉 · 实时会话页"]
        UI["OmniUI (组件层): LauncherTheme 毛玻璃规范 · 平台多选卡 · 全界面手柄焦点导航"]
        Model["OmniModel (状态层): LibraryStore · ExportQueueStore · AppleDeviceStore · AndroidDeviceStore"]
        Core["OmniCore (核心层): BrandConfig · TitleID · SpaceSurvey · AdbClient · NdkProvisioner"]
        App --> UI --> Model --> Core
    end

    subgraph Pipeline["2. 跨平台共享解包与双路打包管线"]
        Extract["一次解包与种子归档: nx_extract -> 共享 romfs.img + build-seeds + dmsh_xlate (SPIR-V)"]
        AppleBuild["Apple 构建链: SPIRV-Cross -> MSL -> Metal 离线库 -> macOS .app / iOS 共享壳或 .ipa"]
        AndroidBuild["Android 构建链: spv_android_fixup + NDK clang/ld.lld (16KB 对齐) -> 纯 Python mkapk.py 签名独立 .apk"]
        Tuned["按需特调引擎仓 (抽屉可选): MacNativeGames · Kid with Sword · No Lag Kart · nxkit"]
    end

    subgraph Host["3. 纯 C 原生执行与图形直连宿主 (dm/)"]
        Rewriter["ARM64 静态指令改写器: darwin-arm64 / ios-arm64 / android-arm64 (Bionic TLS 双键探针 + 内存屏障加固)"]
        HLE["跨平台共用 Horizon HLE: hle_svc · hle_fs · hle_thread · hle_hid · hle_cheats · 三端互通存档"]
        MetalBe["Apple 后端: NVN/NVN2 -> Metal 3 · CoreAudio · VideoToolbox · GameController"]
        VulkanBe["Android 后端 (dm/android/): 39位 VAMM + mremap + ART 信号链写追踪 · NVN/NVN2 -> Vulkan + Turnip · AAudio · AMediaCodec"]
    end

    Core --> Extract
    Core --> Tuned
    Extract --> AppleBuild
    Extract --> AndroidBuild
    AppleBuild --> Rewriter
    AndroidBuild --> Rewriter
    Rewriter --> HLE
    HLE --> MetalBe
    HLE --> VulkanBe
```

---

## 五、快速预览 UI 原型与设计文档目录

当前仓库处于 **架构冻结与 UI 交互评审阶段**，包含完整的技术规范与一份无需构建即可在浏览器直接点击体验的高保真桌面/手机双端 UI 原型：

```bash
git clone git@github.com:wufulin/OmniNX.git
cd OmniNX

# 在浏览器中打开可交互的主界面 + 7 个子界面高保真原型
open docs/ui-preview/index.html
```

### 详细工程文档索引

- 📐 **[docs/00-master-architecture.md](docs/00-master-architecture.md)**：总体四层架构、包名与目录物理隔离矩阵、三端缓存与存档互通机制、`engine-ext/android/` 零冲突扩展树设计
- 🤖 **[docs/01-android-route-b-spec.md](docs/01-android-route-b-spec.md)**：Android 路线 B 深度攻坚规范（Bionic TLS 探针、4KB/16KB 页兼容、ART 信号链安全 `SIGSEGV`、`NVN/NVN2 → Vulkan`、Turnip 加载器、免 Gradle `mkapk.py` 及 **Top 12 避坑门禁**）
- 🎨 **[docs/02-ui-ux-design-spec.md](docs/02-ui-ux-design-spec.md)**：macOS 启动器主界面 + 7 个子界面（含折叠调优抽屉与安卓游戏内四指悬浮菜单）交互与视觉规范
- 🖥️ **[docs/ui-preview/index.html](docs/ui-preview/index.html)**：纯前端零依赖高保真可交互原型
- 🗺️ **[docs/03-implementation-plan.md](docs/03-implementation-plan.md)**：Phase 0 → Phase 4 里程碑排期、文件级任务拆解（WBS）与验收门禁
- 🤖 **[AGENTS.md](AGENTS.md)** / **[feature_list.json](feature_list.json)** / **[progress.md](progress.md)**：工程协作红线与持续迭代状态账本

---

## 六、开发路线图（Roadmap）

- [x] **Design & Spec**：确立 `OmniNX` 独立品牌隔离架构、路线 B 纯 C 安卓直编 APK 规范、全套主/子界面设计及可交互 HTML 原型
- [ ] **Phase 0 · 基线与隔离**：导入核心构建骨架，落地 `BrandConfig` 单点隔离，对齐最新 `nxnative`（447+ 款游戏 Profile）并建立 `engine-ext/android/` 挂载机制
- [ ] **Phase 1 · 主机风桌面端重构**：落地 `LauncherTheme` 毛玻璃视觉系统、单页主机风 Home、一键多端 `ExportView` + 默认折叠『引擎与高级调优』抽屉、空间清理与三端存档互推界面
- [ ] **Phase 2 · Android 工具链与 Bionic 宿主点亮**：实现精简版 NDK 与 `adb` 自动按需拉取、`android-arm64` 静态改写器（Bionic TLS 探针 + 屏障加固）及 `dm/android/compat`（4KB/16KB 页 VAMM + `mremap` + 信号链写追踪）
- [ ] **Phase 3 · Vulkan 直连与 Turnip 驱动子系统**：打通 `NVN / NVN2 → Vulkan` 命令回放、`VkPipelineCache` 预热、`libadrenotools` 免 Root 加载骁龙 Turnip 驱动与 `nvn_vk_bcdec` Compute 纹理解码兜底
- [ ] **Phase 4 · 免 Gradle `mkapk.py` 与全链路真机验收**：完成 `AAudio` / `AMediaCodec` / 触屏编辑与游戏内四指快捷菜单，落地纯 Python 16KB 对齐 V2/V3 签名器，通过代表性 Switch 1 / Switch 2 游戏双端实机验收

---

## 七、致谢与技术渊源（Acknowledgements）

OmniNX 站在众多优秀开源探索者的肩膀上构建：

- **[seedds/nxnative](https://github.com/seedds/nxnative)**（MIT）：开创性的 ARM64 静态改写、纯 C Horizon 宿主与直连图形前端基础。
- **[LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple)**（MIT）：SwiftPM 四层启动器工程架构、引擎补丁队列工具链、iOS 共享壳与构建种子（`build-seeds`）思想。
- **[jhaizhou-ops/S2Arm](https://github.com/jhaizhou-ops/S2Arm)**（Apache-2.0 / MIT）：极简主机风交互范式、“不做防御性拦截”的用户体验原则以及严谨的移动端工程门禁参考。
- **[enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core)**、**[shirai91/nx2android](https://github.com/shirai91/nx2android)**、**[Raphix91/BananaNative](https://github.com/Raphix91/BananaNative)** & **[mamcjr/Swap2-Native](https://github.com/mamcjr/Swap2-Native)**：Switch / Switch 2 在 Android Vulkan 上的直连回放、NVN2 适配与免 Gradle 轻量 APK 封装先行探索。
- **[bylaws/libadrenotools](https://github.com/bylaws/libadrenotools)**（BSD-2-Clause）与 **Mesa Turnip** 社区：高通骁龙 Adreno 自定义开源 Vulkan 驱动生态。

完整第三方组件与许可证归属清单请参阅 [NOTICE](NOTICE) 与 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

---

## 八、开源协议（License）

本项目采用 **[MIT License](LICENSE)** 协议开源。
