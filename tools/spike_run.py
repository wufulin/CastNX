#!/usr/bin/env python3
"""Isolated runner for Phase S (Spike) commands against engines/droidplay-core.

Keeps all upstream build caches, signing keys, and runtime data inside
`engines/.spike-home` so the host's personal home directory stays untouched.
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENGINE_DIR = ROOT / "engines" / "droidplay-core"
VENV_PY = ROOT / ".venv" / "bin" / "python"
SPIKE_HOME = ROOT / "engines" / ".spike-home"


def build_isolated_env() -> dict[str, str]:
    real_home = Path.home()
    SPIKE_HOME.mkdir(parents=True, exist_ok=True)
    (SPIKE_HOME / ".android").mkdir(parents=True, exist_ok=True)

    env = os.environ.copy()
    env["HOME"] = str(SPIKE_HOME)

    # Preserve existing ADB RSA key read-only so paired Android devices do not re-prompt.
    real_adbkey = real_home / ".android" / "adbkey"
    if real_adbkey.is_file() and not env.get("ANDROID_VENDOR_KEYS"):
        env["ANDROID_VENDOR_KEYS"] = str(real_adbkey)

    sdk_candidates = [
        env.get("ANDROID_HOME"),
        "/opt/homebrew/share/android-commandlinetools",
        str(real_home / "Library/Android/sdk"),
    ]
    for c in sdk_candidates:
        if c and (Path(c) / "platform-tools").is_dir():
            env["ANDROID_HOME"] = c
            env["ANDROID_SDK_ROOT"] = c
            break

    jdk_home = Path("/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home")
    if jdk_home.is_dir():
        env["JAVA_HOME"] = str(jdk_home)

    dotnet_root = Path("/opt/homebrew/opt/dotnet@10/libexec")
    if dotnet_root.is_dir():
        env["DOTNET_ROOT"] = str(dotnet_root)

    extra_bins = [
        "/opt/homebrew/opt/dotnet@10/bin",
        "/opt/homebrew/opt/openjdk@21/bin",
        "/opt/homebrew/bin",
    ]
    current_path = env.get("PATH", "")
    prefix = ":".join(p for p in extra_bins if Path(p).is_dir())
    env["PATH"] = f"{prefix}:{current_path}" if prefix else current_path
    return env


def run_check(env: dict[str, str]) -> int:
    if not ENGINE_DIR.is_dir() or not VENV_PY.is_file():
        print("Missing engines/droidplay-core or .venv. Run Phase S setup first.", file=sys.stderr)
        return 2

    print("=== Android toolchain check (droidplay-core --check) ===")
    rc = subprocess.run(
        [str(VENV_PY), str(ENGINE_DIR / "scripts/build_android_from_nsp.py"), "--check"],
        env=env,
        check=False,
    ).returncode

    print("\n=== Mac S6 prerequisites check ===")
    mac_checks = {
        "xcodebuild": shutil.which("xcodebuild", path=env["PATH"]),
        "dotnet": shutil.which("dotnet", path=env["PATH"]),
        "zstd": shutil.which("zstd", path=env["PATH"]),
        "glslangValidator": shutil.which("glslangValidator", path=env["PATH"]),
        "make": shutil.which("make", path=env["PATH"]),
        "in-repo spirv-cross": str(ENGINE_DIR / "dm/gfx/tools/spirv_cross_bin/spirv-cross")
        if (ENGINE_DIR / "dm/gfx/tools/spirv_cross_bin/spirv-cross").is_file()
        else None,
    }
    mac_ok = True
    for name, resolved in mac_checks.items():
        status = "OK" if resolved else "MISSING"
        if not resolved:
            mac_ok = False
        print(f"  [{status:7s}] {name}: {resolved or 'not found'}")

    mtl = subprocess.run(
        ["xcrun", "-sdk", "macosx", "metal", "--version"],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    if mtl.returncode == 0:
        first_line = (mtl.stdout or mtl.stderr).strip().splitlines()[0]
        print(f"  [OK     ] macOS Metal compiler: {first_line}")
    else:
        mac_ok = False
        print(f"  [MISSING] macOS Metal compiler: {mtl.stderr.strip()}")

    return 0 if (rc == 0 and mac_ok) else 1


def main(argv: list[str]) -> int:
    if not argv or argv[0] in {"-h", "--help"}:
        print("Usage:")
        print("  python3 tools/spike_run.py check")
        print("  python3 tools/spike_run.py android [build_android_from_nsp.py args...]")
        print("  python3 tools/spike_run.py mac [build_ipa_from_nsp.py args...]")
        return 0

    env = build_isolated_env()
    mode, rest = argv[0], argv[1:]
    if mode == "check":
        return run_check(env)
    if mode == "android":
        cmd = [str(VENV_PY), str(ENGINE_DIR / "scripts/build_android_from_nsp.py"), *rest]
        return subprocess.run(cmd, env=env, check=False).returncode
    if mode == "mac":
        cmd = [str(VENV_PY), str(ENGINE_DIR / "scripts/build_ipa_from_nsp.py"), *rest]
        return subprocess.run(cmd, env=env, check=False).returncode

    print(f"Unknown mode '{mode}'. Use check, android, or mac.", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
