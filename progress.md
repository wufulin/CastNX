# 进度与交接账本（progress.md）

## 2026-12-05 · 方案审核与四端版修订

### 已完成
1. **审核首版方案**：报告见 [docs/reviews/2026-12-05-plan-review.md](docs/reviews/2026-12-05-plan-review.md)。核心发现：
   - droidplay-core（MIT）已经实现了路线 B；
   - 首版方案的多项技术前提和 nxnative 源码不符，工期被严重低估；
   - `OmniNX` 和一个 Switch 自制系统整合包重名。
2. **用户决策**（见 [docs/05-decision-log.md](docs/05-decision-log.md)）：
   - D-001：ARM64 引擎基于 droidplay-core；
   - D-002 / D-008：四端，Windows 只做 x64；
   - D-003：单独做 Windows 启动器；
   - D-004：Android 每款游戏一个 APK；
   - D-005：MVP 只做 Home、出包页（Mac + Android）、进度页和 adb 安装；
   - D-006：测试设备为 OPPO Find X10（天玑 9600，Mali）和 RTX 4060 游戏本。
3. **重写文档**：00 架构（两大引擎家族）、01 Android（路线 B′）、02 MVP 界面规范、03 计划（带闸门）、新增 04 Windows、05 决策记录；同步更新 README、AGENTS、NOTICE、THIRD_PARTY_LICENSES（版权行已逐个按上游 LICENSE 核实）。

### 已定
- **D-007 品牌**：最终定为 **CastNX**（中途曾选 OmniNSX，后改选），反向域名 `io.github.wufulin.castnx`。全仓已替换，GitHub 仓库改名为 `wufulin/CastNX`，本地目录改为 `/Users/wufulin/Documents/code/CastNX`。

### 进行中
- UI 原型和架构图正在按 MVP 版重做。

### 下一步
1. Spike：在 Find X10 和 Mac 上原样跑通 droidplay-core（见 [docs/01-android-spec.md](docs/01-android-spec.md) 第 6 节）。
