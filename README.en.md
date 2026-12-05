<div align="center">

# CastNX

**Turn the Switch 1 / Switch 2 games you own into native programs for Mac, iPhone/iPad, Android and Windows 11**

<p>
  <a href="README.md">简体中文</a> · <strong>English</strong> · <a href="docs/00-master-architecture.md">Architecture</a> · <a href="docs/01-android-spec.md">Android</a> · <a href="docs/04-windows-spec.md">Windows</a> · <a href="docs/02-ui-ux-design-spec.md">UI spec</a> · <a href="docs/03-implementation-plan.md">Plan</a>
</p>

<p>
  <a href="https://github.com/wufulin/CastNX/actions/workflows/ci.yml"><img src="https://github.com/wufulin/CastNX/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-f3efe6?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Status-Design_phase-fbbf24?style=flat-square" alt="Status" />
  <img src="https://img.shields.io/badge/Targets-macOS_·_Android_(MVP)_·_iOS_·_Windows_11-3ddc84?style=flat-square" alt="Targets" />
</p>

</div>

> [!WARNING]
> **Design phase: there is no runnable code in this repository yet.** Everything below describes plans, not existing features. This project is not related to **OmniNX**, the NiklasCFW Switch custom firmware pack (see [decision D-007](docs/05-decision-log.md)).

> [!IMPORTANT]
> **Bring your own game.** This project ships, downloads and decrypts no games, firmware or keys. Use games and `prod.keys` dumped from your own console. **Built APKs / EXEs / apps contain the game: they are for your own use only, never share them.** Not affiliated with Nintendo.

---

## What it is

A **four-platform** native porting workbench: one game library that builds **macOS `.app`, standalone Android APKs, iPhone/iPad (shared shell) and Windows 11 `.exe`**, with an S2Arm-style zero-configuration UI.

Instead of rewriting engines, it integrates the best existing open-source work into one consistent product:

| Engine family | Platforms | Base |
|---|---|---|
| **ARM64**: the game's own code runs natively; only a few instructions are rewritten at build time | macOS · iOS · Android | [droidplay-core](https://github.com/enjoyerofslop/droidplay-core) (MIT, nxnative + Android port) |
| **x86-64**: x86 CPUs cannot execute ARM64, so the code is recompiled | Windows 11 x64 | [kirikae](https://github.com/Cor3Duo/kirikae) (AOT, MIT OR Apache-2.0); droidplay-core x64 host (planned); per-game totk-pc-recomp, mkw-recomp (MIT) |

**What sets it apart:** droidplay and S2Arm cover Mac / iOS / Android, and kirikae covers Windows / Linux. This project is the only one covering all four, with the Mac launcher and the later Windows launcher sharing one interaction and design system.

## Architecture

<p align="center">
  <img src="docs/images/architecture-en.jpg" alt="Architecture overview" width="100%" />
</p>

See [docs/00-master-architecture.md](docs/00-master-architecture.md) (Chinese).

## MVP scope (target v0.1.0)

- macOS launcher: Home, export page (**Mac + Android**), export progress, adb install
- Android: one APK per game, installed over adb; the signing key must be backed up when it is first created; saves stay in internal storage
- Devices to verify on: Apple Silicon Mac, OPPO Find X10 (Dimensity 9600, Mali GPU)

iOS and Windows are not in the MVP. Windows will come with a **separate Windows launcher** that needs no Mac; see [docs/04-windows-spec.md](docs/04-windows-spec.md).

## UI prototype

```bash
open docs/ui-preview/index.html
```

## Documents

[00 architecture](docs/00-master-architecture.md) · [01 Android](docs/01-android-spec.md) · [02 UI spec](docs/02-ui-ux-design-spec.md) · [03 plan](docs/03-implementation-plan.md) · [04 Windows](docs/04-windows-spec.md) · [05 decisions](docs/05-decision-log.md) · [plan review](docs/reviews/2026-12-05-plan-review.md) (all in Chinese)

## Acknowledgements

[seedds/nxnative](https://github.com/seedds/nxnative) · [enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core) · [LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple) · [jhaizhou-ops/S2Arm](https://github.com/jhaizhou-ops/S2Arm) · [Cor3Duo/kirikae](https://github.com/Cor3Duo/kirikae) · [valentderah/totk-pc-recomp](https://github.com/valentderah/totk-pc-recomp) · [adriadam10/mkw-recomp](https://github.com/adriadam10/mkw-recomp) · [bylaws/libadrenotools](https://github.com/bylaws/libadrenotools). Full list: [NOTICE](NOTICE), [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

## License

[MIT](LICENSE). Files ported from S2Arm keep their Apache-2.0 license and headers.
