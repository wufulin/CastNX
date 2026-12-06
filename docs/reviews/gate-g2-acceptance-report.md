# 闸门 G2 实机验收报告（MVP v0.1.0 放行）

- **日期**：2026-12-06 ～ 2026-12-07
- **验收基线**：`origin/main`（PR #3 合入后的 `19099b8`）+ 闸门 G2 现场修复补丁（`gate-g2` 分支）
- **引擎基线**：`enjoyerofslop/droidplay-core@f9c4792d9a86` + 7 项补丁（`series` 摘要 `0ae433c6dfb7`）
- **测试设备**：
  - **Mac**：Apple Silicon（Apple M5 Pro，macOS 26.7.3，Xcode 27.2 Metal 工具链，.NET SDK 10.0.404，OpenJDK 21，Android NDK `28.2.13676358`）
  - **Android**：OPPO Find X10（`PMW110`，MT6993，Android 17 / ColorOS V17.0.0，`Mali-G1-Ultra MC12`，`/data` 剩余 176.0 GB）
- **结论**：**闸门 G2 全部通过（PASS），满足 MVP v0.1.0 发布标准。**

---

## 1. 验收标准与实测矩阵

对照 [docs/03-implementation-plan.md](../03-implementation-plan.md) 闸门 G2 标准：

> 在 Find X10 和 Mac 上，各有一款 2D 游戏和一款 3D 游戏能从拖入一路走到进局，且手机独立 APK 存档能成功导出备份到 Mac。达到后发布 MVP（v0.1.0）。

| 验收项 | 目标对象 | 实测过程与指标 | 结果 |
|---|---|---|---|
| **入库、封面与密钥门禁** | `prod.keys` + 2D/3D/Switch 2 游戏 | CastNX `AppStore.handleDroppedURLs` 正确按 TitleID 归组本体/更新/DLC 并拉取 1:1 封面与 16:9 渲染主视觉（含 Switch 2 `.nup` 免密钥入库）；未完成签名备份前硬拦截 Android 出包，经 `KeystoreManager` 生成 `castnx-user.p12` 并 SHA-256 校验备份副本后放行 | **PASS** |
| **2D 游戏 · Mac 端** | 《歧路旅人 2》（`0100A3501946E000`，v1.1.1） | 经 CastNX 管线构建 `OCTOPATH TRAVELER II.app`（`7.7 GB`，13,980 条着色器，同步落盘共享 `build-seeds/0100A3501946E000`）；实机 Metal 1920×1080 冷启出画正常（**58–60 fps**，音频 0 欠载，1,910/1,910 管线 0 失败）；存档与日志严格隔离至 `~/Library/Application Support/CastNX/saves/0100A3501946E000/` 与 `~/Library/Logs/CastNX/` | **PASS** |
| **2D 游戏 · Find X10** | 《歧路旅人 2》（`io.github.wufulin.castnx.game.t0100a3501946e000`） | 1 秒复用 `build-seeds` 构建 `356 MB` APK + `5.5 GB` `.romfs`（4 个 `.so` 16 KB 对齐全部 PASS）；通过 16 MiB SHA-256 校验推送安装并推送 `.romfs` 及 `.romfs.sha256` 回执；**首次启动免手选自动挂载** `Android/media/<pkg>/` 下 `.romfs` 直达游戏与读档界面（`GPU p50 2 ms / p90 4 ms`，掉帧 `2.41%`） | **PASS** |
| **3D 游戏 · Mac 端** | 《宝可梦 剑》（`0100ABF008968000`，v1.3.2 + 2 DLC） | 工作目录干净隔离至 `CastNX/build-work/0100ABF008968000`，构建 `P剑.app`（`16.9 GB`，41,516 条着色器 + `1.1 GB` 管线归档 + 2 项 DLC，同步落盘 `12.1 GB` 共享种子）；实机冷启出画正常（**锁稳 30.0 fps**，`frame time p50 33.35 ms`，`GPU p50 4.50 ms`，音频 0 欠载，存档与日志严格隔离） | **PASS** |
| **3D 游戏 · Find X10** | 《宝可梦 剑》（`io.github.wufulin.castnx.game.t0100abf008968000`） | 1 秒复用 `12.1 GB + 2 DLC` 共享种子，3 分 13 秒构建 `956 MB` APK + `12.12 GiB` `.romfs`（4 个 `.so` 16 KB 对齐全部 PASS）；brotli + 16 MiB SHA-256 推送 **12.12 GiB 零重传全量 SHA-256 一致**（实测 **23.6 MiB/s**）；与《歧路旅人 2》**双独立包共存零冲突**；首启自动解压着色器并免手选挂载 12 GB `.romfs` 进入 3D 球场开场画面（`GPU p50 4 ms / p90 5 ms`，掉帧 `2.93%`） | **PASS** |
| **手机存档导出 → 桌面拉回备份** | 《歧路旅人 2》独立 APK | 手机暂停菜单 `≡ → Export or import the save...` 导出存档至 `/sdcard/Android/media/io.github.wufulin.castnx.game.t0100a3501946e000/export/`；CastNX 桌面端 `AdbClient.backupPhoneSaves` 0.95 秒拉回 `0100A3501946E000-20261206-222601.zip` 与 `latest.zip`（2,170 B）至 `~/Library/Application Support/CastNX/saves/0100A3501946E000/phone-backups/`，`unzip -l` 确认包含完整 `saves/0100A3501946E000/MJSystemData` | **PASS** |

---

## 2. 实机验收暴露并现场闭环修复的 6 个真实问题

1. **OPPO Find X10 USB 64 MiB 大块静默比特翻转（关键修复）**
   - **现象**：64 MiB 无压缩 `adb push` 在实机 USB 链路上出现偶发静默比特翻转（文件字节数一致但远程 `sha256sum` 持续不匹配）。
   - **修复**：升级 [0003-android-add-verified-game-apk-install-hash-skip-romf.patch](../../patches/android/0003-android-add-verified-game-apk-install-hash-skip-romf.patch) 中的 `adb_push_verified`，默认改用 **16 MiB 分块 + `adb push -z brotli` 帧校验 + 失败自动拆分为 4 MiB 子块重试**，并输出实时 `MiB/s` 传输速率。
   - **验证**：实测 956 MiB APK（23.0 MiB/s）与 12.12 GiB `.romfs`（23.6 MiB/s）均实现 **0 重传、全文件 SHA-256 100% 一致**。

2. **macOS 26 iCloud 云盘 TCC 直写权限拦截（UX 修复）**
   - **现象**：在未授予 Full Disk Access 时，`FileManager.fileExists` 对 iCloud 云盘返回 `true`，但直接写入触发 `Operation not permitted`。
   - **修复**：[KeystoreManager.swift](../../frontend/Sources/CastNXCore/KeystoreManager.swift) 探测目录实际可访问性，需访达授权的目录标记 `requiresPickerApproval`，同时提供可直接写入的「文稿目录」快捷项；[SigningKeyModalView.swift](../../frontend/Sources/CastNXLauncher/SigningKeyModalView.swift) 自动弹出定位到对应目录的 `NSOpenPanel` 获取 macOS 授权。

3. **Mac 构建工作目录污染源游戏目录（隔离修复）**
   - **现象**：`build_ipa_from_nsp.py` 未传 `--work-dir` 时会在用户的游戏源文件夹中生成 `<TID>_build/`。
   - **修复**：[ExportPipelineRunner.swift](../../frontend/Sources/CastNXCore/ExportPipelineRunner.swift) 统一传入 `--work-dir ~/Library/Application Support/CastNX/build-work/<TID>`，保持用户原始目录零污染（已在《宝可梦 剑》实测验证）。

4. **Mac 打包结尾日志仍打印旧路径文案（一致性修复）**
   - **现象**：虽然 `dm/mac/launcher.c` 二进制已严格写入 `CastNX/saves/<TID>/` 与 `Logs/CastNX/`，但 `build_ipa_from_nsp.py` 末尾提示文本仍打印上游旧路径。
   - **修复**：同步更新 [0002-brand-isolate-castnx-apple-bundle-ids-macos-dm-save.patch](../../patches/brand/0002-brand-isolate-castnx-apple-bundle-ids-macos-dm-save.patch) 结尾日志字符串。

5. **推送阶段报错时里程碑被关键词回退（状态机修复）**
   - **现象**：步骤 ⑤ 报错日志包含 `.apk` 文件名导致进度阶段从「安装与推送数据」回退到「链接与封装签名包」。
   - **修复**：[BuildLogParser.swift](../../frontend/Sources/CastNXCore/BuildLogParser.swift) 提高 `push` / `checksum` / `receipt` 匹配优先级，且 [ExportSessionStore.swift](../../frontend/Sources/CastNXModel/ExportSessionStore.swift) 强制里程碑单调递增。

6. **ColorOS 手机端确认超时归类优化（失败恢复修复）**
   - **现象**：`pm install -r` 等待手机端点击「继续安装」满 600 秒超时后被归入通用编译失败。
   - **修复**：[BuildLogParser.swift](../../frontend/Sources/CastNXCore/BuildLogParser.swift) 将 `pm install` + `no answer from the phone` 识别为 `installDeniedByUser`，直接展示「重新安装」恢复卡片（已在实机超时场景验证命中）。

---

## 3. 门禁校验与后续建议

- `python3 -B tools/ci_check.py`：**PASSED**
- `python3 -B tools/engine.py check`：**PASSED**（7 项补丁干净应用至 `f9c4792d9a86`）
- `python3 -B -m unittest discover -s tools/tests -v`：**7/7 PASSED**
- `swift test --package-path frontend`：**全部通过**（含上述 Gate G2 修复的回归测试）
- **后续动作**：
  1. 合入 `gate-g2` 分支并打标签发布 **CastNX v0.1.0（MVP）**；
  2. 进入 **Phase P2**（P2.1 免 JDK `mkapk` 精简打包、P2.2 跨端存档中心与 `FreeSpaceView` 空间清理、P2.3 Mali 路径问题上游 PR）。
