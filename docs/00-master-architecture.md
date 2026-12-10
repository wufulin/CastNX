# 00 · 总体架构（四端版）

> 状态：**已落地（v0.5.0 · 28/28 里程碑全部完成）**。品牌名为 **Karto**（反向域名 `app.karto`，决策见 [05-decision-log.md](05-decision-log.md) D-013 / D-015）；按 [D-016](05-decision-log.md)（Phase E0a），四端同源通用引擎底座已切换至自有 MIT 引擎仓 **`wufulin/karto-engine`**（详案见 [08-karto-engine-spec.md](08-karto-engine-spec.md)），所有标识在代码里统一从 `BrandConfig` / `brand.rs` / `brand_config.py` 读取。

## 1. 定位

一个产品，把用户自己合法提取的 Switch 1 / Switch 2 游戏变成 **macOS、iOS、Android、Windows 11 x64** 上的原生程序，并给出暗色主机风格的零配置体验。

**差异化**：

1. 同类项目最多覆盖两三端：droidplay 覆盖 Mac / iPhone / Android，S2Arm 覆盖 Mac / iOS / Android，kirikae 覆盖 Windows / Linux。我们是**唯一的四端**。
2. 一个游戏库，四端出包；Mac 和 Windows 两个启动器的体验保持一致。
3. 存档在不同平台与引擎之间统一管理快照与迁移（互通边界见第 6 节）。

**不做的事**：不分发任何游戏、密钥或固件；不提供「分享 APK / EXE」入口。产物里含有游戏代码，仅供自用。

---

## 2. 关键技术事实：为什么是「两大引擎家族」

| | ARM64 家族（Mac / iOS / Android） | x86-64 家族（Windows 11 x64，不支持 Windows on Arm） |
|---|---|---|
| CPU 执行方式 | 游戏自身的 ARM64 指令**原生执行**，构建期只改写操作系统不允许的指令（TLS、x18、svc 等） | x86-64 处理器不能执行 ARM64 指令，只能**重编译**：构建期 AOT 或运行时 JIT |
| 引擎底座 | **[`wufulin/karto-engine`](https://github.com/wufulin/karto-engine)**（MIT，D-016；基于 `droidplay-core` / `nxnative` 血统，原生固化四端适配） | **`karto-engine` x64 宿主**（`dynarmic` JIT，0BSD + MIT，**四端同源**，已落地）；单作特调 `totk-pc-recomp`、`mkw-recomp`（MIT）；早期候选 `kirikae` 已按 [D-011](05-decision-log.md) 退役 |
| HLE 系统服务 | nxnative 的 C 版 HLE（`dm/host`） | `droidplay-x64` 复用同一套 `dm/host` C 版 HLE |
| 图形 | Apple 走 NVN→Metal（`nvn_mtl.m`）；Android 走 NVN→Vulkan 回放（`gfx_vk.c`） | Vulkan（`droidplay-x64` 复用 `gfx_vk.c`） |

> 结论：「四端」指的是一个产品 + 统一归组与存档仓库 + 两大引擎家族，**不是一个二进制引擎跑四端**。随着 Phase W2（`droidplay-x64`，决策 D-010）与 D-011 落地，Windows 通用引擎已与 ARM64 三端共用同一套 `dm/host` HLE、Profile、`RomFS.img`、`build-seeds`、Vulkan 回放与 `DM_SAVE` 存档（见 [04-windows-spec.md](04-windows-spec.md)）。

---

## 3. 系统拓扑

```mermaid
flowchart TB
    subgraph Launchers["1. 启动器 (共享设计 Token 与交互规范)"]
        MacL["macOS 启动器 (SwiftUI)\n目标: Mac · Android · iOS"]
        WinL["Windows 启动器 (Tauri 2 + Rust)\n目标: Windows x64 · Android"]
    end

    subgraph CommonAssets["2A. 四端通用资产层"]
        Import["导入与归组\n按 TitleID 合并本体/更新/DLC\n(NS1 用 prod.keys; NS2 .nup/导出目录免密钥)"]
        Saves["存档仓库 (Save Vault)\n按 TitleID 管理备份快照与迁移"]
    end

    subgraph NxAssets["2B. nxnative 系专属构建缓存"]
        Extract["nx_extract 解包 (.NET 10 构建)\nExeFS + RomFS.img (DMROMFS1) + NACP/图标"]
        Seeds["build-seeds 构建种子\n删除原始 NSP 后仍可重新出包"]
    end

    subgraph Arm64["3A. ARM64 引擎家族: karto-engine (锁定提交, MIT)"]
        Rewriter["patch_nso.py 改写器\nDM_TARGET = apple / android"]
        HLE["dm/host C 版 HLE"]
        Metal["Apple: NVN→Metal\n(可选 Mac 单作特调)"]
        Vk["Android: NVN→Vulkan 回放"]
        Apk["每款游戏一个 APK\n(免 JDK mkapk/apksign + 用户专属签名)"]
    end

    subgraph X64["3B. x86-64 引擎家族 (Windows 11 x64)"]
        DynX64["karto-engine x64 宿主 (dynarmic JIT, 四端同源)"]
        Tuned["单作特调: totk-pc-recomp · mkw-recomp"]
    end

    MacL --> Import
    WinL --> Import
    Import --> Extract --> Seeds
    Seeds --> Rewriter --> HLE
    HLE --> Metal
    HLE --> Vk --> Apk
    Seeds -->|"四端同源宿主复用"| DynX64
    Import -->|"原件 / .nup 直读"| Tuned
    Saves -.-> HLE
    Saves -.-> DynX64
```

---

## 4. 品牌与数据隔离

| 维度 | 取值 |
|---|---|
| 反向域名 | `app.karto`（独立项目命名空间，不含个人名称，见 D-015） |
| macOS 启动器 Bundle ID | `app.karto.mac` |
| macOS 游戏产物 Bundle ID | `app.karto.macgame.<tid16>` |
| Android 游戏 APK 包名 | `app.karto.game.t<tid16>`（小写） |
| iOS 共享壳（后续） | `app.karto.shell` |
| macOS 数据根目录 | `~/Library/Application Support/Karto/` |
| Windows 数据根目录（后续） | `%LOCALAPPDATA%\Karto\` |
| 引擎存档路径 | **必须打补丁**：nxnative 默认把存档写到 `~/Library/Application Support/nxnative/<TID>/`（`DM_SAVE`），要改到我们自己的数据根目录下，否则会和本机已装的 NX2Apple / nxnative 共用存档 |

与本机已安装工具的隔离对照（已按源码核实）：

| 工具 | 实际占用的标识与路径 |
|---|---|
| NX2Apple | `org.nxnative.NSPortBuilder`；`~/Library/Application Support/NS Port Builder/`、`…/NX2Apple/`、`…/nxnative/<TID>/`、`~/Library/Caches/NX2Apple/`；共享壳 `org.nxnative.shell` |
| S2Arm | `org.s2arm.*`；`~/Library/Application Support/S2Arm/`；`~/.s2arm/` |
| droidplay | Android 端 `org.nxnative.android`、`org.nxnative.game.t<tid>`；桌面端 `%LOCALAPPDATA%\nxnative\`、`~/.local/share/nxnative/android/`、`~/.android/nxnative-debug.jks` |

> 注意：droidplay-core 默认的 Android 包名 `org.nxnative.game.t<tid>` 与签名密钥路径 `~/.android/nxnative-debug.jks` 必须改成我们自己的独立包名与私有密钥路径，否则会和用户设备上已经安装的 DroidPlay 游戏冲突。

---

## 5. macOS 数据目录

```text
~/Library/Application Support/Karto/
├── config/
│   ├── preferences.json
│   └── keystore/karto-user.p12     # Android 专属签名密钥（首次出包时生成，并强制引导备份）
├── keys/prod.keys                   # Switch 1 解密密钥（Switch 2 .nup / 导出目录无需此文件）
├── library/
│   ├── catalog.json                 # 游戏库：路径引用、版本、各平台出包状态
│   └── covers/
├── engines/
│   ├── arm64/                       # droidplay-core 锁定版本 + 补丁队列生成的引擎树
│   └── tuned/                       # Mac 单作特调引擎（MacNativeGames / Kid with Sword / No Lag Kart，按需拉取）
├── toolchains/                      # 按需下载到私有目录，不污染系统全局环境
│   ├── venv/                        # Python 3.12+ 隔离环境（lz4, capstone, fonttools, zbic 等）
│   ├── dotnet/                      # .NET SDK 10（droidplay-core 构建与运行 nx_extract / dmsh_xlate 必需）
│   ├── cmake/                       # CMake 3.22+（编译 Android 原生宿主 .so）
│   ├── jdk/                         # OpenJDK 21（MVP 阶段供 droidplay-core build_apk.py 的 javac/keytool 使用；P2 免 JDK 后可省）
│   └── android-sdk/                 # NDK + build-tools (aapt2/d8/zipalign/apksigner) + platforms/android-35 + platform-tools (adb)
├── build-seeds/<TitleID16>/         # nxnative 系持久化构建种子
├── exports/
│   ├── mac/<Game>.app
│   └── android/<TitleID16>/
│       ├── <Game>.apk               # 每款游戏独立的签名 APK（< 2 GiB 小游戏可直接内嵌数据）
│       └── <Game>.romfs             # > 2 GiB 或勾选外置时的游戏数据（含对齐拼接的外置 DLC）
└── saves/<TitleID16>/               # Mac 端存档（引擎打补丁后写到这里）+ 从手机备份拉回的快照
```

---

## 6. 跨端复用：哪些成立，哪些要验证

| 复用项 | 结论 | 依据 |
|---|---|---|
| `RomFS.img`（DMROMFS1）在 Mac / Android 之间复用 | **成立（解包层）** | `nx_extract --romfs-image` 生成一次 `RomFS.img`；Mac 直接使用，Android `--game-apk` 小于 2 GiB 时打进 APK，大于 2 GiB 时克隆（或拼接外置 DLC）为 `<Game>.romfs` |
| 着色器 SPIR-V 两端共用 | **部分成立** | `dmsh_xlate` 先产出 SPIR-V。Apple 端还要经过 `spirv-cross` 转 MSL 并在 MSL 层做修补；Android 端由 droidplay-core 的 `spv_build.py` 和 `spv_android.py` 处理。中间拆分可共享，最终产物两端各做一份 |
| `build-seeds` | **已移植，供四端同源引擎复用** | 覆盖 Mac / iOS / Android 及 Windows `droidplay-x64`。**单作特调 `totk-pc-recomp` / `mkw-recomp` 不能读取 `RomFS.img` 或 `build-seeds`**，它们直接读取原始 NSP/NSZ 或 `.nup` |
| Mac ↔ Android 存档（含特调引擎边界） | **同源引擎成立，特调按引擎区分** | 通用引擎（droidplay-core）、`Kid with Sword`（时之笛 NS2）与 `No Lag Kart`（马车世界）共用 `dm/host` 存档结构，互通；`MacNativeGames` 仅 5 款统一构建作品（含王国之泪、旷野之息、时之笛 NS2、咚奇刚 蕉力全开、Pokopia）支持共享存档，其余 7 款独立移植及 `nxkit` / `s2arm` 不互通 |
| ARM64 ↔ Windows（`droidplay-x64`）存档 | **实机双向验收通过** | 与 Mac / iOS / Android 共用 `DM_SAVE` 布局与标准 `saves/<TID>/` 便携 ZIP（详录见 [phase-w3-save-migration-report.md](reviews/phase-w3-save-migration-report.md)） |

---

## 7. 引擎仓库组织

沿用 NX2Apple 的 `tools/engine.py` 模式，并把底座换成 droidplay-core：

- `.upstream-ref`：锁定 droidplay-core 的某个提交。之所以不直接锁 nxnative，是因为 droidplay-core 会自行合并 nxnative 上游（例如 2026-11-09 一次合入了 626 个提交）。
- `patches/`：
  - `brand/`：包名、签名密钥路径、数据目录、`DM_SAVE` 路径的隔离；
  - `apple/`：从 NX2Apple 的 45 个补丁里精选后 rebase 过来；
  - `android/`：`--game-apk` 自动安装与 `.romfs` 推送/自动寻址、游戏 APK 暂停菜单存档导出/导入、以及 P2 阶段的免 JDK 精简打包。
- 原则：**能回馈上游的改动，先提交给 droidplay-core**；补丁队列只放上游不接受，或者只和品牌相关的改动。
- 已知代价：
  - droidplay-core 目前有 167 个 Profile，nxnative 有 447 个，存在滞后；
  - NX2Apple 的补丁是基于 nxnative 写的，rebase 会有冲突。

---

## 8. 许可证边界

| 来源 | 许可证 | 使用方式 |
|---|---|---|
| droidplay-core、nxnative、NX2Apple、MacNativeGames、kid-with-sword-remake、no-lag-kart、BananaNative、Swap2-Native、totk-pc-recomp、mkw-recomp | MIT | 可以纳入代码或作为按需拉取引擎，保留版权声明 |
| S2Arm | Apache-2.0 | **不纳入仓库**（见 D-012：macOS 启动器视图已全部净室重写为纯 MIT） |
| dynarmic | 0BSD | 可以纳入代码 |
| nx2android | 仓库级无许可证 | **只有 `nxnative/` 子目录**能按 MIT 使用（例如 `mkapk.py`、`apksign.py`） |
| nx2androidX（nx2arm）、Hokkaido、dkb-pc-recomp、ssbu-recomp、smo-recomp、switch2-recomp | GPL-3.0 | **禁止拷贝代码**。最多作为外部程序由用户自行下载和运行 |
| Switch2RECOMP | AGPL-3.0 | 不集成 |
| LASRecomp、cruisn-blast-recomp、zeldaret/botw、OdysseyDecomp | 无许可证或 NOASSERTION | 不集成 |
