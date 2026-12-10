# Karto Engine Pin & Optional Hotfix Queue

Per [Decision D-016](../docs/05-decision-log.md) (Phase E0a), Karto pins its own MIT engine repository [`wufulin/karto-engine`](https://github.com/wufulin/karto-engine) at the commit SHA recorded in [`.upstream-ref`](../.upstream-ref) and syncs it into `engine/` via `python3 tools/engine.py sync`.

## Status After Phase E0a

- All 18 historical Karto patches (`brand/`, `android/`, `apple/`, `windows_x64/`) have been natively committed to `wufulin/karto-engine` (`main`, tagged `v0.6.0-e0a-base`, preserving bit-for-bit identical `dm/` and `scripts/` trees).
- [`series`](series) is intentionally **empty** (`0` active patches) during normal development. Day-to-day engine work lands directly in `wufulin/karto-engine`, and `wufulin/Karto` only advances `.upstream-ref`.
- General-purpose fixes continue to be upstreamed to `enjoyerofslop/droidplay-core` and `seedds/nxnative` per D-016.

## Emergency Hotfix Rules (When Non-Empty)

If a temporary hotfix must be staged in `patches/<scope>/` (`brand`, `android`, `apple`, `windows_x64`) before landing in `wufulin/karto-engine`:

1. Every `.patch` file must include `Subject:`, `Upstream-Status:` (`Submitted` / `Pending` / `Inappropriate` / `Backport` / `Accepted`), and `Reason:` headers.
2. Added `+` lines in patches must never introduce forbidden legacy identifiers or upstream user data directories (enforced by `python3 tools/ci_check.py`).
3. Verify before committing: `python3 -B tools/engine.py check && python3 -B tools/ci_check.py`.
