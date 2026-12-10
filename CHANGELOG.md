# Changelog

All notable changes to **Karto** are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

> **Note:** Earlier tags (`v0.1.0` – `v0.5.0`) were released under the project's former name (`CastNX`) prior to the brand upgrade in [Decision D-013](docs/05-decision-log.md).

---

## [Unreleased]

### Added
- **Decision D-015 ([docs/05-decision-log.md](docs/05-decision-log.md))**: Replaced personal reverse-domain package IDs (`io.github.wufulin.karto.*`) with `app.karto.*` across macOS, iOS, Android, Windows, patches, and release packaging, and streamlined public docs.
- **Decision D-014 ([docs/05-decision-log.md](docs/05-decision-log.md))**: Formally established Karto as a pure open-source, non-commercial MIT project with strict BYOG communication and community guidelines.
- **Governance & Community Docs**: Added [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), [CHANGELOG.md](CHANGELOG.md), and anti-piracy GitHub Issue templates under `.github/ISSUE_TEMPLATE/`.
- **Automated Release Pipeline (`.github/workflows/release.yml`)**: Tag-triggered (`v*`) and manually dispatchable workflow that runs all five mandatory verification gates before packaging macOS and Windows launcher artifacts, supports optional macOS Developer ID signing/notarization and Windows Authenticode signing (falling back to clearly labeled unsigned draft builds when certificates are absent), bundles `LICENSE` / `NOTICE` / `THIRD_PARTY_LICENSES.md`, generates `SHA256SUMS.txt` and an SPDX 2.3 JSON SBOM (`tools/generate_release_sbom.py`), and publishes a GitHub Draft Release.

### Changed
- **Brand Upgrade to Karto ([D-013](docs/05-decision-log.md))**: Migrated all first-party modules, bundle/package identifiers (`io.github.wufulin.karto.*`), data directories, icons, architecture diagrams, and documentation from `CastNX` to `Karto`.
- **Clean-Room Pure MIT License ([D-012](docs/05-decision-log.md))**: Clean-room rewrote macOS launcher SwiftUI views to remove all remaining Apache-2.0 / S2Arm-derived files, unifying all first-party repository source code under MIT.
- **Windows Engine Convergence ([D-011](docs/05-decision-log.md))**: Retired the early `kirikae` generic AOT candidate and converged the Windows 11 x64 generic runtime on the four-platform unified `droidplay-x64` host.
- **README Overhaul**: Refocused [README.md](README.md) and [README.en.md](README.en.md) on user-facing overview, BYOG & non-commercial compliance boundaries, platform support, and release downloads; moved build and development instructions to [CONTRIBUTING.md](CONTRIBUTING.md).

---

## [0.5.0] - 2026-12-09

### Added
- **Four-Platform Unified `droidplay-x64` Host (Phase W2, [D-010](docs/05-decision-log.md))**: Added `patches/windows_x64/` integrating `dynarmic` (0BSD) AArch64-to-x86-64 JIT, 1:1 `fastmem_pointer=0` memory model with VEH dirty-page tracking, Vulkan rendering (`gfx_vk.c`), WASAPI audio, and XInput support on Windows 11 x64.
- **Cross-Platform Save Migration (Phase W3)**: Implemented portable ZIP save export/import across macOS, Android, and Windows 11 (`DM_SAVE`) with pre-restore preview and automatic `pre-restore` rollback snapshots.
- **Windows Shared Font & Locale Defaults**: Improved CJK shared font selection and default `DM_LANG` behavior on Windows builds.

---

## [0.4.0] - 2026-12-08

### Added
- **Windows 11 x64 Desktop Launcher MVP (Phase W1, [D-009](docs/05-decision-log.md))**: Built native Tauri 2 launcher shell (`windows/src-tauri`), cross-platform pure-Rust core (`windows/crates/karto-core` + CLI), and zero-bundle offline UI (`windows/ui/`) sharing `design/tokens.json` with macOS.
- **Windows Dual-Target Export**: Enabled building both Windows 11 x64 executables and JDK-free Android standalone APKs directly on Windows without a Mac.
- **Toolchain & Environment Hardening**: Added Windows x64 architecture guard ([D-008](docs/05-decision-log.md)), Python 3.12+ and `PYTHONUTF8=1` enforcement, Git for Windows `openssl.exe` detection for JDK-free APK signing, and discrete Vulkan GPU preference.

---

## [0.3.0] - 2026-12-07

### Added
- **iOS 26+ Shared Shell Export (Phase I)**: Added shared-shell project packaging (`ios-shell/`), USB-C deployment workflow, real-time GPU `BC -> ASTC` texture transcoding for Apple GPUs, and `DMMSLTR1` shader trailer support.

---

## [0.2.0] - 2026-12-07

### Added
- **JDK-Free Android APK Packaging (Phase P2)**: Integrated pure-Python `mkapk` / `apksign` with 16 KB `.so` alignment, APK Signature Scheme v2, and isolated package/authority rewriting without requiring a JDK installation.
- **Save Center & `FreeSpaceView`**: Added cross-platform save management and save-locked storage cleanup UI.
- **Upstream Contributions**: Contributed Mali `spv_readonly` fix back to upstream `droidplay-core` (PR #567).

---

## [0.1.0] - 2026-12-07

### Added
- **Initial MVP Launcher (Phase P0 + P1)**: Established pinned `droidplay-core` + patch queue (`tools/engine.py`), four-layer SwiftPM macOS launcher (`Core -> Model -> Launcher -> App`), Home library view, Export view, mandatory Android signing-key backup gate ([D-004](docs/05-decision-log.md)), disk preflight checks, build progress view, and `adb` installation.
- **Repository CI Gates**: Added unified `tools/ci_check.py` enforcing brand/data isolation, forbidden-asset blocking, Swift file size/layer checks, token parity, and documentation link verification.
