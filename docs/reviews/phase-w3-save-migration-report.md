# Phase W3 跨端存档迁移与双向实机验收报告

- **日期**：2026-12-09
- **验证双端硬件**：
  - **ARM64 端**：Apple Silicon MacBook Pro（macOS · `P剑.app` · `droidplay-core` Metal 后端 · `io.github.wufulin.castnx.macgame.0100abf008968000`）
  - **Windows 11 x64 端**：`wufulin win11`（NVIDIA GeForce RTX 4060 Laptop GPU · Vulkan `1.3.278` · `PokemonSword-W2` `droidplay-x64` 宿主 + `Kirikae` 布局核验）
- **验证游戏**：《宝可梦 剑》（`0100ABF008968000` · v1.3.2 + 2 项 DLC · 简体中文 · 训练家 `CastNX`）
- **结论**：**Phase W3 全部能力落地并通过 Mac (ARM64) ↔ Windows 11 x64 双向真实读档验收**（含 `droidplay-x64` ↔ `Kirikae` 字节级迁移、自动 `pre-restore-*.zip` 回滚备份与 Android 通用 ZIP 格式互通）。

---

## 1. Phase W3 架构与核心实现

### 1.1 四端统一存档包协议（与 Android `GameAppSaves.java` & macOS `SaveVaultManager.swift` 字节兼容）
所有跨端导出/快照 `.zip` 统一采用：
```text
<archive>.zip
├── saves/<TID_UPPER>/...              # Switch Horizon AccountSaveData（核心存档）
├── saves/<TID_UPPER>_device/...       # 可选 DeviceSaveData
└── README.txt                         # 人类可读导出元信息（恢复时自动过滤）
```
解析器同时向下兼容：
- **CastNX / Android / Mac 标准包**：`saves/<TID>/` + `saves/<TID>_device/`（过滤 `README.txt`、`xattrs.tsv`、`.DS_Store`、`__MACOSX/`）
- **Windows `Cor3Duo/kirikae` 布局**：`<tid_lower>/account-0000000070736e65/`（由 `kirikae` 上游 `acc.rs` `USER_ID = [0x01, …, "dnsp"]` 的 `u64(0x10) ^ u64(0x18)` 精确派生，且支持自动探测已有 `account-*` / `device-*`）
- **`DM_SAVE` 原始目录与特调平铺包**：`save/`、`save_device/` 及 `totk-pc-recomp` / `mkw-recomp` / JKSV 平铺 ZIP

### 1.2 核心模块交付
1. **纯 Rust 跨平台存档库与 ADB 同步（`windows/crates/castnx-core/`）**：
   - [save_types.rs](../../windows/crates/castnx-core/src/save_types.rs) & [save_vault.rs](../../windows/crates/castnx-core/src/save_vault.rs)：`SaveSlotKind`（`DroidplayShared` / `Kirikae`）、`inspect_slot`、`preview_archive`（含 zip-slip 越界拦截与布局识别）、`pack_slot_to_archive`（原子 `.part` 落盘）、`restore_archive_to_slot`（覆盖前自动写 `win-snapshots/pre-restore-*.zip`、清除目标旧残留文件及 `save.work/` 事务临时目录）、`migrate_between_slots`（`droidplay-x64` ↔ `Kirikae` 一键双向迁移）。
   - [save_adb.rs](../../windows/crates/castnx-core/src/save_adb.rs)：完整对齐 macOS `SaveVaultManager.swift`，支持 Windows 端经 ADB 探测 Android `Android/media/<pkg>/{export,import}`、拉取手机导出存档至 `phone-backups/`、清理旧 `import/*.zip` 并以机端 `sha256sum` 校验推送存档、以及唤醒手机游戏确认导入。
   - [castnx-core-cli/src/main.rs](../../windows/crates/castnx-core-cli/src/main.rs)：开放 `save-inspect` / `save-export` / `save-preview` / `save-restore` / `save-migrate` / `save-pull-phone` / `save-push-phone` 全部 CLI 子命令。
2. **Windows 启动器跨端存档中心（`windows/src-tauri/` + `windows/ui/`）**：
   - [commands.rs](../../windows/src-tauri/src/commands.rs) & [main.rs](../../windows/src-tauri/src/main.rs)：新增 8 项强类型 Tauri 2 IPC 存档命令。
   - [save_center_view.js](../../windows/ui/save_center_view.js)、[views.js](../../windows/ui/views.js)、[app.js](../../windows/ui/app.js)、[bridge.js](../../windows/ui/bridge.js)：三卡片总览（`droidplay-x64` 四端同源 / `Kirikae AOT` / `Android 手机`）、一键 `droidplay ↔ Kirikae` 互转、`Windows ↔ 手机` SHA-256 互推、覆盖前包内容预览（支持选择目标引擎槽位）与锁保护历史快照列表。
3. **macOS 端对 Windows 布局的无缝兼容**：
   - [SaveVaultManager.swift](../../frontend/Sources/CastNXCore/SaveVaultManager.swift)：`resolveExtractedSaveRoots` 支持直接识别并导入 Windows `Kirikae` 布局（`<tid_lower>/account-*/` 与 `device-*/`），恢复时自动清理残留 `save.work/`，并新增 Swift 单元测试 `testSaveVaultRestoresWindowsKirikaeLayoutAndCleansSaveWork`。

---

## 2. 真机双向迁移与读档验收记录（《宝可梦 剑》`0100ABF008968000`）

| 阶段 | 平台与引擎 | 关键操作 | 实测存档体积 & SHA-256 | 实机画面与读档结果 |
|---|---|---|---|---|
| **① 初始存档** | Apple Silicon Mac · `P剑.app`（ARM64 Metal） | 通过 `DM_CTL` + `DM_KBD=CastNX` 选简体中文、创建训练家 `CastNX`、完成洛兹与丹帝开场动画并进入化朗镇主角家，打开 `X → R` 触发首次手动记录 | `save/main`：`1,603,146 B`<br>`5b0ef6ca54f907c33aecd5edfbd82deef2c5ea092106a2c11df2b88d76c3ad23` | `REPORT` 画面显示当前时间 `2026/12/09 00:07` · 地点 `化朗镇` · 游戏时间 `0:01` · 上一次的记录 `----/--/-- --:--` |
| **② Mac → Win11 迁移（含 Kirikae 布局转换）** | Mac `castnx-core-cli` → Win11 `castnx-core-cli.exe` | Mac 导出 `mac-to-win-0100ABF008968000.zip`（`1,603,844 B`，内含 `saves/0100ABF008968000/main` + `README.txt`）；Win11 执行 `save-preview` → `save-restore ... droidplay` → `save-migrate ... droidplay kirikae` | `DM_SAVE\main`：`5b0ef6ca…`（一致）<br>`kirikae\0100abf008968000\account-0000000070736e65\main`：`5b0ef6ca…`（字节级一致） | 同步产出迁移快照 `migrate-droidplay-to-kirikae-0100ABF008968000-*.zip` |
| **③ Win11 读档进局 & 写出新档** | Win11 RTX 4060 · `PokemonSword-W2`（`droidplay-x64` Vulkan） | 启动 `dmhost_x64_0100ABF008968000.exe`（`DM_SAVE=D:\CastNX-Data\saves\0100ABF008968000\save`），按 `A` 跳过标题直接读档进化朗镇客厅，操控角色移动后打开 `X → R → A → A` 写出新版 Windows 存档 | 新 `save/main`：`1,603,146 B`<br>`5270ffbd5239c37a93dd3d12ae134b364b3b7c17a439b1f29e425434ee7cb8af`（确认哈希变更） | 1920×1080 截图实证：成功跳过语言选择直接进客厅；`REPORT` 右下角显示上一次记录 **`2026/12/09 00:07`**（来自 Mac），并在 **`2026/12/09 00:20`** 落盘新存档 |
| **④ Win11 → Mac 回迁与读档验证** | Win11 `castnx-core-cli.exe` → Mac `P剑.app`（ARM64 Metal） | Win11 导出 `win-to-mac-0100ABF008968000.zip`（`1,603,838 B`）；Mac 执行 `save-restore ... droidplay`（自动生成 `pre-restore-0100ABF008968000-20261208-162141.zip` 保留原 `00:07` Mac 档），启动 `P剑.app` 进局并打开 `REPORT` | Mac `save/main`：`5270ffbd…`（与 Win11 字节一致）<br>回滚快照：`1,603,844 B` | 1920×1080 截图实证：Mac 直接读档进客厅，`REPORT` 右下角清晰显示 **`上一次的记录 2026/12/09 00:20`**（来自 Win11 RTX 4060），中文界面正常 |

> **实测附带发现（非阻塞体验项）**：在 Win11 `PokemonSword-W2` 加载简体中文存档时，`REPORT` 页中文字形显示为 `????`（因 `build_windows_x64_from_nsp.py` 当前仅随包拷贝 `standard.ttf`，未额外打包 CJK 共享字体），英文/数字及存档读写完全正常；后续可在打包脚本中补充系统 CJK 字体回退。

---

## 3. 自动化测试与门禁汇总

- `python3 -B tools/ci_check.py`：**PASSED**（品牌隔离、Token 零漂移、所有 `.swift` 与 `.rs` 单文件 `< 800` 行、`windows/ui/` 零外网 URL）
- `python3 -B tools/engine.py check`：**OK**（17/17 补丁干净应用）
- `python3 -B -m unittest discover -s tools/tests -v`：**21/21 PASSED**（含新增 `test_w3_save_migration.py`）
- `cargo test --manifest-path windows/Cargo.toml --workspace`：**29/29 PASSED**（macOS 与 Win11 x64 双端全绿）
- `swift test --package-path frontend`：**26/26 PASSED**（含新增 `testSaveVaultRestoresWindowsKirikaeLayoutAndCleansSaveWork`，2 项 opt-in 真机测试跳过，0 失败）
- Win11 RTX 4060 原生构建 `castnx-win.exe`：**PASSED**
