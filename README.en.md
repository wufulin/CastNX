<div align="center">

# OmniNX

**Bring Your Own Switch 1 & Switch 2 Games Natively to macOS, iPhone/iPad, and Android in One Click**

<p>
  <a href="README.md">简体中文</a> · <strong>English</strong> · <a href="docs/00-master-architecture.md">Architecture</a> · <a href="docs/01-android-route-b-spec.md">Android Spec</a> · <a href="docs/02-ui-ux-design-spec.md">UI/UX Spec</a> · <a href="docs/03-implementation-plan.md">Roadmap</a>
</p>

<p>
  <a href="https://github.com/wufulin/OmniNX/actions/workflows/ci.yml"><img src="https://github.com/wufulin/OmniNX/actions/workflows/ci.yml/badge.svg" alt="OmniNX CI" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-f3efe6?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Host-macOS_15%2B_(Apple_Silicon)-7cc4fa?style=flat-square" alt="macOS Host" />
  <img src="https://img.shields.io/badge/Targets-macOS_%C2%B7_iOS_16%2B_%C2%B7_Android_14%2B-3ddc84?style=flat-square" alt="Targets" />
  <img src="https://img.shields.io/badge/Execution-Static_ARM64_(Zero_JIT)-ff9e64?style=flat-square" alt="Zero JIT" />
  <img src="https://img.shields.io/badge/Graphics-Direct_Metal_%26_Vulkan_(Turnip)-34d399?style=flat-square" alt="Graphics" />
</p>

</div>

---

> [!IMPORTANT]
> **Legal & Bring-Your-Own-Game Notice**:
> **OmniNX** is a clean-room open-source porting toolchain and native host compatibility layer. It **does NOT include, distribute, or facilitate downloading any copyrighted games (NSP / XCI / NSZ / NUP), console firmware, or cryptographic keys (`prod.keys`)**. You must dump your own legally owned games and keys from your physical hardware. OmniNX is not affiliated with, endorsed by, or sponsored by Nintendo Co., Ltd.

---

## Overview

Instead of relying on traditional CPU emulation or runtime JIT compilation, **OmniNX** (*Omni-Platform NX Native Workbench*) statically rewrites 64-bit (AArch64) Switch 1 & Switch 2 `.nso` binaries ahead-of-time to run directly on target ARM64 silicon, backed by a lightweight pure-C Horizon OS service layer and direct graphics replay onto **Apple Metal** and **Android Vulkan**.

OmniNX unifies three pillars into a single isolated macOS workbench:

1. **Console-Grade Zero-Config UX (Inspired by S2Arm)**: Single-page immersive cover shelf with dynamic artwork backdrops, drag-and-drop automatic Base + Update + DLC grouping, 1-click multi-platform export cards, full controller navigation, and plain-language self-healing diagnostics.
2. **Collapsible Engine & Pro-Tuning Drawer (Preserving NX2Apple's Strengths)**: Zero configuration by default for newcomers, with an expandable bottom drawer on the Export screen to switch into game-tuned engines (`MacNativeGames`, `Kid with Sword`, `No Lag Kart`, `nxkit`), legacy iPhone GPU BC-to-ASTC transcoding, and Android driver presets.
3. **Pure-C Gradle-Free Standalone Android `.apk` Pipeline**: Compiles and packages per-game **standalone signed `.apk`** files + external `romfs.img` on macOS **without Android Studio, JDK, or Gradle**—using an auto-provisioned minimal Android NDK (`clang` + `ld.lld`), pure-Python `mkapk.py` (16KB page-aligned + persistent V2/V3 signing), and built-in `libadrenotools` **Mesa Turnip** custom driver loading for Qualcomm Snapdragon devices.

---

## Key Highlights

- **Build Once, Play Everywhere**: Share a single extraction pass, `romfs.img` archive, SPIR-V shader intermediate cache, persistent `build-seeds`, and identical `dm/host` native save directory layout across **macOS (`.app`)**, **iOS/iPadOS (shared shell `.framework` or standalone `.ipa`)**, and **Android (standalone `.apk`)**.
- **Android 14–16 & 16KB Page Size Ready**: Enforces `-Wl,-z,max-page-size=16384` and 16KB uncompressed `.so` ZIP alignment out of the box, paired with runtime-probed Bionic TLS slots, `memfd` + `mremap` shared-memory aliases, and ART `libsigchain`-safe `SIGSEGV` GPU write tracking.
- **Turnip + Compute BC Fallback**: Hardware-native `BC1–BC7` texture support on Snapdragon Adreno GPUs via rootless Mesa Turnip `.adpkg`/`.zip` drivers, with automatic Vulkan Compute Shader `nvn_vk_bcdec` fallback for stock drivers and MediaTek Dimensity (Mali/Immortalis) GPUs.
- **In-Game 4-Finger Android HUD**: Every standalone game `.apk` includes a sleek translucent overlay drawer for live FPS/PSS memory stats, drag-and-pinch touch gamepad editing, Turnip driver switching, and hot-reloaded cheats.
- **Strict Brand & Data Isolation**: Uses `org.omninx.*` bundle/package identifiers and `~/Library/Application Support/OmniNX/`, coexisting cleanly alongside `NX2Apple` and `S2Arm` with zero configuration collisions.

---

## Architecture Overview

<p align="center">
  <img src="docs/images/architecture-en.jpg" alt="OmniNX Architecture Overview" width="100%" />
</p>

---

## Preview the Interactive UI Prototype

```bash
git clone git@github.com:wufulin/OmniNX.git
cd OmniNX

# Open the interactive desktop + Android in-game HUD visual prototype in your browser
open docs/ui-preview/index.html
```

---

## Documentation Index

- **[docs/00-master-architecture.md](docs/00-master-architecture.md)** — System topology, brand/path isolation matrix, cross-platform `romfs.img` / `build-seeds` / save sharing, and `engine-ext/android/` conflict-free layout
- **[docs/01-android-route-b-spec.md](docs/01-android-route-b-spec.md)** — Pure-C Android NDK host, Bionic TLS probing, 4KB/16KB VAMM, NVN/NVN2-to-Vulkan backend, Turnip loader, Python `mkapk.py`, and Top 12 pitfall mitigations
- **[docs/02-ui-ux-design-spec.md](docs/02-ui-ux-design-spec.md)** — Complete UI/UX specification for the Console Home + 7 sub-interfaces
- **[docs/ui-preview/index.html](docs/ui-preview/index.html)** — Interactive clickable HTML/CSS/JS prototype
- **[docs/03-implementation-plan.md](docs/03-implementation-plan.md)** — Phased engineering roadmap (Phase 0 – Phase 4) and verification gates

---

## Acknowledgements

OmniNX builds upon and draws inspiration from remarkable open-source work across the native porting community, including **[seedds/nxnative](https://github.com/seedds/nxnative)**, **[LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple)**, **[jhaizhou-ops/S2Arm](https://github.com/jhaizhou-ops/S2Arm)**, **[enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core)**, **[shirai91/nx2android](https://github.com/shirai91/nx2android)**, **[Raphix91/BananaNative](https://github.com/Raphix91/BananaNative)** / **[mamcjr/Swap2-Native](https://github.com/mamcjr/Swap2-Native)**, and **[bylaws/libadrenotools](https://github.com/bylaws/libadrenotools)**. See [NOTICE](NOTICE) and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for full details.

---

## License

Licensed under the **[MIT License](LICENSE)**.
