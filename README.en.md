<div align="center">

# Karto

**A pure open-source, non-commercial four-platform native packaging and save workbench**

Turn Switch 1 / Switch 2 software legally dumped from your own hardware into local native packages for **macOS, iOS, Android, and Windows 11 x64**.

<p>
  <a href="README.md">简体中文</a> · <strong>English</strong> · <a href="#download--get-started">Download</a> · <a href="CONTRIBUTING.md">Contributing</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="SECURITY.md">Security &amp; Copyright</a>
</p>

<p>
  <a href="https://github.com/wufulin/Karto/actions/workflows/ci.yml"><img src="https://github.com/wufulin/Karto/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/wufulin/Karto/releases"><img src="https://img.shields.io/github/v/release/wufulin/Karto?style=flat-square&color=3ddc84&label=Release" alt="Latest Release" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-f3efe6?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Targets-macOS_·_iOS_·_Android_·_Windows_11_x64-60a5fa?style=flat-square" alt="Targets" />
</p>

</div>

> [!IMPORTANT]
> **Bring Your Own Game (BYOG) & Non-Commercial Notice**
> - **Pure open-source & non-commercial:** Karto is an independent MIT-licensed personal project with no paid edition, no feature paywalls, and no paid early access (see [Decision D-014](docs/05-decision-log.md)).
> - **No games, firmware, or keys:** This repository and its releases do not host, ship, link to, or assist in obtaining any copyrighted games, console firmware, decryption keys (`prod.keys`), or key-dumping tools. Use only files legally dumped from hardware you own.
> - **Personal use only:** Locally generated `.app` / `.apk` / `.exe` packages contain your original program data. **They are strictly for your own personal use — never share or redistribute them.**
> - **Trademark independence:** Karto is not affiliated with, endorsed by, or associated with **Nintendo** or any console manufacturer. All trademarks belong to their respective owners.

---

## What It Is & Who It Is For

Karto is an offline, zero-telemetry desktop workbench for developers and users who want to package and manage their own legitimately dumped software and saves across multiple personal devices:

- **One local library, four target platforms:** Build **macOS `.app`**, **JDK-free standalone Android APKs** (16 KB aligned, APK v2 signed, `adb` install), **iOS 26+ shared shell** packages, and **Windows 11 x64 `.exe`** binaries locally.
- **Two native launchers, one design source of truth:** macOS (four-layer SwiftPM app) and Windows 11 x64 (Tauri 2 + pure-Rust core; also builds Android APKs without a Mac or JDK) generate UI tokens from [design/tokens.json](design/tokens.json) with full keyboard and gamepad navigation.
- **Strict brand & keystore isolation:** Uses dedicated `app.karto.*` identifiers and isolated local data roots, enforces Android signing-key backup before the first APK export ([D-004](docs/05-decision-log.md)), and protects active saves in `FreeSpaceView` storage cleanup.
- **Cross-platform save interoperability:** Bidirectional portable ZIP save migration across macOS, Android, and Windows 11 with pre-restore preview and automatic `pre-restore` rollback snapshots.

---

## Download & Get Started

### 1. Download Prebuilt Launcher (Recommended)

Download the launcher installer for your desktop OS from **[GitHub Releases](https://github.com/wufulin/Karto/releases)**:

- **macOS (Apple Silicon, macOS 14+):** `Karto-<version>-macos-arm64*.dmg` (open and drag `Karto.app` to `Applications`)
- **Windows 11 x64:** `Karto-<version>-windows-x64-setup*.exe` (NSIS installer) or `Karto-<version>-windows-x64*.msi` (requires built-in WebView2 Runtime; Windows on Arm is not supported)

Each release ships **only the launcher binary** plus license files (`LICENSE`, `NOTICE`, `THIRD_PARTY_LICENSES.md`), accompanied by `SHA256SUMS.txt` and an SPDX 2.3 JSON SBOM. Verify downloads with:

```bash
shasum -a 256 -c SHA256SUMS.txt
```

> Note: When code-signing certificates are not configured for a release, archives are explicitly labeled `-unsigned`, and OS Gatekeeper / SmartScreen prompts may require manual approval on first launch.

### 2. Build from Source & Contribute

For local development setup, syncing the pinned engine patch queue, running tests, and submitting pull requests, see **[CONTRIBUTING.md](CONTRIBUTING.md)**.

---

## Architecture Overview

<p align="center">
  <img src="docs/images/architecture-en.jpg" alt="Karto Four-Platform Architecture" width="100%" />
</p>

See [docs/00-master-architecture.md](docs/00-master-architecture.md) (Chinese) for full architectural, data isolation, and license details.

---

## Documentation & Governance

- [CONTRIBUTING.md](CONTRIBUTING.md) — Development setup, source builds, five mandatory CI gates, and release workflow
- [CHANGELOG.md](CHANGELOG.md) — Release history
- [SECURITY.md](SECURITY.md) — Private security disclosure and copyright / DMCA contact instructions
- Technical specs (Chinese): [00 Architecture](docs/00-master-architecture.md) · [01 Android](docs/01-android-spec.md) · [02 UI Spec](docs/02-ui-ux-design-spec.md) · [03 Plan](docs/03-implementation-plan.md) · [04 Windows](docs/04-windows-spec.md) · [05 Decisions (D-001 – D-016)](docs/05-decision-log.md) · [06 Windows W1](docs/06-windows-w1-design.md) · [07 Windows W2 x64](docs/07-windows-w2-x64-host-design.md) · [08 karto-engine Spec](docs/08-karto-engine-spec.md)
- Compliance & attribution: [NOTICE](NOTICE) · [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)

---

## Acknowledgements

[seedds/nxnative](https://github.com/seedds/nxnative) (MIT) · [enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core) (MIT) · [LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple) (MIT) · [lioncash/dynarmic](https://github.com/lioncash/dynarmic) (0BSD) · [Tauri](https://github.com/tauri-apps/tauri) (MIT / Apache-2.0) · [bylaws/libadrenotools](https://github.com/bylaws/libadrenotools) (BSD-2-Clause) & the Mesa Turnip community. Full list in [NOTICE](NOTICE) and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

## License

[MIT License](LICENSE) (all first-party Karto source files are pure MIT; see [Decisions D-012 & D-014](docs/05-decision-log.md)).
