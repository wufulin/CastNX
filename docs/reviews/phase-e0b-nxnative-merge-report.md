# Phase E0b 合并与回归报告（`seedds/nxnative` 2,379 提交分批合入 · 550 Profile）

> 日期：2026-12-11  
> 引擎提交：[`wufulin/karto-engine@cc99704a9d0f`](https://github.com/wufulin/karto-engine/commit/cc99704a9d0fc4ec4a28922f6c788b5324e1c30c)（合入 `seedds/nxnative` `6c676444c..61b000a36` 全部 **2,379** 个提交，`git rev-list --count HEAD..61b000a36 == 0`）  
> 测试环境：OPPO Find X10（`PMW110`，MT6993 / `Mali-G1-Ultra MC12`，Android 17 / ColorOS V17，USB ADB 端口 `15626`）+ Apple Silicon Mac（macOS 26.7 / Xcode 27.2 / NDK `28.2.13676358`）；Windows 11 x64（RTX 4060，`tcp://192.168.0.105:6767`）持续离线；iOS 按用户指示延后。  
> 隔离方式：全链路使用独立沙箱 `KARTO_DATA_DIR=/tmp/karto-ge0b*` 与 `app.karto.*` 包名空间，完成后已清理本机临时目录；Find X10 保留已验证的 E0b 游戏包。

---

## 1. 10 批次合并流水线与许可证审计

按 [docs/08-karto-engine-spec.md](../08-karto-engine-spec.md) 第 3 节与 [D-016](../05-decision-log.md)，将 `seedds/nxnative` 领先 `droidplay-core` 的 2,379 个提交按时间顺序拆分为 10 批，每批执行：许可证/品牌红线检查 → `tools/verify_profiles.py`（`apple` / `android` / `x64` 全量 `game.tsv` + `patches.py` AST + `nso_asm`/`patch_nso` + `gen_x64_adapters.py`）→ Android NDK CMake+Ninja 编译链接（`--no-undefined` + 16 KB 页）→ macOS `dmhost --check-tables` → iOS `gen_manifest.py` → 上游 Python 单测。

| 批次 | 上游截止提交 | `karto-engine` 提交 | Profile 总数（S1 / S2 / multi / `patches.py`） | 关键跨端适配要点 |
|---|---|---|---|---|
| 1/10 | `854cdc0ba` | `74425957b` | 184（169 / 15 / 3 / 24） | `nvn_bc2astc` / `dm_android` 兼容合并 |
| 2/10 | `8f51289db` | `fadddfd22` | 195（179 / 16 / 3 / 26） | 保留 Android/Win64 独立 `CMakeLists.txt` 与 `app.karto` 标识 |
| 3/10 | `3e1ada5b9` | `bea4f7178` | 219（200 / 19 / 3 / 31） | 保留 `nso_asm.py` / `patch_nso.py` 三目标重写器 |
| 4/10 | `23cf1ec50` | `781c0e19a` | 244（224 / 20 / 4 / 36） | 保留跨端 `build_seed.py` 与 `DM_SAVE` 隔离 |
| 5/10 | `504a7c627` | `1ceb6c049` | 273（251 / 22 / 4 / 42） | 补齐 `gfx_vk.c` / `gfx_null.c` 后端钩子 |
| 6/10 | `46493b0d7` | `c48f2190c` | 292（269 / 23 / 4 / 46） | 新增 `mtl_device_reset_depth`、`mtl_hdr_*`、`mtl_*_queue_ms`、`mtl_pc_claim` |
| 7/10 | `faa911ca6` | `cecf65097` | 355（332 / 23 / 6 / 59） | 保留 `nvn_dirty.c` `dirty_untag`/`rbu`/`reu`、`guest_thread_set_handle`、`session_events.c` 非 Apple 保护、`nvn_mtl.m` 非 BC 视图兼容 |
| 8/10 | `9a38e2643` | `b9b38b6a7` | 420（395 / 25 / 6 / 72） | 保留 `hle_fs.c` `img->base` APK `fd:` RomFS 支持；Android/Win64 排除 Darwin 专属 `hle_net_backend.c`/`hle_net_resolve.c` 并提供离线 `dm_net_*` 桩；实现 `media_android.c` 零拷贝 NV12 `mavc_take_picture`；补齐 `mtl_ubq_*`/`mtl_set_vrr_fps`/`mtl_frame_pacing_times` |
| 9/10 | `b2961806a` | `5b963d346` | 488（462 / 26 / 9 / 89） | 接入原生 `libopus` 1.5.2（Android ARM64 NEON / Win64 通用 C 路径）；Android/Win64 补齐离线 `dm_ssl_*` 桩与 `mtl_pool_add_flags`/`mtl_b2tq_*`/`mtl_b2t_snap_on` |
| 10/10 | `61b000a36` | `d6573e586` | **550（511 / 39 / 10 / 92）** | `hle_bigstack.c` `DM_ALT_ENTRY`（仅 Mach-O）；`hle_svc.c` 非 Apple `dm_guest_file_*` 桩；Android/Win64 补齐 `dispatch_after_f`、`dm_ssl_import_client`、`mtl_tex_storage_cpu_written`/`mtl_tex_write_subregion`/`mtl_wt_stats`/`mtl_set_present_cap_fps` |

### 许可证审计结论（硬性红线）
- **零 GPL / AGPL / 无许可证代码**，**零 ARM `astc-encoder`（Apache-2.0）**，**零 S2Arm / Apache-2.0 专属源码**。
- 新引入的第三方库全部经逐文件 SPDX 审计并登记于 [THIRD_PARTY_LICENSES.md](../../THIRD_PARTY_LICENSES.md) 与 [NOTICE](../../NOTICE)：
  - `libopus` 1.5.2（BSD-3-Clause）
  - `lzham_codec` `d379b1f`（Public Domain）
  - `smol-v`（Public Domain）
  - `SPIRV-Cross` `41c2648c` 核心 + MSL 子集（全部 18 个文件逐一核验：15 个 `.cpp`/`.hpp` 为 `Apache-2.0 OR MIT`，3 个 Khronos 头文件为 `MIT`；**Karto 按 MIT 协议选用**）
  - `dm/android/java/` 相对 `v0.6.0-e0a-base` 零变更，免 JDK `tools/dex_template/classes.dex` 保持兼容无需重编。

---

## 2. 端到端实测捕获并根治的 5 项深层跨端回归

仅靠编译门禁无法覆盖的 5 处 `droidplay-core` × `nxnative` 运行时集成问题，在真实端到端出包测试中被逐一捕获并原生提交至 `wufulin/karto-engine`：

1. **`4c99a0a93` · Android/Win64 打包脚本适配 E0b 上游变革**：上游删除全部 550 份 Profile 中预置的 `shader_map.tsv` / `shader_facts.tsv` 并改用原生通用二进制 `nx_extract` / `dmsh_xlate`（macOS 零 `.NET` 依赖），且 `bi.extract` 改为 9 参数并移除 `bi.refine_after_rewrite`。已同步改造 `scripts/build_android_from_nsp.py` 在注册 Profile 无预置表时自动生成 `<work>/profile/<id>` 工作目录（`write_tables=True`），在 macOS 直调原生 `nx_extract` / `dmsh_xlate`（Linux/Windows 自动回退 `dotnet build`），并修复 `bi.extract` 签名与 `build_ipa_from_nsp.py:code_probe` 残留调用。
2. **`76cd1f42b` · `nx_extract` 源码与原生通用二进制校验对齐**：`droidplay-core` 在 `Program.cs` 中额外新增的 `--code-only` 导致 `nx_extract --source-sha` 校验失败（`54747c27bf8426a5` vs `64cc6038b3246747`）。对齐 `Program.cs` 至上游 `61b000a36` 并将 `code_probe` 切至 `--manifest`（同样免写 RomFS）。
3. **`07a32908b` · 清理 `shader_split.py` 重复遮蔽读器**：合并残留的旧版 `droidplay-core` `fxp_shaders` 在 `main` 上调用上游新版 `.fxp` 专用 `fxp_shaders`，导致任意游戏均报错 `[RED] main#FXP@0x8: invalid shader record marker`；同时存在重复 `liquid_shaders`/`BSA`/`IGA` 定义。已彻底移除旧重复代码，完整保留 Android 所需的 `DM_OODLE_CACHE`/`SPILL`/`DM_SPLIT_FROM_MAP`。
4. **`732282e61` · 恢复 `profile_guess.py` `ue_legacy_oodle` 精准判定**：避免 Zlib/LZ4 压缩的 Unreal 内联 pak（如《歧路旅人 2》）误触发 Android 手机端 Oodle 解码路径。
5. **`cc99704a9` · 对齐 Ryujinx `StructuredProgram.cs` 与 `dmsh_xlate` 锁文件**：恢复 `StructuredProgram.cs` 对齐上游原生通用 `dmsh_xlate` 二进制，通过 `tool_lock.py --check-tools`，并刷新 `dm/gfx/nvn/dmsh_chain.h` 至 `6f5f941d16e5`。

---

## 3. 全量 Profile 校验与分层兼容性目录

- `python3 -B tools/verify_profiles.py`：**550 / 550** 通过（Switch 1 = `511`，Switch 2 `0400*` = `39`，多程序 = `10`，`patches.py` = `92`）：
  - `DM_TARGET=apple`：`550 / 550`，`nso_asm`/`patch_nso` PASS
  - `DM_TARGET=android`：`550 / 550`，`nso_asm`/`patch_nso` PASS
  - `DM_TARGET=x64`：`550 / 550`，`nso_asm`/`patch_nso` PASS，`gen_x64_adapters.py` PASS
- [design/profiles_index.json](../../design/profiles_index.json) 与 [design/verified_games.json](../../design/verified_games.json) 严格执行 08 文档第 5 节诚信红线：**Profile 收录数（550）不等于可玩数**；仅具备真实设备留档报告的作品在对应平台标为 `verified_playable`（当前：Mac `2`、Android `2`、Windows `1`、iOS `1`），其余 Mac 默认标 `nxnative Profile`，Android / Windows / iOS 一律标 `Profile 已收录 · 本平台未验证`，由 [test_verify_profiles.py](../../tools/tests/test_verify_profiles.py) 强制守门。

---

## 4. 端到端出包与真机实测汇总（OPPO Find X10 + Apple Silicon Mac）

| 平台 / 验证项 | 样本 | 实测结果 | 实测数据与 v0.6.0（E0a）对比 |
|---|---|---|---|
| **Android 真机（Find X10 · 回归 #1）** | 《歧路旅人 2》v1.1.1（`0100A3501946E000`，双 `.nsz`） | **PASS（零退化）** | 全链路构建 `3m29s`：原生 `nx_extract` `0:06` + 重写 `2:08` + 派生着色器拆分 `0:15`（`13,980` 条）+ 原生 `dmsh_xlate`（零 `.NET`）全量翻译 **`13,980 / 13,980` SPIR-V（`0` 失败，`0:25`）** + NDK 宿主 `0:10` + 免 JDK `mkapk` `0:12`，产出 `355 MB` APK（`4/4` `.so` `STORED` + `16 KB` 对齐）。Find X10 免手选自动挂载 `5.4 GB` `.romfs`，45 秒实机运行 **1,900+ 帧、`0` `[RED]`**，frame time **`p50 16.41–16.92 ms`（1800 帧段 `16.74 ms`，~59.7 fps，vs E0a `16.77 ms`）**，GPU `p50 11.00–12.77 ms`（1800 帧段 `12.40 ms`），`23/23` 后台管线 `0` 失败，6,000 次音频回调 `0` 欠载，**`TOTAL PSS 2.70 GiB`**（优于 E0a `2.77 GiB`） |
| **Android 真机（Find X10 · 回归 #2）** | 《宝可梦 剑》v1.3.2 + 2 DLC（`0100ABF008968000`，XCI + 更新 + 2 DLC） | **PASS（E0b 60 Hz 显著跃升）** | 全链路构建 **`2m59s`（较 E0a `4m01s` 提速 26%）**：`41,516 / 41,516` SPIR-V 0 失败（`1:29`）、NDK 宿主 `0:08`、免 JDK 打包 `0:35` 产出 `1.0 GB` APK（`4/4` `.so` `16 KB` 对齐）。Find X10 四包共存免手选自动挂载 `12 GB` `.romfs`，55 秒实机运行 **1,626+ 帧、`0` `[RED]`**；E0b 合入的**原生 60 Hz 调度器补丁**（`patches.py` + `fps_target 60`）生效，frame time 从 E0a 的锁 30 fps（`p50 32.65 ms`）跃升至 **`p50 16.66–18.59 ms`（53.8–60.0 fps）**，GPU **`p50 10.30–12.17 ms`**（E0a `22.08 ms`），submit+present `p50 2.79–3.42 ms`，`5/5` 后台管线 `0` 失败，6,000 次音频回调 `0` 欠载，**`TOTAL PSS 928 MiB`**（E0a `1.54 GiB`） |
| **Android 真机（Find X10 · E0b 大幅更新 Profile 探针）** | `Pokémon Legends: Z-A Switch 2 Edition`（`0100F43008C44000`，`.nup` + 1 DLC，Trinity Oodle + 60 fps 补丁） | **PASS（1,539 帧实机启动 · 留存 1 项 E1/E2 诊断线索）** | 使用 Mac Oodle 宿主解码 `arc/data.trpfs` 并全量构建 `2m47s`：`28,603 / 28,603` SPIR-V 0 失败（`1:46`）、NDK 宿主 `0:07`、免 JDK 打包 `0:32`，产出 `1.1 GB` APK（`4/4` `.so` `16 KB` 对齐）+ `5.6 GB` `.romfs`（USB `36.6 MB/s` 推送 `156.2 s`）；Find X10 **五包同机共存零冲突**（3 个 `app.karto.game.*` + 2 个旧 `castnx`），55 秒实机运行 **1,539+ 帧**，frame time **`p50 17.24–17.98 ms`（~58 fps）**，GPU **`p50 12.69–12.82 ms`**，submit+present `p50 5.73–6.68 ms`，`94 draws/frame`，`1/1` 后台管线 `0` 失败，6,000 次音频回调 `0` 欠载，`TOTAL PSS 1.40 GiB`。日志中除唯一一类 `[RED]`（`hle_nvn.c:1589` `nvn_piece_record_bad`：Trinity 复写已调用命令列表片段告警）外无其他任何错误。按 08 文档第 5 节诚信原则，因存在该 `[RED]` 告警且未完成全程实玩通关，Android 端保持 `profile_unverified` 标注，并将该告警列为 Phase E1/E2 重点排查项 |
| **Android 构建探针（Switch 2 NVN2）** | `Pokemon Pokopia`（`0400A3A01EE4C000`，Switch 2 Ounce `v655360`，免 `prod.keys`） | **部分通过（受本机剩余空间约束）** | Android `pack`（`0:02`，`6.7 GB`）、`rewrite`（`0:20`）与 `shader split`（`0:39`，**`131,426` 条 NVN2 着色器**）全部一次通过；全量 SPIR-V 翻译（`126,653` 唯一着色器、`4,555 MB` 包体）经 `spv_build` 空间预检需 `93.2 GB` 临时磁盘空间（本机当时余 `61.3 GB`，缺口 `32.0 GB`），安全拦截未损坏产物，如实记档 |
| **macOS 实机回归（共享种子复用）** | 《歧路旅人 2》v1.1.1（`0100A3501946E000`，免 `prod.keys`） | **PASS（显著优于 v0.6.0）** | 共享种子克隆 `0:00`，全量构建 **`344 s`（5 分 44 秒，较 E0a `859 s` 提速 2.5×）**，产出 **`6.9 GB` `.app`**（`app.karto.macgame.0100a3501946e000`，含 `1,054` 条 `applegpu_g17s` 离线管线 `78.1 MB`）；35 秒实机运行至 **1,800+ 帧**，**`0` `[RED]`**，稳锁 **60.0 fps**（frame time `p50 16.70–16.74 ms` / `p95 17.10–17.39 ms` / `max 17.52–18.88 ms`，零 display-link 抖动），**GPU `p50 3.97–5.40 ms`**（E0a `5.71 ms`），**submit+present `p50 0.46–1.41 ms`**（E0a `2.12 ms`），6,000 次音频回调 `0` 欠载，`DM_SAVE` 事务目录与 `~/Library/Logs/Karto/` 严格隔离 |
| **macOS Switch 2 NVN2 实机探针** | `Pokemon Pokopia`（`0400A3A01EE4C000`，Switch 2 Ounce `v655360`，免 `prod.keys`） | **PASS（构建 + 1,500 帧实机启动）** | 从 dump 打包 `0:03`（`6.7 GB`）、重写 `0:21`、拆分 **`131,426` 条 NVN2 着色器**（`0:44`）、编译 `8,178 / 8,178` 条 `shader_seen.tsv` Metal 着色器（`0` 失败，`7:15`）+ 宿主与管线预建；35 秒实机运行至 **1,500+ 帧**（frame time `p50 16.61–17.05 ms`，GPU `p50 1.33–5.04 ms`，submit+present `p50 0.20–0.51 ms`，6,000 次音频回调 `0` 欠载），**`0` 条宿主/HLE/NVN2 错误**（日志中 34 条 `[RED]` 全部为 `--seen-shaders` 局部着色器库的预期缺项提示）。按 08 文档第 5 节诚信原则，因采用局部着色器库且未做全量实玩验收，本作品继续保持 `nxnative Profile` 标注，不提前升级为 `verified_playable` |
| **iOS（iPhone 15 共享壳）** | — | **按用户指示延后** | `dm/ios/tools/gen_manifest.py` 与配置门禁已每批通过，实机补测留待后续 |
| **Windows 11 x64（RTX 4060）** | — | **宿主机离线待补测** | `wufulin win11`（`tcp://192.168.0.105:6767`）持续离线；`550/550` `x64` Profile、`gen_x64_adapters.py`、`plat_windows.c`/`apple_stubs_win.c`/`CMakeLists.txt` 适配与 Rust 30/30 单测已就绪，实机 `.exe` 编译与进局待 Win11 上线后补齐 |

---

## 5. 闸门 GE0b 当前状态

- 10 批代码合并、许可证合规、全量 550 Profile 三目标校验、分层兼容性索引、**Find X10 双作回归 + 新/大幅更新 Profile 实测** 与 **Apple Silicon Mac 回归 + Switch 2 NVN2 实机启动** 均已闭环完成并留档。
- 因 Windows 11 宿主机（RTX 4060）持续离线且 iOS 按用户指示延后，[feature_list.json](../../feature_list.json) 中 `E0b` 暂保持 `pending`，待 Win11 补测留档后正式标记 `done`；Find X10 端已完全具备直接启动 **Phase E1（Perfetto + simpleperf + Mali 性能剖析）** 的基线条件。
