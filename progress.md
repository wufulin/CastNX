# OmniNX 工程进度与交接账本（progress.md）

## 2026-12-05 · 初始化仓库与全套架构 / UI / 路线B攻坚方案交付

### 已完成事项
1. **品牌命名与独立仓库初始化**：
   - 定名 **`OmniNX`**，创建 `/Users/wufulin/Documents/code/OmniNX` 并完成 `git init -b main`。
   - 确立完全独立的包名体系（`org.omninx.mac` / `org.omninx.ios.*` / `org.omninx.game.<tid16>`）与独立数据根目录 `~/Library/Application Support/OmniNX/`，与本机原版 `NX2Apple`、`S2Arm` 零干扰共存。
2. **完成四大核心设计文档与可交互视觉原型**：
   - `docs/00-master-architecture.md`：总体四层架构、三端 `romfs.img` / `build-seeds` / 原生存档 100% 互通机制、`engine-ext/android/` 零冲突扩展树设计。
   - `docs/01-android-route-b-spec.md`：吸收 `droidplay-core`、`nx2android`、`BananaNative`/`Swap2-Native` 与 `S2Arm/android` 经验的路线 B 纯 C NDK 宿主、Bionic TLS 探针、4KB/16KB 页兼容、NVN/NVN2→Vulkan 直连、Turnip 驱动挂载、免 Gradle `mkapk.py` 独立 APK 签名链及 12 大避坑门禁。
   - `docs/02-ui-ux-design-spec.md`：macOS 启动器 1 个主界面（主机风单页 Home）+ 7 个子界面（含带默认折叠『引擎与高级调优』抽屉的一键多端出包页，以及安卓独立 APK 内置四指悬浮菜单）详细交互规范。
   - `docs/ui-preview/index.html`：浏览器双击即看的高保真可交互桌面端 + 手机端悬浮菜单原型。
   - `docs/03-implementation-plan.md`：Phase 0 → Phase 4 文件级拆解路线图与验收标准。

### 当前状态与下一步（待用户审核确认）
- **当前阻塞点**：等待用户审阅 `docs/02-ui-ux-design-spec.md` 与 `docs/ui-preview/index.html` 的主/子界面设计、品牌名 `OmniNX` 及 `docs/03-implementation-plan.md` 排期。
- **审核通过后第一步**：立即启动 **Phase 0（F0.1–F0.3）**，导入 `NX2Apple` 基础骨架完成 `OmniNX` 品牌解耦，紧接着推进 **Phase 1** 落地全新 macOS 主机风 UI。
