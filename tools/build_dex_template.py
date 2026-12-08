#!/usr/bin/env python3
"""Build or verify CastNX's precompiled Android shell `classes.dex` template (Phase P2.1).

Compiles the patched MIT-licensed Java shell sources (`engine/dm/android/java/**/*.java`)
into `tools/dex_template/classes.dex` with a deterministic source-tree SHA-256 manifest
(`tools/dex_template/manifest.json`). End-user Macs without a JDK or Android `build-tools`
reuse this verified template directly via `mkapk.py` + `apksign.py`.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEMPLATE_DIR = ROOT / "tools" / "dex_template"
DEX_PATH = TEMPLATE_DIR / "classes.dex"
MANIFEST_PATH = TEMPLATE_DIR / "manifest.json"
DEFAULT_JAVA_DIR = ROOT / "engine" / "dm" / "android" / "java"
UPSTREAM_REF_PATH = ROOT / ".upstream-ref"
DEFAULT_PLATFORM = "android-35"
DEFAULT_BUILD_TOOLS = "36.0.0"
MIN_API = 29


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def hash_java_sources(java_dir: Path) -> tuple[str, list[str]]:
    if not java_dir.is_dir():
        raise FileNotFoundError(f"Java source directory not found: {java_dir}")
    files = sorted(
        (p for p in java_dir.rglob("*.java") if p.is_file()),
        key=lambda p: p.relative_to(java_dir).as_posix(),
    )
    if not files:
        raise FileNotFoundError(f"No .java files found under {java_dir}")
    h = hashlib.sha256()
    rel_paths: list[str] = []
    for p in files:
        rel = p.relative_to(java_dir).as_posix()
        rel_paths.append(rel)
        content = p.read_bytes().replace(b"\r\n", b"\n")
        h.update(rel.encode("utf-8") + b"\0" + content + b"\0")
    return h.hexdigest(), rel_paths


def find_sdk(explicit: str | None) -> Path:
    candidates = [
        explicit,
        os.environ.get("ANDROID_HOME"),
        os.environ.get("ANDROID_SDK_ROOT"),
        "/opt/homebrew/share/android-commandlinetools",
        str(Path.home() / "Library" / "Android" / "sdk"),
    ]
    for raw in candidates:
        if raw and Path(raw).expanduser().is_dir():
            return Path(raw).expanduser().resolve()
    raise RuntimeError("Android SDK not found; pass --sdk or set ANDROID_HOME")


def find_javac() -> tuple[str, dict[str, str]]:
    env = os.environ.copy()
    homes = [
        env.get("JAVA_HOME"),
        "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home",
        "/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home",
    ]
    for h in homes:
        if not h:
            continue
        jc = Path(h) / "bin" / "javac"
        if jc.is_file() and os.access(jc, os.X_OK):
            env["JAVA_HOME"] = h
            env["PATH"] = f"{Path(h) / 'bin'}:{env.get('PATH', '')}"
            return str(jc), env
    jc_path = shutil.which("javac")
    if jc_path:
        return jc_path, env
    raise RuntimeError("JDK javac not found; OpenJDK 17+ is required only when regenerating the DEX template")


def build_template(java_dir: Path, sdk: Path, build_tools: str, platform: str) -> None:
    jar = sdk / "platforms" / platform / "android.jar"
    if not jar.is_file():
        raise RuntimeError(f"Missing platform jar: {jar}")
    bt_dir = sdk / "build-tools" / build_tools
    if not bt_dir.is_dir():
        bt_root = sdk / "build-tools"
        versions = sorted(p for p in bt_root.iterdir() if p.is_dir()) if bt_root.is_dir() else []
        if not versions:
            raise RuntimeError(f"Missing build-tools under {bt_root}")
        bt_dir = versions[-1]
    d8 = bt_dir / ("d8.bat" if os.name == "nt" else "d8")
    if not d8.is_file():
        raise RuntimeError(f"Missing d8 at {d8}")

    javac, env = find_javac()
    java_sha, rel_files = hash_java_sources(java_dir)
    javas = [str(java_dir / rel) for rel in rel_files]

    with tempfile.TemporaryDirectory(prefix="castnx-dex-template-") as td:
        d = Path(td)
        cls = d / "classes"
        cls.mkdir()
        subprocess.run(
            [
                javac,
                "-source", "8",
                "-target", "8",
                "-Xlint:-options",
                "-encoding", "UTF-8",
                "-bootclasspath", str(jar),
                "-d", str(cls),
                *javas,
            ],
            env=env,
            check=True,
        )
        cjar = d / "classes.jar"
        with zipfile.ZipFile(cjar, "w", zipfile.ZIP_DEFLATED) as zf:
            for r, _, fs in sorted(os.walk(cls)):
                for f in sorted(fs):
                    if f.endswith(".class"):
                        p = Path(r) / f
                        zi = zipfile.ZipInfo(p.relative_to(cls).as_posix(), (2020, 1, 1, 0, 0, 0))
                        zf.writestr(zi, p.read_bytes())

        out_dir = d / "dex"
        out_dir.mkdir()
        subprocess.run(
            [str(d8), "--lib", str(jar), "--min-api", str(MIN_API), "--output", str(out_dir), str(cjar)],
            env=env,
            check=True,
        )
        built_dex = out_dir / "classes.dex"
        if not built_dex.is_file():
            raise RuntimeError("d8 did not produce classes.dex")

        TEMPLATE_DIR.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(built_dex, DEX_PATH)

    dex_sha = sha256_file(DEX_PATH)
    engine_pin = UPSTREAM_REF_PATH.read_text(encoding="utf-8").strip() if UPSTREAM_REF_PATH.is_file() else ""
    manifest = {
        "schema_version": 1,
        "min_api": MIN_API,
        "engine_pin": engine_pin,
        "java_sources_sha256": java_sha,
        "dex_sha256": dex_sha,
        "dex_size_bytes": DEX_PATH.stat().st_size,
        "java_files": rel_files,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(
        f"DEX template built: {DEX_PATH.relative_to(ROOT)} "
        f"({DEX_PATH.stat().st_size:,} bytes, java={java_sha[:12]}, dex={dex_sha[:12]})"
    )


def check_template(java_dir: Path, require_engine: bool = False) -> int:
    if not DEX_PATH.is_file() or not MANIFEST_PATH.is_file():
        print(f"ERROR: Missing DEX template files in {TEMPLATE_DIR.relative_to(ROOT)}", file=sys.stderr)
        return 1
    try:
        manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    except Exception as exc:
        print(f"ERROR: Invalid manifest JSON: {exc}", file=sys.stderr)
        return 1

    actual_dex_sha = sha256_file(DEX_PATH)
    expected_dex_sha = manifest.get("dex_sha256", "")
    if actual_dex_sha != expected_dex_sha:
        print(
            f"ERROR: classes.dex SHA-256 mismatch (expected {expected_dex_sha[:12]}, got {actual_dex_sha[:12]})",
            file=sys.stderr,
        )
        return 1

    if DEX_PATH.read_bytes()[:4] != b"dex\n":
        print("ERROR: classes.dex does not start with valid DEX magic header", file=sys.stderr)
        return 1

    if java_dir.is_dir():
        actual_java_sha, _ = hash_java_sources(java_dir)
        expected_java_sha = manifest.get("java_sources_sha256", "")
        if actual_java_sha != expected_java_sha:
            print(
                f"ERROR: DEX template out of date with {java_dir.relative_to(ROOT)} "
                f"(manifest={expected_java_sha[:12]}, actual={actual_java_sha[:12]}). "
                "Run `python3 tools/build_dex_template.py` to rebuild.",
                file=sys.stderr,
            )
            return 1
    elif require_engine:
        print(f"ERROR: Java sources missing at {java_dir}", file=sys.stderr)
        return 1

    print(
        f"DEX template OK: {DEX_PATH.relative_to(ROOT)} "
        f"({DEX_PATH.stat().st_size:,} bytes, dex={actual_dex_sha[:12]})"
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Build or check CastNX precompiled classes.dex template")
    ap.add_argument("--check", action="store_true", help="Verify classes.dex and manifest.json integrity")
    ap.add_argument("--require-engine", action="store_true", help="With --check: fail if engine/ Java sources are absent")
    ap.add_argument("--java-dir", type=Path, default=DEFAULT_JAVA_DIR, help="Path to dm/android/java")
    ap.add_argument("--sdk", default=None, help="Android SDK root (for building)")
    ap.add_argument("--build-tools", default=DEFAULT_BUILD_TOOLS, help="Android build-tools version")
    ap.add_argument("--platform", default=DEFAULT_PLATFORM, help="Android platform version")
    args = ap.parse_args(argv)

    if args.check:
        return check_template(args.java_dir, require_engine=args.require_engine)

    build_template(args.java_dir, find_sdk(args.sdk), args.build_tools, args.platform)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
