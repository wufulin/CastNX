# Phase W1 · Windows 11 x64 启动器 MVP 双端出包实机验收报告

> 验收时间：2026-12-08 · 测试主机：`wufulin win11`（Windows 11 家庭版 中文版 `10.0.26200` · `AMD64` · 20 线程 · `31.63 GiB` RAM · `NVIDIA GeForce RTX 4060 Laptop GPU` / Vulkan `1.3.278`）
> 验收目标（[feature_list.json](../../feature_list.json) `W1`）：**在 Windows 11 x64 独立完成 Windows `.exe` 与 Android 独立 `.apk` 双端出包，全程无需 Mac、无需 JDK、无需 Android `build-tools`。**

## 1. 验收结论

**PASS（Phase W1 达标闭环）**：在 `wufulin win11` 上通过 `castnx-win.exe` / `castnx-core` 完成全部 11/11 项工具链自检、Switch 1 密钥与游戏入库、D-004 签名密钥强制备份校验，并从原始加密《宝可梦 剑》游戏文件夹一次性产出 **Windows 11 x64 原生 PE64 `.exe`** 与 **16 KB 对齐免 JDK Android 独立 `.apk` + `.romfs`**，实机 `castnx-win.exe` 窗口成功展示双端已出包状态（`全部 1` · `Windows 可玩 1` · `已出 Android 包 1` · `WIN` + `APK` 徽标）。

## 2. 工具链与零 JDK 隔离环境核验

执行 `castnx-core-cli.exe probe D:\CastNX`（`CASTNX_DATA_DIR=D:\CastNX-Data`），全部 `11/11` 组件实测就绪（`allReady: true`）：

| 组件 | 状态 | 实测路径 / 详情 |
|---|---|---|
| 宿主架构（D-008） | ✅ 就绪 | `windows / x86_64`（Windows on Arm 拒绝逻辑生效） |
| Vulkan 1.3 显卡驱动 | ✅ 就绪 | `NVIDIA GeForce RTX 4060 Laptop GPU · Vulkan 1.3.278`（驱动 `555.97`） |
| Rust 工具链 | ✅ 就绪 | `rustc 1.100.1` · `C:\Users\wu_fu\.cargo\bin\cargo.exe` |
| MSVC 链接器 | ✅ 就绪 | `D:\BuildTools`（VS 2022 Build Tools C++，排除 Git GNU `link.exe`） |
| Windows 通用引擎 | ✅ 就绪 | `D:\CastNX-Data\engines\x64\kirikae\kirikae-0.1.2-windows-x64\kirikae.exe` |
| `droidplay-core` 引擎 | ✅ 就绪 | `D:\CastNX\engine`（`f9c4792d9a86` + 9 补丁，`e561218e8c82`） |
| 免 JDK DEX 模板 | ✅ 就绪 | `D:\CastNX\tools\dex_template\classes.dex`（`161,116 B`） |
| Python 3.12+ 隔离环境 | ✅ 就绪 | `D:\CastNX-Data\toolchains\venv\Scripts\python.exe`（`Python 3.12.16` + `lz4/capstone/fonttools/zbic/backports.zstd`） |
| `.NET SDK 10` | ✅ 就绪 | `D:\CastNX-Data\toolchains\dotnet\dotnet.exe`（`10.0.404`） |
| OpenSSL（免 JDK PKCS#12） | ✅ 就绪 | `C:\Program Files\Git\usr\bin\openssl.exe` |
| Android NDK / CMake / adb | ✅ 就绪 | `D:\CastNX-Data\toolchains\android-sdk`（仅 `platform-tools` + `cmake;3.22.1` + `ndk;28.2.13676358`，**未装 JDK、未装 `build-tools`、未装 `platforms`**） |

## 3. D-004 签名密钥门禁与入库核验

- **入库归组**：导入 `prod.keys` 与 `D:\CastNX-Data\games\PokemonSword`（本体 `[0100ABF008968000][v0].xci` + 更新 `v458752` `.nsp` + 2 项 DLC `.nsp`），`castnx-core` 自动归组为单条记录 `0100ABF008968000`（`hasBase: true`、`hasUpdate: true`、`dlcCount: 2`）。
- **D-004 强制备份门禁**：调用 `keystore::generate_and_backup` 经 Git OpenSSL 免 JDK 生成 `D:\CastNX-Data\config\keystore\castnx-user.p12`，备份至 `D:\CastNX-Data\backups\w1-key-backup\castnx-user.p12` 并核验 SHA-256 完全一致（`ebe45d954e35f9be...`）。

## 4. 双端端到端出包实测数据（《宝可梦 剑》 `0100ABF008968000`）

### 4.1 Windows 11 x64 原生 `.exe`（`Kirikae v0.1.2` + 自动解密包装器）
- **输入**：原始加密目录 `D:\CastNX-Data\games\PokemonSword`（含本体 `.xci`）+ `D:\CastNX-Data\keys\prod.keys`。
- **执行链路**：`tools/windows_kirikae_build.py` 自动调用 `.NET 10` `nx_extract.exe` 解密至 `D:\CastNX-Data\build-work\0100ABF008968000\kirikae-dump`（`ExeFS 6` 文件 `31.9 MB`，`RomFS 41,702` 文件 `9,707.6 MB`），随后调用 `kirikae.exe build` 提升 `157,156` 个函数（`9,210,487 / 9,795,824` 可达指令）并经 MSVC 链接。
- **实测耗时**：全链路 **`192.57 s`**（其中 Kirikae 代码生成 `19.2 s` + Cargo `release` 链接 `14.6 s`，共 `40 s`）。
- **成品核验**：
  - 路径：`D:\CastNX-Data\exports\windows\Pokemon Sword\kirikae-dump.exe`
  - 体积：**`438,749,184` 字节（`418.42 MiB`）**
  - 二进制头验证：`PE\x00\x00`，`machine=0x8664`（标准 Windows x64 PE64 可执行文件）。

### 4.2 免 JDK Android 独立 `.apk` + `.romfs`（`droidplay-core` + NDK/CMake + `mkapk`/`apksign`）
- **输入**：`D:\CastNX-Data\games\PokemonSword`（本体 + `v458752` 更新 + 2 项 DLC）+ `prod.keys`。
- **全 8 阶段实测记录**：
  1. `build nx_extract`：`0.003 s` ✅
  2. `extract v458752`：`85.58 s`（`50,500` 文件 / `12.2 GB`）✅
  3. `rewrite`（`main, subsdk0, subsdk1, sdk`）：`63.54 s` ✅
  4. `extract DLC`（2 项 DLC）+ 写出共享 `build-seeds`（`D:\CastNX-Data\build-seeds\0100ABF008968000`）：`0.38 s` ✅
  5. `shader split`：`68.56 s`（`41,516` 个着色器）✅
  6. `shaders for Vulkan`：`380.73 s`（`41,516` 全部翻译成功、`0` 失败、`0` 跳过）✅
  7. `Android host`（Windows 原生 NDK + CMake + Ninja）：`34.08 s`（产出 `libdmhost_0100ABF008968000.so`）✅
  8. `game app`：`spv.zip` 压缩 + 免 JDK `mkapk`/`apksign v2` 签名封包（APK 打包签名仅耗时 **`6.89 s`**）+ `.romfs` 输出 ✅
- **成品核验**：
  - APK：`D:\CastNX-Data\exports\android\0100ABF008968000\Pokémon Sword.apk`（**`987,989,398` 字节 / `942.22 MiB`**）
  - 外部 RomFS：`D:\CastNX-Data\exports\android\0100ABF008968000\Pokémon Sword.romfs`（**`13,015,193,332` 字节 / `12.12 GiB`**）
  - **16 KB 对齐门禁**（`tools/spike_profile.py verify-apk`）：**PASS** — 全部 4 个 `.so`（`libdmhost_0100ABF008968000.so @ 0x2c000`、`libadrenotools.so @ 0xba0000`、`libhook_impl.so @ 0xbf4000`、`libmain_hook.so @ 0xc38000`）均为 `ZIP_STORED` 且严格 16 KiB 对齐。
  - **签名与品牌隔离核验**：APK Signature Scheme v2 魔数 `APK Sig Block 42` 有效（`cd_off=0x3ae377b0`）、二进制 `AndroidManifest.xml` 含隔离包名 `io.github.wufulin.castnx.game.t0100abf008968000`、`classes.dex` 为 `161,116 B` 预编译模板、`resources.arsc` 与 `assets/game/spv.zip`（`949,467,254 B`）均为 `ZIP_STORED`。

### 4.3 `castnx-win.exe` 实机桌面窗口与持久化核验
- `D:\CastNX-Data\library\catalog.json` 已持久化 `exportedPlatforms: ["windowsX64", "android"]` 与全部真实产物路径。
- 在 Windows 11 实机拉起 `D:\CastNX\windows\target\debug\castnx-win.exe`（`PID=17752`，`TITLE=CastNX`），实机截屏验证深色 Windows 11 标题栏、CastNX 徽标与 `Windows 11 x64` 标签、顶部分类计数（`全部 1` · `Windows 可玩 1` · `已出 Android 包 1`）及 `Pokemon Sword` 卡片双徽标（`WIN` + `APK`）全部正常渲染，随后优雅关闭。

## 5. 现场捕获并闭环修复的 Windows 真机缺陷

1. **中文 Windows 11 GBK 编码崩溃**：`build_ipa_from_nsp.py` 在收集 `.NET 10` 中文输出写日志时触发 `UnicodeEncodeError: 'gbk'` → 在 [windows_engines.rs](../../windows/crates/castnx-core/src/windows_engines.rs) 为双端出包环境永久注入 `PYTHONUTF8=1` 与 `PYTHONIOENCODING=utf-8`。
2. **Windows 管道并发死锁风险**：[runner.rs](../../windows/src-tauri/src/runner.rs) 改为双线程并发读取 `stdout` 与 `stderr` 经 `mpsc::channel` 汇聚，避免 4 KiB Windows 管道缓冲区阻塞。
3. **Python 3.11 `shutil.rmtree(onexc=...)` 兼容拦截**：在 [toolchain.rs](../../windows/crates/castnx-core/src/toolchain.rs) 补充 `Python >= 3.12` 版本硬校验，并将 Win11 隔离环境升级至 `Python 3.12.16`。
4. **`nx_extract` 同目录 `obj/` 污染**：[windows_kirikae_build.py](../../tools/windows_kirikae_build.py) 改为传入临时 `-p:BaseIntermediateOutputPath`，避免与 `build_android_from_nsp.py` 并发/顺序构建产生重复 `AssemblyInfo.cs` 编译冲突。
5. **嵌套引擎与用户空间工具链自动发现**：[toolchain.rs](../../windows/crates/castnx-core/src/toolchain.rs) 支持一层子目录发现 `kirikae-0.1.2-windows-x64\kirikae.exe`、`<data>\toolchains\dotnet\dotnet.exe` 与 `<data>\toolchains\android-sdk`。
