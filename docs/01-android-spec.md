# 01 · Android 端方案（路线 B′：基于 droidplay-core，每款游戏一个 APK）

> 状态：**设计阶段**。前置决策：[05-decision-log.md](05-decision-log.md) D-001、D-004、D-006。
> 验证机：**OPPO Find X10**（天玑 9600 系列，Arm Mali / Immortalis 系 GPU，ColorOS）。

## 1. 基本思路

droidplay-core（MIT）已经把 nxnative 移植到了 Android：Bionic 兼容层、NVN→Vulkan 回放（`gfx_vk.c` 加 40 多个 `.inc`）、AAudio、MediaCodec、libadrenotools，以及「每款游戏一个 APK」的 Game apps 模式（`--game-apk`）。**我们不重写这些，只做三件事**：

1. **集成**：锁定 droidplay-core 的版本，由 Mac 启动器驱动它的 `scripts/build_android_from_nsp.py`。
2. **补齐体验短板**（见第 3 节）：免 JDK 打包、存档导出、签名密钥备份、ColorOS 适配、包名隔离。
3. **回馈上游**：Mali 路径上的问题优先作为 droidplay-core 的 PR 提交。

---

## 2. 已核实的 droidplay-core 现状（2026-12-05，来自其 `README.md` 和 `docs/android.md`）

| 项 | 现状 |
|---|---|
| 系统与设备 | Android 10+，arm64，Vulkan；实测设备覆盖 Adreno 619～840、**Mali-G715（Pixel 9 Pro XL）**、Xclipse 950。作者原话是「Mali and Xclipse are newer to the project」 |
| 默认形态 | **一个启动器 App**（`org.nxnative.android`）装下所有游戏，通过 adb 推送 |
| 每款游戏一个 APK | `--game-apk`，包名 `org.nxnative.game.t<title ID>`。数据小于 2 GB 时打进 APK，否则旁边生成一个 `<name>.romfs`，首次启动时让用户选择这个文件；另有 `--xapk` 选项 |
| 游戏 APK 的缺陷 | **没有导出存档的界面；卸载会连带删除存档**；不随 DroidPlay 更新，要重编后覆盖安装（覆盖安装会保留存档） |
| 构建依赖 | Python 3.12+、**.NET SDK 10**、Android SDK + NDK、CMake 3.22、build-tools、**JDK（用于 keytool 和 javac）**、adb |
| Turnip | 只在 Adreno 和 Xclipse 上生效；**在 Mali 上会被忽略** |
| 首次启动 | 要为当前 GPU 编译管线，例如 BDSP 在 S25 Edge 上需要 80 秒，之后启动只要几秒 |
| 游戏内菜单 | 顶部 ≡ 按钮，或手柄的 Mode / Menu 键，可以唤出暂停菜单（切换触屏布局、帧率计数等）。**没有四指手势** |
| 存档位置 | 启动器 App 内部存储的 `saves/<title ID>`；导入时走 adb 可写的 `files/import/<title ID>/`，App 端确认后才生效 |

---

## 3. 我们要补的东西（按 MVP 优先级）

| 优先级 | 项 | 做法 |
|---|---|---|
| P0 | **包名隔离** | 打补丁把 `org.nxnative.game.t<tid>` 改成 `io.github.wufulin.castnx.game.t<tid>`，避免和用户手机上已装的 DroidPlay 冲突。同时改写所有由包名派生的字段：permission、provider authority、AndroidX 自动生成的 `*.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`。门禁：两款游戏装在同一台手机上不报 `INSTALL_FAILED_DUPLICATE_PERMISSION` 或 `CONFLICTING_PROVIDER` |
| P0 | **签名密钥** | 首次出 Android 包时，生成用户专属密钥 `castnx-user.p12`，并**强制引导备份**（导出到用户选择的位置）。丢了密钥，所有游戏都没法覆盖升级 |
| P0 | **游戏 APK 的存档导出 / 导入** | 在 APK 的暂停菜单里加「导出存档」，导出到 `Android/media/<pkg>/export/`，这个目录 adb 和 MTP 都能读，桌面端可以直接拉取。导入走 `Android/media/<pkg>/import/`，由 App 确认后落地到内部存储。**存档本体始终放在内部存储** |
| P0 | **卸载提醒** | 出包完成页和启动器里写明「卸载游戏会删除存档，请先备份」；桌面端提供「把手机存档备份到这台 Mac」 |
| P1 | **免 JDK 打包** | droidplay-core 现在需要 JDK（keytool、javac）。改法：Java 壳由我们预编译成 DEX 模板随发行版提供；签名改用纯 Python 的 V2 签名器（nx2android `nxnative/dm/android/apk/apksign.py`，MIT，S2Arm 的 `apk_sign.py` 也来自它）；`mkapk.py` 同样取自 nx2android 的 `nxnative/` 子目录（MIT）。**NDK 和 .NET 是否能省，要在 Spike 里确认**：着色器翻译可能依赖 .NET 构建的工具 |
| P1 | **ColorOS 安装流程** | ColorOS 首次通过 USB 安装通常要在手机上确认（可能还要登录账号、关闭「权限监控」）。UI 里要有「请在手机上确认安装」的等待状态和图文指引。**具体开关以 Find X10 实测为准** |
| P1 | **安装前检查手机剩余空间** | `adb shell df /data`；空间不够时具名提示还差多少 |
| P2 | Mali 路径的问题 | 在 Find X10 上发现的渲染和性能问题，整理复现步骤后提交给上游 |

> **不做**：四指手势（会和游戏自己的多点触控冲突；droidplay-core 已有 ≡ 按钮和手柄菜单键）、浮层毛玻璃效果、MVP 内的驱动管理界面（Find X10 是 Mali，用不了 Turnip）。

---

## 4. 出包流水线（Mac 启动器视角）

```mermaid
flowchart LR
    A["预检\nNDK/adb/Python/.NET 就绪\n设备已授权 · 剩余空间"] --> B["解包\nnx_extract → ExeFS + RomFS.img\n(复用 build-seeds)"]
    B --> C["droidplay-core 构建\npatch_nso.py (DM_TARGET=android)\n宿主 .so + SPIR-V (spv_build/spv_android)"]
    C --> D["打包\nmkapk: 包名改写 + 图标 + 16KB 对齐\n纯 Python V2 签名"]
    D --> E["adb 安装\nadb install -r\n(ColorOS 需在手机上确认)"]
    E --> F["数据\n小于 2GB: 已在 APK 内\n大于 2GB: 推送 .romfs 到可读目录\n首启选择一次"]
```

### 关于大于 2 GB 的游戏数据

droidplay-core 的游戏 APK 会让用户首次启动时**手动选择** `.romfs` 文件。体验上可以改进：adb 把文件推送到 `Android/media/<pkg>/` 后，游戏 App 自动在这个目录里查找（不需要任何权限）。如果手动选择的步骤不可避免，就在出包完成页明确提示。**具体以 Spike 实测为准**。

---

## 5. 底层技术注意事项（droidplay-core 已处理，集成时不要破坏）

以下内容来自审核时对 S2Arm Android 和 nxnative 源码的核对，作为评审补丁的检查清单：

1. **TLS**：nxnative 改写器生成的代码写死了 Darwin 的 TSD ABI（`tpidrro_el0 + 8*key`），所以 Android 必须单独生成代码（`DM_TARGET=android`）。S2Arm 的做法是经由 `tpidr_el0 → TCB[-1]` 拿到 `bionic_tls`，至少 3 条指令，探测失败就直接报错。
2. **信号**：必须走 libc 的 `sigaction`，以保留 ART 的 sigchain；非客户机地址要转发给旧的处理函数。altstack 至少 64 KB（S2Arm 用 256 KiB）。**红区问题**：改写块会把寄存器暂存到 `sp` 以下，而 Linux 没有红区，Bionic 保留的 RT 信号可能踩坏这些数据。
3. **地址空间**：客户机地址要在 2^39 以下。要在 .so 加载早期（constructor）完成预留：S2Arm 预留 72 GiB，nxnative 在 Mac 上的 alias 区，Switch 1 是 64 GB、Switch 2 是 128 GB。
4. **执行权限**：targetSdk ≥ 29 不允许对 App 数据文件做可执行映射。改写后的模块要拷进匿名内存，再封成 R|X；外部驱动要先拷进内部存储。
5. **BC 纹理**：按格式逐个探测，只解码设备缺的格式。不要按厂商一刀切：Xclipse（RDNA）原生支持 BC，Mali 要实测。
6. **16 KB 页**：链接时加 `-Wl,-z,max-page-size=16384`；APK 内的 `.so` 必须 STORED 存储并按 16 KB 对齐。门禁可参考 S2Arm 的 `verify-apk.py`。
7. **WSI**：Surface 销毁或重建后，要热重建 swapchain；用 `preTransform` 做预旋转。

---

## 6. Spike 验收清单（Phase S，在 Find X10 上做）

| # | 检查项 | 通过标准 |
|---|---|---|
| S1 | 设备画像 | 记录 `ro.board.platform`、GPU 型号、`getconf PAGE_SIZE`、Vulkan 版本和扩展、可用内存 |
| S2 | droidplay-core 原样构建 | 在 Mac 上用它的 CLI 对一款 2D 游戏执行 `--game-apk`，成功出包 |
| S3 | ColorOS 安装 | `adb install` 成功，记录手机上弹出的每一个确认步骤 |
| S4 | 2D 游戏进局 | 能玩，帧率达标 |
| S5 | 3D 游戏进局 | 一款 Switch 1 的 3D 游戏进局（优先选 droidplay-core 在 Mali 上标注过的游戏） |
| S6 | 同树出 Mac 版 | 用同一棵 droidplay-core 树出 Mac `.app` 并能运行，证明三端同源可行 |
| S7 | 存档往返 | Mac 存档导入手机后能读档；手机存档导出后能在 Mac 读档 |
| S8 | 包名补丁 | 改包名后的两款游戏能同时安装 |

**闸门**：S2～S6 有任意一项在两周内无法通过，回到 [05-decision-log.md](05-decision-log.md) 重新评估，例如改为向 droidplay 贡献 UI，或者换测试设备。
