#!/usr/bin/env python3
"""Stage CastNX's minimal MIT Kirikae `--plugin` crate and ensure `kirikae_rt::services::register` exists.

Idempotent: backs up `runtime/crates/rt/src/services/mod.rs` to `.castnx-orig` once before
inserting the 10-line plugin service registry hook, then writes a build-ready copy of
`castnx_friend_plugin` with `kirikae-rt` pointed at the local Kirikae runtime crate.
"""
from __future__ import annotations

import argparse
import shutil
from pathlib import Path

PLUGIN_SRC = Path(__file__).resolve().parent / "castnx_friend_plugin"

HOOK_MARKER = "pub fn register(name: &'static str, factory: fn() -> Arc<dyn Service>)"
HOOK_SNIPPET = """
static EXTRA_SERVICES: std::sync::RwLock<Vec<(&'static str, fn() -> Arc<dyn Service>)>> =
    std::sync::RwLock::new(Vec::new());

pub fn register(name: &'static str, factory: fn() -> Arc<dyn Service>) {
    if let Ok(mut guard) = EXTRA_SERVICES.write() {
        guard.push((name, factory));
    }
}
"""
OPEN_ANCHOR = "pub fn open(name: &str) -> Arc<dyn Service> {\n"
OPEN_INJECT = """    if let Ok(guard) = EXTRA_SERVICES.read() {
        if let Some((_, factory)) = guard.iter().rev().find(|(n, _)| *n == name) {
            return factory();
        }
    }
"""


def ensure_service_registry_hook(kirikae_exe: Path) -> Path:
    rt_dir = kirikae_exe.resolve().parent / "runtime" / "crates" / "rt"
    services_mod = rt_dir / "src" / "services" / "mod.rs"
    if not services_mod.is_file():
        raise FileNotFoundError(f"kirikae-rt services/mod.rs not found at {services_mod}")

    text = services_mod.read_text(encoding="utf-8")
    if HOOK_MARKER in text:
        return rt_dir

    if OPEN_ANCHOR not in text:
        raise RuntimeError(f"Unexpected kirikae-rt services/mod.rs layout in {services_mod}")

    backup = services_mod.with_suffix(".rs.castnx-orig")
    if not backup.exists():
        shutil.copyfile(services_mod, backup)

    patched = text.replace(
        OPEN_ANCHOR,
        HOOK_SNIPPET + "\n" + OPEN_ANCHOR + OPEN_INJECT,
        1,
    )
    services_mod.write_text(patched, encoding="utf-8", newline="\n")
    return rt_dir


def stage_plugin(kirikae_exe: Path, dest_dir: Path) -> Path:
    rt_dir = ensure_service_registry_hook(kirikae_exe)
    dest_dir.mkdir(parents=True, exist_ok=True)
    src_out = dest_dir / "src"
    src_out.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(PLUGIN_SRC / "src" / "lib.rs", src_out / "lib.rs")

    rt_posix = rt_dir.resolve().as_posix()
    cargo_tpl = (PLUGIN_SRC / "Cargo.toml.in").read_text(encoding="utf-8")
    (dest_dir / "Cargo.toml").write_text(
        cargo_tpl.replace("__KIRIKAE_RT_PATH__", rt_posix),
        encoding="utf-8",
        newline="\n",
    )
    return dest_dir


def main() -> int:
    ap = argparse.ArgumentParser(description="Stage CastNX MIT friend:u Kirikae plugin")
    ap.add_argument("--kirikae", required=True, help="Path to kirikae.exe")
    ap.add_argument("--out", required=True, help="Destination directory for staged plugin crate")
    args = ap.parse_args()
    staged = stage_plugin(Path(args.kirikae), Path(args.out))
    print(f"Staged castnx-friend-plugin at {staged}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
