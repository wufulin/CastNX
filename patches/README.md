# CastNX Engine Patch Queue

CastNX pins [`enjoyerofslop/droidplay-core`](https://github.com/enjoyerofslop/droidplay-core) (MIT) at the commit SHA recorded in [`.upstream-ref`](../.upstream-ref) and applies the ordered patches listed in [`series`](series) via `python3 tools/engine.py sync`.

## Directory Layout

- `brand/` — CastNX branding, bundle/package ID isolation (`io.github.wufulin.castnx.*`), private PKCS12 keystore path, 16 KB `.so` alignment, and isolated macOS `DM_SAVE` / logs paths. (`Upstream-Status: Inappropriate`)
- `android/` — Standalone game APK loop improvements: `.nsz` update fix (PR #564), `spv.zip` compression (PR #565), chunked SHA-256 auto-install & media `.romfs` auto-discovery, pause-menu save export/import (`GameAppSaves`), JDK-free `mkapk`/`apksign` standalone packaging (`0005`), and Mali `spv_readonly` write-tracking fix (`0006`, PR #567).
- `apple/` — Cross-platform `build-seeds` extraction cache (`0001`), iOS non-BC GPU BC1-3→ASTC 4×4 GPU transcoding & BC4–7 CPU decode (`0002`), `DMMSLTR1` RomFS shader trailer support (`0003`), and `--shell-framework` / `DM_FRAMEWORK_ONLY` Route C shared shell framework build mode (`0004`).
- `windows_x64/` — Phase W2 four-platform-unified Windows 11 x64 host (`droidplay-x64`): `DM_TARGET=x64` NSO rewriter (`0001`), shared `dm/host` + NVN x64 JIT bridge & Windows guards (`0002`), `gfx_vk.c` `VK_KHR_win32_surface` & discrete GPU preference (`0003`), `dm/windows_x64/` (`dynarmic` 0BSD JIT + Win32 Vulkan + WASAPI + XInput, `0004`), and `scripts/build_windows_x64_from_nsp.py` packer (`0005`).

## Patch Rules

1. Every `.patch` file must include `Subject:`, `Upstream-Status:` (`Submitted` / `Pending` / `Inappropriate` / `Backport` / `Accepted`), and `Reason:` headers.
2. Fixes that benefit upstream `droidplay-core` should be submitted upstream first and dropped on pin bump once merged.
3. Added `+` lines in patches must never introduce forbidden legacy identifiers or upstream user data directories (enforced by `python3 tools/ci_check.py`).
4. Verify before committing: `python3 tools/engine.py check && python3 tools/ci_check.py`.
