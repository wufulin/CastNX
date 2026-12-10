# 01 · Android 端方案（路线 B′：基于 droidplay-core，每款游戏一个 APK）

> 状态：**已落地验收（v0.1.0～v0.5.0）**。前置决策：[05-decision-log.md](05-decision-log.md) D-001、D-004、D-006；实机报告见 [phase-s-spike-report.md](reviews/phase-s-spike-report.md)、[gate-g2-acceptance-report.md](reviews/gate-g2-acceptance-report.md) 与 [phase-p2-verification-report.md](reviews/phase-p2-verification-report.md)（已落地免 JDK `mkapk`/`apksign` 与双向存档互推）。
> 验证机：**OPPO Find X10**（天玑 9600 系列，Arm Mali / Immortalis 系 GPU，ColorOS）。
> 引擎演进：按 [D-016](05-decision-log.md)（Phase E0a），底座已切换为自有 MIT 仓库 `wufulin/karto-engine`（原生固化原 18 项补丁，与本规范 Android 约束完全兼容），后续性能与兼容性演进见 [08-karto-engine-spec.md](08-karto-engine-spec.md)。

## 1. 基本思路

droidplay-core（MIT）已经把 nxnative 移植到了 Android：Bionic 兼容层、NVN→Vulkan 回放（`gfx_vk.c` 加 40 多个 `.inc`）、AAudio、MediaCodec、libadrenotools，以及「每款游戏一个 APK」的 Game apps 模式（`--game-apk`）。**我们不重写这些，只做三件事**：

1. **集成**：锁定 droidplay-core 的版本，由 Mac 启动器驱动它的 `scripts/build_android_from_nsp.py`。
2. **补齐独立 APK 的闭环短板**（见第 3 节）：包名与密钥隔离、`--game-apk` 自动 adb 安装与 `.romfs` 免手动选文件寻址、游戏 APK 内置存档导出/导入、签名密钥强制备份、ColorOS 安装适配。
3. **回馈上游**：Mali 路径上的问题优先作为 droidplay-core 的 PR 提交。

---

## 2. 已核实的 droidplay-core 现状（2026-12-05，来自其源码与文档）

| 项 | 现状 |
|---|---|
| 系统与设备 | Android 10+，arm64，Vulkan；实测设备覆盖 Adreno 619～840、**Mali-G715（Pixel 9 Pro XL）**、Xclipse 950。作者原话是「Mali and Xclipse are newer to the project」 |
| 默认形态 | **一个启动器 App**（`org.nxnative.android`）装下所有游戏，通过 adb 推送到 `/sdcard/Android/data/org.nxnative.android/files/games/<tid>/` |
| 每款游戏一个 APK（`--game-apk`） | 调用 `make_game_app` → `dm/android/tools/build_apk.py --game-app <tid>`，默认包名 `org.nxnative.game.t<tid>`。总内容不超过 2 GiB（且文件数不超过 65,535）时直接打进单个 `.apk`；超出时在旁边生成 **`<name>.romfs`**（若有外置 DLC 会按对齐偏移拼接在 `.romfs` 尾部）。**原版 `--game-apk` 只在电脑本地生成文件，不包含 `adb install` 与 `adb push`，且手机首次启动需手动选 `.romfs` 文件** |
| 游戏 APK 的存档现状 | **没有导出存档的界面；卸载 App 会连带删除内部存档**；不随启动器批量更新，需重编后覆盖安装（相同签名覆盖安装会保留存档） |
| 构建依赖 | Python 3.12+（`lz4`、`capstone`、`fonttools`、`zbic`）、**.NET SDK 10**（编译运行 `nx_extract` 与着色器工具）、Android SDK（NDK、`build-tools 36.0.0` 含 `aapt2`/`d8`/`zipalign`/`apksigner`、`platforms/android-35`、`platform-tools` 含 `adb`）、CMake 3.22+、**JDK**（供 `build_apk.py` 的 `javac` 和 `keytool` 使用） |
| Turnip | 只在 Adreno（及 Xclipse 的 RADV）上生效；**在 Mali 上会被自动忽略** |
| 首次启动 | 要为当前 GPU 编译管线（例如 BDSP 在 S25 Edge 上需 80 秒），之后启动只需几秒 |
| 游戏内菜单 | 顶部 ≡ 按钮，或手柄的 Mode / Menu 键唤出暂停菜单。**没有四指手势** |

---

## 3. 我们要补的东西（MVP 与 P2 严格对齐 [03-implementation-plan.md](03-implementation-plan.md)）

| 阶段 | 项 | 做法 |
|---|---|---|
| **MVP（P0.2）** | **包名与密钥路径隔离** | 打补丁把 `org.nxnative.game.t<tid>` 改为 `app.karto.game.t<tid>`，密钥改为私有目录 `config/keystore/karto-user.p12`（不碰 `~/.android/nxnative-debug.jks`）。同步改写 Manifest 中所有包名派生字段（permission、provider authority、`*.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`）。门禁：两款游戏同机安装不报 `DUPLICATE_PERMISSION` 或 `CONFLICTING_PROVIDER` |
| **MVP（P0.3）** | **`--game-apk` 自动装机与 `.romfs` 免手选寻址** | 为 `--game-apk` 补齐装机链路：`adb install -r "<Game>.apk"`；若存在外置 `<Game>.romfs`，推送到免权限的 `/sdcard/Android/media/<pkg>/<Game>.romfs` 并写入哈希回执（下次重编 APK 若哈希一致直接跳过推送）。同时给 `GameStart.java` 打补丁：启动时优先自动挂载 `getExternalMediaDirs()` 下的 `.romfs`，仅在找不到时才回退原版手动文件选择器 |
| **MVP（P0.3）** | **游戏 APK 存档导出 / 导入 + 桌面备份** | 落实 [05-decision-log.md](05-decision-log.md) D-004 硬约束：在独立游戏 APK 暂停菜单补上 `[导出存档]`（写到 `Android/media/<pkg>/export/`，adb 与 MTP 均可直接读取）和 `[导入存档]`（从 `Android/media/<pkg>/import/` 经用户确认后拷入内部存储）；桌面端提供备份入口，并在完成页醒目提示「卸载游戏会删除存档」 |
| **MVP（P1.4）** | **空间预检与 ColorOS 安装引导** | 出包预检通过 `adb shell df /data` 检查手机剩余空间，不足时具名提示差额；`adb install` 阶段在进度页里程碑 ⑤ 提示「请在手机上确认安装（ColorOS 可能要求验证账号密码）」 |
| **MVP（P1.5）** | **签名密钥强制备份** | 首次出 Android 包时生成用户专属 `karto-user.p12`（或导入已有密钥并核验备份），未完成备份不允许继续出包 |
| **后续（P2.1）** | **免 JDK / 免 `build-tools` 精简打包** | 将 Java 壳预编译为 DEX 模板，引入 `mkapk.py` 与纯标准库 V2 签名器 `apksign.py`（均取自 `nx2android` 的 `nxnative/` MIT 子目录），省去用户机下载 JDK 与 Android `build-tools` |
| **后续（P2.3）** | **Mali 路径问题回馈上游** | 在 Find X10 上发现的渲染与性能问题，整理最小复现提交 PR 给 `droidplay-core` |

> **不做**：四指手势（会和游戏自身多点触控冲突；沿用 ≡ 按钮和手柄菜单键）、浮层毛玻璃效果、MVP 内的 Turnip 驱动管理界面（Find X10 是 Mali，不适用）。

---

## 4. 出包流水线（Mac 启动器 MVP 视角）

```mermaid
flowchart LR
    A["1. 预检\n工具链(.NET/SDK/NDK/CMake/JDK/adb)\n设备授权 · 手机剩余空间\n(NS1 校验 prod.keys)"] --> B["2. 解包\nnx_extract → ExeFS + RomFS.img\n(复用 build-seeds)"]
    B --> C["3. 构建宿主与着色器\npatch_nso.py (DM_TARGET=android)\nCMake/NDK 编 .so + spv_build/spv_android"]
    C --> D["4. 封装独立 APK\nMVP: build_apk.py (P2 升级为免 JDK mkapk)\n注入 Karto 独立包名 + 16KB 对齐 + 专属密钥签名"]
    D --> E["5. 安装与数据推送\nadb install -r (含 ColorOS 手机端确认提示)\n>2GB 时推送 .romfs 至 Android/media/<pkg>/ (同哈希跳过)"]
```

---

## 5. 底层技术注意事项（droidplay-core 已处理，打补丁时不要破坏）

以下内容来自对 S2Arm Android 和 nxnative 源码的核对，作为评审补丁的检查清单：

1. **TLS**：nxnative 改写器默认生成 Darwin TSD ABI（`tpidrro_el0 + 8*key`），Android 必须走 `DM_TARGET=android`。S2Arm 实测经由 `tpidr_el0 → TCB[-1]` 取 `bionic_tls` 至少 3 条指令，探测失败应直接报错而非静默回退。
2. **信号与红区**：必须走 libc `sigaction` 保留 ART `libsigchain`，非客户机地址转发给旧处理函数；altstack 至少 64 KB（S2Arm 用 256 KiB）。注意 Linux 无栈红区，避免在 `sp` 以下暂存寄存器被 Bionic 保留 RT 信号踩坏。
3. **地址空间**：客户机地址须在 2^39 以下，并在 `.so` 加载早期（constructor）完成保留。
4. **执行权限**：`targetSdk ≥ 29` 禁止对应用数据目录文件做可执行映射；改写模块拷入匿名内存后封为 `R|X`，外置驱动须先拷入内部存储。
5. **BC 纹理**：按格式逐个探测，只用 Compute 解码设备缺失的格式；不要按厂商硬门控（Xclipse 原生支持 BC）。
6. **16 KB 页对齐**：链接加 `-Wl,-z,max-page-size=16384`；APK 内 `.so` 必须 `ZIP_STORED` 且按 16 KB 对齐。
7. **WSI**：Surface 重建时热重建 `VkSwapchainKHR`，并使用 `preTransform` 预旋转。

---

## 6. Spike 验收清单（Phase S，在 Find X10 上做）

| # | 检查项 | 通过标准 |
|---|---|---|
| S1 | 设备画像 | 记录 `ro.board.platform`、GPU 型号、`getconf PAGE_SIZE`、Vulkan 版本和扩展、可用内存 |
| S2 | droidplay-core 原样构建 | 在 Mac 上配齐依赖后用其 CLI 对一款 2D 游戏执行 `--game-apk`，成功产出 `.apk`（及 `.romfs`） |
| S3 | ColorOS 安装与数据寻址 | `adb install` 成功，记录手机端弹出的每一步确认；若超 2 GB，验证 `.romfs` 放置与加载流程 |
| S4 | 2D 游戏进局 | 能玩，记录帧率 |
| S5 | 3D 游戏进局 | 一款 Switch 1 的 3D 游戏进局（优先选 droidplay-core 在 Mali 上验证过的游戏） |
| S6 | 同树出 Mac 版 | 用同一棵 droidplay-core 树出 Mac `.app` 并能运行，证明三端同源可行 |
| S7 | 存档往返 | 验证 Mac 存档与手机独立 APK 内部存档的导入/导出往返可读 |
| S8 | 包名隔离验证 | 改包名后的两款独立游戏 APK 能同时安装在 Find X10 上 |

**闸门 G1**：S2～S6 有任意一项在两周内无法通过，回到 [05-decision-log.md](05-decision-log.md) 重新评估（例如向 droidplay 贡献 UI，或补充 Adreno 测试机）。
