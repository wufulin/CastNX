# CastNX Engine Patch Queue

CastNX pins [`enjoyerofslop/droidplay-core`](https://github.com/enjoyerofslop/droidplay-core) (MIT) at the commit SHA recorded in [`.upstream-ref`](../.upstream-ref) and applies the ordered patches listed in [`series`](series) via `python3 tools/engine.py sync`.

## Directory Layout

- `brand/` — CastNX branding, bundle/package ID isolation (`io.github.wufulin.castnx.*`), private PKCS12 keystore path, 16 KB `.so` alignment, and isolated macOS `DM_SAVE` / logs paths. (`Upstream-Status: Inappropriate`)
- `android/` — Standalone game APK loop improvements: `.nsz` update fix (PR #564), `spv.zip` compression (PR #565), chunked SHA-256 auto-install & media `.romfs` auto-discovery, pause-menu save export/import (`GameAppSaves`), JDK-free `mkapk`/`apksign` standalone packaging (`0005`), and Mali `spv_readonly` write-tracking fix (`0006`, PR #567).
- `apple/` — Cross-platform `build-seeds` extraction cache (`dm/tools/build_seed.py`) shared between Mac and Android builds.

## Patch Rules

1. Every `.patch` file must include `Subject:`, `Upstream-Status:` (`Submitted` / `Pending` / `Inappropriate` / `Backport` / `Accepted`), and `Reason:` headers.
2. Fixes that benefit upstream `droidplay-core` should be submitted upstream first and dropped on pin bump once merged.
3. Added `+` lines in patches must never introduce forbidden legacy identifiers or upstream user data directories (enforced by `python3 tools/ci_check.py`).
4. Verify before committing: `python3 tools/engine.py check && python3 tools/ci_check.py`.
