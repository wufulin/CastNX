# 首版（曾用名 OmniNX）整体方案审核报告（2026-12-05）

> [!NOTE]
> **历史评审归档说明**：本文是针对项目初始提交（`ec17320`，当时暂用名 `OmniNX`）的审查快照，保留在仓库中供追溯架构演进脉络。文中提出的各项问题与开放选项均已决策完毕并落地到现行规范，**最终决议请以 [05-decision-log.md](../05-decision-log.md) 为准**。

> 审核对象：`README.md` / `README.en.md` / `AGENTS.md` / `docs/00~03` / `docs/ui-preview/index.html` / `NOTICE` / `THIRD_PARTY_LICENSES.md` / `feature_list.json`（提交 `ec17320`）
> 审核方法：逐条对照本地源码（`nxnative@d75d5dce`、`NX2Apple@975ac489`、`S2Arm@v0.7.0`），并通过 GitHub API 核实外部参考仓库（2026-12-05 拉取）

---

## 0. 总结论

**方向值得做，但当前方案不能直接作为开工基线。** 有 3 个阻断级问题（P0），必须先做决策：

| # | 阻断问题 | 一句话 |
|---|---|---|
| P0-1 | **路线 B 已经有人做完，而且是 MIT** | `enjoyerofslop/droidplay-core` 就是「nxnative + Android 移植」：每款游戏一个 APK、Vulkan 回放、Turnip、Mali/Xclipse 实测，王泪/时之笛/马车世界/异度 3 都在跑。同作者的 `enjoyerofslop/droidplay` 是一个 Mac App，能出 Mac / iPhone / Android 三端包。这几乎就是 OmniNX 的定位 |
| P0-2 | **技术前提和 nxnative 真实代码不符，工期低估约 1～2 个数量级** | 改写器写死了 Darwin TSD ABI；着色器修补在 MSL 层做；`hle_nvn.c` 并不跨平台；Metal 回放单文件 3 万行；GPU 地址直接等于 CPU 地址的零拷贝模型依赖统一内存。按方案「从零移植」，Android 部分是人年级工作量，不是 22～31 天 |
| P0-3 | **品牌名 `OmniNX` 已被占用，而且在同一个社区** | OmniNX 是 NiklasCFW 整合包的后继，一个知名的 Switch 自制系统包。同圈子撞名会造成搜索混淆和用户误解。仓库已经公开，越早改名代价越小 |

---

## 1. P0-1：现有开源项目已经覆盖路线 B（最大的战略问题）

### 1.1 GitHub 实查结果（2026-12-05）

| 仓库 | 许可证 | Star | 最近推送 | 实际情况 |
|---|---|---|---|---|
| `enjoyerofslop/droidplay-core` | **MIT** | 174 | 2026-11-25 | 「nxnative with an Android port」。`dm/android/` 下有 254 个文件，包括 `gfx_vk.c` 和 40 多个 `gfx_vk_*.inc`、`compat/`（mach、dispatch、CoreFoundation 等 Darwin API 的 shim 头文件）、`apk/`、`java/`、libadrenotools。**仍保留** `nvn_mtl.m`、`front_mac.m`、`dm/ios/`。2026-11-09 刚合入 seedds/nxnative 上游 626 个提交。支持 Android 10+，在 Adreno 619～840、Mali-G715、Xclipse 950 上都测过 |
| `enjoyerofslop/droidplay` | MIT | 20 | 2026-11-17 | 「A Mac app that builds and plays your Switch games natively on the Mac, iPhone and Android」，是 NX Play 的分叉。**和 OmniNX 定位几乎一样** |
| `shirai91/nx2android` | **仓库级无许可证** | 2242 | 2026-12-05 | 只有 `nxnative/` 子目录带 MIT（其中有 `dm/android/apk/mkapk.py`、`apksign.py`）。其余文件默认保留全部权利，**不能拷贝** |
| `zFitness/nx2androidX`（已改名 `nx2arm`） | **GPL-3.0** | 654 | 2026-12-04 | 和 MIT 不兼容，**禁止拷贝代码** |
| `pavelgajdo/Hokkaido` | **GPL-3.0** | 424 | 2026-12-04 | 同上 |
| `Raphix91/BananaNative` / `mamcjr/Swap2-Native` | MIT | 289 / 103 | 2026-11 / 12 | nxnative 的 Android 分叉，偏 Switch 2 |
| `jhaizhou-ops/S2Arm` | **Apache-2.0**（仓库根目录） | — | v0.7.0 | 已经**放弃**「每款游戏一个 APK」，改成「通用壳 + `.s2arm` + `.img`」 |

### 1.2 影响

- 方案文档把 droidplay-core 当成「参考」，却要在 `engine-ext/android/` 里**从零重写**它已经有的东西。这是在重复造轮子。
- droidplay-core 同时保留了 Apple 后端，并且定期合并 nxnative 上游。所以它可以作为**单一的三端引擎树**，「三端同源」才真正成立。
- 需要注意：droidplay-core 目前只有 167 个游戏 Profile，上游 nxnative 有 447 个，Profile 同步有滞后。

### 1.3 建议的三个选项（需要你拍板）

| 选项 | 内容 | 优点 | 风险 |
|---|---|---|---|
| **A. 路线 B′（推荐）** | 引擎锁定 `droidplay-core` 的某个提交，沿用 NX2Apple 的 `engine.py` 补丁队列模式，把 NX2Apple 的 Apple 增强补丁按需迁移过去。OmniNX 专注做 S2Arm 风格的 Mac 启动器和三端编排，Android 底层的修复尽量回馈上游 | 第一周就能在真机上出 APK；三端同源是真的 | NX2Apple 的 45 个补丁要重新 rebase；Profile 滞后；要先验证 droidplay-core 的 Mac/iOS 构建链是否完好 |
| B. 向上游贡献 | 把 S2Arm 风格的 UI 贡献给 `enjoyerofslop/droidplay` | 工作量最小，社区合力 | 失去独立品牌和主导权 |
| C. 原方案（从零写路线 B） | 保持现状 | 完全自主 | 人年级工期；重复造轮子；大概率在 Vulkan 回放的成熟度上落后几个月 |

---

## 2. P0-2：技术前提与 nxnative 源码不符

| 方案中的说法 | 源码事实 | 出处 |
|---|---|---|
| 改写器有 `darwin-arm64 / ios-arm64 / android-arm64` 多个目标 | **没有多目标**。`dm/tools/patch_nso.py`（2151 行）是离线 Python 改写器，Mac 和 iOS 共用同一份输出。它生成的 TLS / x18 序列**写死了 Darwin 的 TSD ABI**（`tpidrro_el0 + 8*key`）。Linux arm64 上 64 位任务的 `tpidrro_el0` 是 0。要支持 Android，就得分叉改写器的代码生成 | `patch_nso.py` L1-6；`loader.c` L23-49 |
| SPIR-V 一次拆分、两端消费，Android 只需轻量 `spv_android_fixup` | 关键修补（`vs_pad`、depth 变体 `main0_z`、`c1_guard`、`cb_extent`）都在 **MSL 层**做，运行时的反射 JSON 也来自 MSL 链路。Android 要在 SPIR-V 层把这些全部重做一遍，算不上「轻量」 | `dm/gfx/README.md` L47-71 |
| `hle_nvn.c` 是平台无关前端，Android 只需加一个 `gfx_vk` 后端 | `hle_nvn.c`（5432 行）引用了 mach_time、CommonCrypto、CoreFoundation、dispatch，并直接调用 `nvn_mtl`。回放层的 `nvn_mtl.m` 一个文件就有 **30,554 行**。图形代码里约 85～90% 是 Metal 专属 | `hle_nvn.c` L24-38 |
| （没提到） | 设计上**依赖 GPU 地址 = CPU 地址的零拷贝 MTLBuffer，只适用于统一内存设备**。换到 Vulkan 需要 `VK_EXT_external_memory_host` 加地址重映射，这是重大风险 | `dm/gfx/README.md` L20 |
| 保留 `nvn2.c` 的 Switch 2 扩展 | **`nvn2.c` 不存在**，Switch 2 的 NVN2 在同一套 NVN 层里处理 | — |
| `pso_manifest.tsv` | 实际文件是 `pso_manifest.tsv.gz` | `dm/games/README` L7 |
| `toolchains/dotnet` 供 `nx_extract` / `dmsh_xlate` 使用 | 这两个工具以 **NativeAOT 预编译二进制**提交进仓库，构建时不需要 .NET | `build_ipa_from_nsp.py` L32 |
| sigaltstack + `SA_ONSTACK`、`ldxr→ldaxr` 屏障升级、sp 对齐、自旋 yield、TSD 自检，被写成「Android 新增加固」 | **nxnative 全都已经有了**（`crash.c` L348-375；`patch_nso.py` L9-14；`loader.c` tsd_check）。真正缺的是：`sigaction` 调用时 `oldact=0`，没有信号链转发 | — |
| `save_sync.c` 负责三端存档互通 | 它做的是 **iCloud 云文件夹同步**（用 NSFileCoordinator），不是跨设备推拉 | `save_sync.c` L1 |
| `AGENTS.md` 红线：「严禁修改 `dmsh_chain.h` 的输入输出格式」 | `dmsh_chain.h` 只有 3 行，就是一个链路哈希的宏定义。这条红线的前提不成立 | — |
| Darwin 依赖面只有 `mach_vm_remap → memfd` 一处 | 依赖遍布整个宿主：Mach-O 段注册表（`getsectiondata`，所有 HLE / NVN / VK / GL 注册表都用）、`entry.S` 的 Mach-O 汇编语法、crash 处理里的 mcontext `__es.__esr`、iOS 内嵌模块、金手指的 `vm_write` | — |
| （没提到） | 客户机的 Vulkan 和 OpenGL 现在分别由 `hle_vk.m`（3902 行）和 `hle_gl.m`（5076 行）转译到 Metal。Android 上它们几乎可以直通原生 Vulkan / GLES，这是一个被漏掉的利好 | — |

**代码量实测**：nxnative 的 `dm/` 约 40.8 万行 C/ObjC（含第三方）；S2Arm 的 Android 原生层约 8.5 万行，NVN 图形层约 21.7 万行。**方案里 Phase 2～4 合计 22～31 天，不现实**。如果选选项 A，Android 底层的工作会从「重写」变成「集成 + 修 bug」，排期才能落到周级。

### 2.1 S2Arm Android 实现和方案的偏差（选项 A / C 都要吸收）

| 方案说法 | S2Arm 的实际做法 |
|---|---|
| TLS 跳板 2 条指令，失败时回退 `pthread_getspecific` | 经由 `tpidr_el0 → TCB[-1]` 拿到 `bionic_tls`，再读 key 槽，**共 3 条以上指令**。**探测失败直接报错，没有回退**。每个客户机线程都必须先对每个 key 调一次 `pthread_setspecific` |
| sigaltstack 64KB | 每线程 **256 KiB**，带 guard page。另外有一个**未解决的漏洞**：改写块把寄存器暂存到 `sp-112`，这依赖 Apple 的红区，而 Linux 没有红区。Bionic 保留的 RT 信号（34/36/38）不能屏蔽，也不带 `SA_ONSTACK`，可能踩坏客户机寄存器。正确修法是在改写器里改用 pre-index `stp …[sp,#-16]!` |
| 在 `JNI_OnLoad` 里预留 8～32 GiB | **在 .so 的 constructor(101) 里预留 72 GiB**，按 1 GiB 对齐、位于 2^39 以下；用非 fixed 的 hint 逐级尝试；失败不回退 |
| 非高通 vendorID 一律禁止加载 Turnip | **不做厂商硬门控**，只在用户主动选择驱动时才加载，失败回退系统驱动。驱动必须先拷进内部存储，因为 /sdcard 不允许执行 |
| 按 `textureCompressionBC` 全局切换到 Compute 解码 | **按纹理格式逐个探测**，只解码设备缺的格式。D24 回退 D32 是为 Xclipse 做的。Xclipse（RDNA）硬件本来就支持 BC，不应该和 Mali 归为一类 |
| Tier B：天玑 Mali 只是「尽力支持」 | S2Arm 把天玑 9000+ 列为**保证支持**档，把 Turnip 列为尽力档；droidplay-core 也在 Pixel 9 Pro XL（Mali）上实测过 |
| 16KB 页设备直接复用 nxnative 逻辑 | S2Arm 明说「16KB 页设备未测」。nxnative 现有的是「宿主页 16KB、客户页 4KB」的拷贝兜底，可以复用，但在 4KB 设备上偏保守 |
| 游戏代码链接进每款游戏的 .so | S2Arm 和 nxnative 都把改写后的模块当**数据**：拷进匿名内存后封成 R\|X。targetSdk ≥ 29 不允许对 app 数据文件做可执行映射 |

---

## 3. P0-3：品牌与标识

1. **`OmniNX` 撞名**：NiklasCFW 的后继整合包（Atmosphère + Hekate + Sphaira + 超频包），受众和我们重合。建议改名，候选思路：避开 `NX` 和 `Switch` 字样，以减少商标风险，比如 *Tri*、*Trident*、*Polyport*、*Kinetic*、*Native Trio* 一类。改名前先做 GitHub、商标和域名查重。
2. **反向域名**：`org.omninx.*` 对应的域名你并不持有。建议用 `io.github.wufulin.<brand>.*`，它天然唯一，也不会被抢注。
3. 仓库已经公开：改名越早越好。GitHub 改名会自动重定向，但 README、包名、数据目录都要一起改。

---

## 4. P1：重要但不阻断的问题

### 4.1 Android 存储与分发

| 问题 | 说明 | 建议 |
|---|---|---|
| **存档放在 `Android/media/<pkg>/saves`** | 系统**卸载 App 时会连同 `Android/media/<pkg>` 一起清空**。只要签名不一致需要先卸载，或者用户误删，存档就没了 | 存档放**内部存储**（`files/`），通过 adb run-as 或 App 内导出来做互推；`Android/media` 只当作 `romfs.img` 和导入收件箱（S2Arm 就是这么做的） |
| **每款游戏一个 APK × Google 开发者验证** | 2026-09 起已在部分国家执行，**2027 年全球推开**。手动拷贝 APK 侧载会进入「高级流程」，有等待期；**`adb install` 永久豁免** | 把 USB / 无线 adb 安装作为主路径，弱化「导出 APK 稍后手动装」。同时评估通用壳 + 游戏包的形态（S2Arm 已经转向）作为后备 |
| 二进制 Manifest 改包名 | 只改 `package` 不够。模板里固定名字的 `<permission>`、`provider authorities`、AndroidX 自动生成的 `${applicationId}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` 也要跟着改，否则装第二款游戏会报 `INSTALL_FAILED_DUPLICATE_PERMISSION` / `CONFLICTING_PROVIDER` | 把它列进 `mkapk.py` 的金样测试 |
| V2 + V3 签名 | 方案 minSdk ≥ 24，V2 就够；V3 只在密钥轮换时才需要。S2Arm 的 `apk_sign.py`（来自 nx2android `nxnative/` 下的 MIT 代码）就是纯标准库的 V2 实现 | 先只做 V2，复用现成实现 |
| 密钥丢失 | `omninx-user.p12` 丢了，所有游戏都没法覆盖升级 | 首次出 Android 包时**强制引导备份**（这一步要写进 UI 设计） |
| 「APK 18～30 MB」 | 改写后的主模块加宿主 .so（S2Arm 单个 .so 就有 36.9 MB），大作很可能远超这个数 | 删掉具体数字，或者等实测后再写 |
| 产物合规 | 生成的 APK 里包含游戏代码 | README 和出包完成页明确写「仅限自用，禁止分发」（droidplay-core 就是这么写的） |

### 4.2 与 NX2Apple 相关的事实错误

| 文档说法 | 事实 |
|---|---|
| iOS / iPadOS 16+ | `frontend-ios` 是 **`.iOS(.v26)`**；iOS 16～17 只在社区分叉 `widmonstertony/nxnative` 里有 |
| 构建主机 macOS 15+ | 启动器本身 macOS 13+；但 **NVN 构建需要 macOS 26.6+ 和 Xcode 27.2** |
| NX2Apple 锁定 416 款 Profile | 锁定的 `eac92f34` 有 **261 款**（其中 Switch 2 22 款）。nxnative `d75d5dce` 的 447 款经核实属实 |
| 4 个特调引擎 | 实际是 **6 个**引擎：nxnative / **s2arm** / macnativegames / nxkit / kidwithsword / nolagkart |
| 特调引擎覆盖 Mac / iOS | MacNativeGames、nxkit、No Lag Kart **只支持 Mac**；Kid with Sword 在 iOS 上只能出独立 IPA；**只有 nxnative 能用共享壳** |
| iOS 共享壳 `com.nx2apple.shell.<TeamID>` | 实际是 `org.nxnative.shell`，被占用时才回退到 `org.nxnative.shell.<team>` |
| 数据目录只有 `NS Port Builder/` 一处 | 还有 `~/Library/Application Support/NX2Apple/`、`~/Library/Application Support/nxnative/<TID>/`（存档 `DM_SAVE` 在这里）、`~/Library/Caches/NX2Apple/`。**要做到数据隔离，必须给引擎打补丁改 `DM_SAVE` 路径** |
| 四层：OmniCore / OmniModel / OmniUI / OmniNX，严格逐层单向依赖 | 原结构是 NXCore / NXModel / **NXLauncher** / NX2Apple，规则是「可以依赖上面任意一层」 |
| 「老 iPhone BC→ASTC」是一个勾选项 | NX2Apple 里是**检测到 GPU 不支持 BC 时自动开启**（patch 0081）；改成手动勾选属于设计倒退 |
| S2Arm：Android 不支持 | 过时。S2Arm v0.7.0 已开放 Android Beta |

### 4.3 许可证合规

- **S2Arm 的 UI 文件是 Apache-2.0**：`LauncherTheme`、`LauncherView+Home`、`HomeBackdrop`、`PadControls`、`HomeLibraryState` 等。只要仿制或移植，就必须保留 Apache 文件头、附 NOTICE，并标注修改。OmniNX 整体可以用 MIT，但这些文件仍然是 Apache-2.0。现在 `THIRD_PARTY_LICENSES.md` 里写的「MIT / Apache-2.0」太含糊。
- `nx2android`：仓库级无许可证，**只有 `nxnative/` 子目录**可以按 MIT 使用。
- `nx2androidX`（nx2arm）和 `Hokkaido` 是 **GPL-3.0**：README 致谢可以留，但必须在 AGENTS.md 里写明「禁止拷贝代码」。
- `NOTICE` 里 droidplay-core 等条目的版权年份和持有人是推测出来的，要按对方 LICENSE 原文核实。

### 4.4 计划与工程管理

1. **顺序有风险**：Phase 1（UI 重做）排在 Android 可行性验证之前。应该先做 **1～2 周技术 Spike**：用 droidplay-core 的 CLI 给你的手机出一款游戏的 APK，同时用同一棵树出 Mac 版，确认三端同源可行，再投入 UI。
2. **缺少决策闸门**：每个 Phase 都要写「不达标就怎么办」，比如 Spike 两周内没有一款 3D 游戏进局，就转选项 B。
3. **缺少 MVP 定义**：现在的范围里有三端存档互推、金手指热生效、Amiibo、FSR、拼音首字母搜索、四指菜单、驱动管理……建议 MVP 只保留：**Home + 出包页（Mac + Android）+ 会话页 + adb 安装**。
4. **缺少真机矩阵和 CI**：没有说明手头有哪些测试机，也没有回归方案。至少要列出你自己的设备和 1 款 Switch 1 2D、1 款 3D、1 款 Switch 2 标杆游戏。
5. **数字是编出来的**：各平台的「预计约 6 / 8 / 10 分钟」、「30 秒～2 分钟」、「3 秒完成」、「缓存命中率 > 98%」、「120Hz 零掉帧」都没有测量依据。设计稿里应该改成占位符，或者写明来源。
6. **UI 大部分是移植，不是新写**：NX2Apple 已有引导向导、存档互传、手柄导航、金手指、构建队列、特调引擎推荐（`EngineUpstream.recommendedTunedEngine`）、按 TitleID 归组。S2Arm 已有 Home、Theme、Export、Session、FreeSpace。Phase 1 应该改写成「以 NX2Apple 前端为底座 + 移植 S2Arm 视图层 + 写一层薄适配」。注意 S2Arm 有超过 800 行的文件（`LauncherView` 882 行、`S2ArmLauncherModel` 2218 行）需要拆分。真正要新写的只有拼音首字母搜索和 Android 设备栏。

---

## 5. UI / UX 设计审核（02 文档 + 原型）

**整体评价**：视觉 Token、主次按钮翻转、默认折叠的抽屉加摘要胶囊、「不展示无效引擎」这几项设计合理，原型完成度也高（JS 语法检查通过，DOM 引用完整）。问题主要在**状态覆盖不全**和**引擎选择与存档互通之间的冲突**。

### 5.1 必须修改

1. **特调引擎和三端存档互通冲突**：比如王泪的 Mac 默认推荐 MacNativeGames，而 Android 只能用通用引擎。MacNativeGames 只有 5 款统一作品和 nxnative 存档互通；nxkit、s2arm 完全不互通。
   - 抽屉要改成**按平台分别显示所用引擎**（Mac: MNG ｜ Android: 通用）。
   - 选到存档不互通的引擎时，「存档互推」入口要变灰并说明原因。
   - 建议勾选了多个平台时，默认用通用引擎。
2. **缺少关键状态页**：
   - **出包失败 / 恢复页**。这是「说人话 + 一键修复」原则的核心场景，但设计稿里完全没有。
   - **Android 设备连接流程**：未授权（需要在手机上点「允许 USB 调试」）、多台设备、无线调试配对。
   - **推送前检查手机剩余空间**（16 GB 级别的推送）。
   - **每款游戏在 Android 上的兼容状态**：未验证 / 能进局 / 可玩，可以参照 droidplay-core 的 Game Status。没有这个，用户会对路线 B 初期的兼容性产生错误预期。
   - **首次出 Android 包时的签名密钥生成与备份引导**。
   - **导入冲突**：只有更新包没有本体、DLC 版本不匹配、`prod.keys` 太旧解不开新更新。
3. **四指唤出菜单和游戏自身的触屏冲突**：Switch 游戏本身支持多点触控，部分国产 ROM 也占用了多指手势。建议改成**手柄组合键（长按 − 加 +）+ 屏幕边缘小按钮**。另外 01 文档写的是「右上角齿轮或四指」，02 文档写的是「四指或侧边内滑」，两处要统一。
4. **数字和文案**：会话页和完成页里的「16.3 GB」「24 MB」「约 6 分钟」改成占位符。「一键出包」实际要点 2 次以上，建议改叫「出包…」或「导出到设备」。

### 5.2 建议优化

- Home 分组：原型里是「已出 Android 包」，02 文档写的是「最近游玩」，两边不一致。
- 手机端浮层的「毛玻璃」盖在 Vulkan SurfaceView 上开销很大，建议用纯半透明。
- 原型从 Google Fonts CDN 加载 Manrope，离线打开会回退字体，和「零依赖」的说法不符。建议内嵌字体或去掉这个说法。
- 「老款 iPhone 纹理转码」应保持自动；抽屉里只放一个「强制关闭」的诊断开关就够了。

---

## 6. 文档层面的问题

- **README 夸大**：README 用现在时介绍「核心能力」，徽章写着「Targets macOS · iOS 16+ · Android 14+」，但仓库里没有一行可运行的代码。顶部要加醒目的「设计阶段，尚无可运行代码」，能力表改成「规划」。
- 01 文档里 Tier A 写 Android 13+，README 和徽章写 Android 14+，前后不一致。另外 droidplay-core 支持 Android 10+，minSdk 需要重新决定。
- 00 文档的数据目录树里有 `toolchains/dotnet/`（构建时不需要，应删除），并且漏了引擎存档路径的隔离补丁。
- 01 文档的「Top 12 深坑」里有好几条的「根治方案」和 S2Arm 的实测做法相反：TLS 回退、vendorID 门控、64KB 信号栈、在 `JNI_OnLoad` 里预留地址。要按 2.1 节修正。
- 「Switch 2 在 12 GB 手机上可玩」：Switch 2 本机内存 12 GB，手机上 App 实际能用的往往只有 6～8 GB。Switch 2 大作应该建议 16 GB 内存起步，或者写明是「实验性」。

---

## 7. 修订版路线建议（选项 A）

```mermaid
flowchart LR
    D["决策 (本周)\n选项 A/B/C · 新品牌名\n反向域名"] --> S["Spike (1~2 周)\ndroidplay-core 锁版本\nCLI 出 1 款 APK 装到你的手机\n同树出 Mac 版"]
    S -->|"闸门: 2D+3D 各 1 款进局"| P0["Phase 0 (1 周)\n品牌隔离 · engine.py 指向 droidplay-core\n迁移 NX2Apple 必要补丁 · DM_SAVE 隔离"]
    S -->|"不达标"| B["转选项 B\n贡献给 droidplay"]
    P0 --> P1["Phase 1 (2~3 周)\nNX2Apple 前端底座\n+ 移植 S2Arm 视图层 (保留 Apache 头)\nMVP: Home/出包/会话/adb 安装"]
    P1 --> P2["Phase 2 (持续)\nAndroid 体验: 密钥备份 · 兼容状态\n存档互推 (内部存储) · 浮层菜单\n底层修复回馈上游"]
```

---

## 8. 评审待决议项（均已在 `05-decision-log.md` 结案）

1. **引擎路线**：选项 A（以 droidplay-core 为引擎，推荐）、B（向 droidplay 贡献 UI），还是 C（坚持从零写路线 B）？ → 见 D-001 / D-002
2. **品牌改名**：放弃冲突名 `OmniNX` 并选定新品牌名。 → 见 D-007（最终定名 `CastNX`）
3. **Android 产物形态**：每款游戏一个 APK（adb 安装为主），还是通用壳 + 游戏包？ → 见 D-004
4. **MVP 范围**：是否收敛为 Home、出包页（Mac + Android）、进度页与 adb 安装？ → 见 D-005
5. **测试设备**：确认手头验证机型与芯片参数。 → 见 D-006 / D-008
