<div align="center">

# CastNX

**Turn the Switch 1 / Switch 2 games you own into native programs for Mac, iPhone/iPad, Android and Windows 11**

<p>
  <a href="README.md">简体中文</a> · <strong>English</strong> · <a href="docs/00-master-architecture.md">Architecture</a> · <a href="docs/01-android-spec.md">Android</a> · <a href="docs/04-windows-spec.md">Windows</a> · <a href="docs/02-ui-ux-design-spec.md">UI spec</a> · <a href="docs/03-implementation-plan.md">Plan</a>
</p>

<p>
  <a href="https://github.com/wufulin/CastNX/actions/workflows/ci.yml"><img src="https://github.com/wufulin/CastNX/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/wufulin/CastNX/releases/tag/v0.5.0"><img src="https://img.shields.io/badge/Release-v0.5.0-3ddc84?style=flat-square" alt="Release v0.5.0" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-f3efe6?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Targets-macOS_·_iOS_·_Android_·_Windows_11_x64-60a5fa?style=flat-square" alt="Targets" />
</p>

</div>

> [!IMPORTANT]
> **Bring your own game (BYOG).** This project ships, downloads and decrypts no games, firmware or keys. Use games and `prod.keys` dumped from your own console. **Built APKs / EXEs / apps contain the game: they are for your own use only, never share them.** Not affiliated with Nintendo, and not related to **OmniNX**, the NiklasCFW Switch custom firmware pack (see [decision D-007](docs/05-decision-log.md)).

---

## What it is

A **four-platform** native porting workbench: one game library that builds **macOS `.app`, JDK-free standalone Android APKs, iPhone/iPad (iOS 26+ shared shell) and Windows 11 x64 `.exe`**, with an S2Arm-style zero-configuration UI and bidirectional cross-platform save migration.

Instead of rewriting engines, it integrates existing open-source projects via a pinned patch queue into one consistent product:

| Engine family | Platforms | Base |
|---|---|---|
| **ARM64**: the game's own code runs natively; only a few instructions are rewritten at build time | macOS · iOS · Android | [droidplay-core](https://github.com/enjoyerofslop/droidplay-core) (MIT, nxnative + Android port) + CastNX 18-patch queue |
| **x86-64**: x86 CPUs cannot execute ARM64, so the code is recompiled | Windows 11 x64 (no WoA) | **droidplay-core x64 host** (`dynarmic` JIT, 0BSD + MIT, **four-platform unified**); [kirikae](https://github.com/Cor3Duo/kirikae) (generic AOT, MIT OR Apache-2.0); per-game [totk-pc-recomp](https://github.com/valentderah/totk-pc-recomp), [mkw-recomp](https://github.com/adriadam10/mkw-recomp) (MIT) |

**Key highlights:**
- **Two native launchers, one design source of truth:** macOS (four-layer SwiftPM `frontend/`) and Windows 11 x64 (Tauri 2 + pure-Rust `castnx-core` + zero-bundle `windows/ui/`) generate Swift / Rust / CSS tokens from [design/tokens.json](design/tokens.json) with full keyboard & gamepad navigation.
- **Strict brand & data isolation:** Dedicated `io.github.wufulin.castnx.*` identifiers, isolated data roots, mandatory signing-key backup gate (D-004), and save-locked `FreeSpaceView` storage cleanup — never touching NX2Apple, S2Arm, or DroidPlay data.
- **Cross-platform & cross-engine save migration:** Portable ZIP roundtrip across macOS, Android, and Windows 11 (including `droidplay-x64` ↔ `Kirikae` layout conversion) with pre-restore preview and automatic rollback snapshots.

---

## Status & Live Hardware Verification (v0.5.0)

All **28 / 28** planned roadmap items are complete and verified on physical hardware:

| Target / Engine | Verified hardware | Live measured highlights | Report |
|---|---|---|---|
| **macOS `.app`** (`droidplay-core`) | Apple Silicon Mac | *OCTOPATH TRAVELER II* (58–60 fps), *Pokémon Sword* (locked 30.0 fps); bidirectional save roundtrip with Android & Win11 | [Gate G2](docs/reviews/gate-g2-acceptance-report.md) · [W3](docs/reviews/phase-w3-save-migration-report.md) |
| **Android standalone APK** (JDK-free `mkapk`) | OPPO Find X10 (Dimensity 9600 / Mali-G1-Ultra MC12) | 16 KB `.so` aligned APK v2 packages; *OCTOPATH TRAVELER II* (26–29 fps) & *Pokémon Sword* (locked 30 fps, 12.12 GiB auto-mounted `.romfs`), co-installed with in-game save export/import | [Spike](docs/reviews/phase-s-spike-report.md) · [P2](docs/reviews/phase-p2-verification-report.md) |
| **iOS shared shell** (iOS 26+) | iPhone 15 (Apple A16 GPU) | *OCTOPATH TRAVELER II* over USB-C with real-time GPU `BC → ASTC` transcoding, steady `58.0 fps`, `0` audio underruns, `0` errors | [Phase I](docs/reviews/phase-i-ios-shell-report.md) |
| **Windows 11 x64** (`droidplay-x64` unified) | NVIDIA RTX 4060 Laptop GPU | *Pokémon Sword* v1.3.2+DLC locked `30.0 fps` at 1080p, `143` pipelines `0` failures, `0` WASAPI underruns; Mac ↔ Win11 live save roundtrip; also builds JDK-free Android APKs without a Mac | [W1](docs/reviews/phase-w1-acceptance-report.md) · [W2](docs/reviews/phase-w2-droidplay-x64-report.md) · [W3](docs/reviews/phase-w3-save-migration-report.md) |
| **Windows 11 x64** (`totk-pc-recomp v0.5.3-rc1`) | NVIDIA RTX 4060 Laptop GPU | *Tears of the Kingdom* 1.4.3 base+update `.nsz` native unpack & headless build (`1,841.54 s`, `49.52 GiB` peak), `52.1 fps` mean / `41.2 fps` 1% low at `1920×1200`, DLSS `310.9.1` | [W0](docs/reviews/phase-w0-benchmark-report.md) |
| **Windows 11 x64** (`kirikae v0.1.2` + MIT plugin) | NVIDIA RTX 4060 Laptop GPU | *Pokémon Sword* 1080p first frame presented, `27.14 s` hot rebuild & `100.0%` native PGO (steady gameplay awaits upstream event-handle fix) | [W0](docs/reviews/phase-w0-benchmark-report.md) |

> Note: Adreno/Turnip and Switch 2 `mkw-recomp` (`VK_EXT_mesh_shader=true` confirmed on RTX 4060) remain honestly marked untested pending corresponding test hardware / owned Switch 2 game dumps.

---

## Architecture

<p align="center">
  <img src="docs/images/architecture-en.jpg" alt="Architecture overview" width="100%" />
</p>

See [docs/00-master-architecture.md](docs/00-master-architecture.md) (Chinese).

---

## Quick Start

```bash
# 1. Sync pinned droidplay-core + 18 CastNX patches
python3 tools/engine.py sync
python3 tools/engine.py check

# 2. macOS launcher (macOS / Android / iOS)
swift test --package-path frontend
swift run --package-path frontend CastNXApp

# 3. Repo CI checks & offline interactive UI prototype
python3 tools/ci_check.py
python3 -m unittest discover -s tools/tests -v
open docs/ui-preview/index.html
```

On Windows 11 x64:

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows_verify.ps1
cargo test --manifest-path windows/Cargo.toml -p castnx-core -p castnx-core-cli
```

---

## Documents

[00 architecture](docs/00-master-architecture.md) · [01 Android](docs/01-android-spec.md) · [02 UI spec](docs/02-ui-ux-design-spec.md) · [03 plan](docs/03-implementation-plan.md) · [04 Windows](docs/04-windows-spec.md) · [05 decisions](docs/05-decision-log.md) · [06 Windows W1](docs/06-windows-w1-design.md) · [07 Windows W2 x64](docs/07-windows-w2-x64-host-design.md) · Reports: [Spike](docs/reviews/phase-s-spike-report.md) · [Gate G2](docs/reviews/gate-g2-acceptance-report.md) · [P2](docs/reviews/phase-p2-verification-report.md) · [Phase I](docs/reviews/phase-i-ios-shell-report.md) · [W0](docs/reviews/phase-w0-benchmark-report.md) · [W1](docs/reviews/phase-w1-acceptance-report.md) · [W2](docs/reviews/phase-w2-droidplay-x64-report.md) · [W3](docs/reviews/phase-w3-save-migration-report.md) (all in Chinese)

## Acknowledgements

[seedds/nxnative](https://github.com/seedds/nxnative) · [enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core) · [LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple) · [jhaizhou-ops/S2Arm](https://github.com/jhaizhou-ops/S2Arm) · [lioncash/dynarmic](https://github.com/lioncash/dynarmic) · [Tauri](https://github.com/tauri-apps/tauri) · [Cor3Duo/kirikae](https://github.com/Cor3Duo/kirikae) · [valentderah/totk-pc-recomp](https://github.com/valentderah/totk-pc-recomp) · [adriadam10/mkw-recomp](https://github.com/adriadam10/mkw-recomp) · [bylaws/libadrenotools](https://github.com/bylaws/libadrenotools). Full list: [NOTICE](NOTICE), [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

## License

[MIT](LICENSE). Files ported from S2Arm keep their Apache-2.0 license and headers.
