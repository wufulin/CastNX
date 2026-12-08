#!/usr/bin/env python3
"""CastNX Windows Kirikae AOT build orchestrator.

Bridges normal encrypted Switch 1 inputs (.xci / .nsp / .nsz / .xcz or folder) and direct
Kirikae inputs (decrypted exefs/+romfs/ folder or .dnsp) into a single one-click pipeline:
1. If `--input` is already a decrypted dump folder (`exefs/` present) or `.dnsp`, passes it
   straight to `kirikae.exe build`.
2. Otherwise locates the base XCI/NSP inside `--input`, decrypts it once into
   `<CASTNX_DATA_DIR>/build-work/<TID>/kirikae-dump` via `.NET 10` `nx_extract.exe` (reusing an
   existing decrypted dump if already present), and then invokes `kirikae.exe build`.
3. Automatically reuses an existing `*.profile` in `--out` (or explicit `--profile`) for PGO.
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import brand_config as BC  # noqa: E402


def _is_kirikae_direct_input(path: Path) -> bool:
    if path.is_file() and path.suffix.lower() == ".dnsp":
        return True
    if path.is_dir():
        for name in ("exefs", "ExeFS"):
            if (path / name).is_dir():
                return True
    return False


def _pick_base_container(path: Path, title_id: str) -> Path:
    if path.is_file():
        return path
    tid_l = title_id.lower()
    exts = {".xci", ".nsp", ".nsz", ".xcz"}
    candidates = [p for p in sorted(path.iterdir()) if p.is_file() and p.suffix.lower() in exts]
    if not candidates:
        raise RuntimeError(f"未在目录中找到 Switch 1 游戏包（.xci/.nsp/.nsz/.xcz）：{path}")
    # Prefer file matching base TitleID (ends with 000) and largest size
    base_matches = [p for p in candidates if tid_l in p.name.lower()]
    pool = base_matches or candidates
    return max(pool, key=lambda p: p.stat().st_size)


def _find_or_build_nx_extract(repo_root: Path, data_root: Path, dotnet_bin: str | None) -> Path:
    exe_name = "nx_extract.exe" if os.name == "nt" else "nx_extract"
    cached = data_root / "toolchains" / "nx_extract" / exe_name
    if cached.is_file():
        return cached
    # Also check droidplay-core's hashed cache under data_root/android/tools/nx_extract-*
    android_tools = data_root / "android" / "tools"
    if android_tools.is_dir():
        for cand in sorted(android_tools.glob(f"nx_extract-*/{exe_name}")):
            if cand.is_file():
                return cand

    dotnet = dotnet_bin or shutil.which("dotnet")
    if not dotnet:
        local_dotnet = data_root / "toolchains" / "dotnet" / ("dotnet.exe" if os.name == "nt" else "dotnet")
        if local_dotnet.is_file():
            dotnet = str(local_dotnet)
    if not dotnet:
        raise RuntimeError("未找到 .NET SDK 10（dotnet），无法自动解密 XCI/NSP 供 Kirikae 重编译")

    csproj = repo_root / "engine" / "dm" / "tools" / "nx_extract" / "nx_extract.csproj"
    if not csproj.is_file():
        raise RuntimeError(f"缺少 nx_extract 源码（请先同步 droidplay-core 引擎）：{csproj}")

    out_dir = data_root / "toolchains" / "nx_extract"
    out_dir.mkdir(parents=True, exist_ok=True)
    print(f"[CastNX] 编译解包工具 nx_extract → {out_dir}", flush=True)
    env = os.environ.copy()
    env.setdefault("DOTNET_CLI_TELEMETRY_OPTOUT", "1")
    env.setdefault("DOTNET_NOLOGO", "1")
    import tempfile
    with tempfile.TemporaryDirectory(prefix="castnx_nx_extract_obj_") as obj_tmp:
        res = subprocess.run(
            [
                dotnet, "build", str(csproj), "-c", "Release",
                "-o", str(out_dir),
                f"-p:BaseIntermediateOutputPath={obj_tmp}{os.sep}",
                "-v", "quiet", "-nologo",
            ],
            env=env,
            check=False,
        )
    if res.returncode != 0 or not cached.is_file():
        raise RuntimeError(f"nx_extract 编译失败（退出码 {res.returncode}）")
    return cached


def _prepare_kirikae_input(
    src: Path,
    title_id: str,
    keys_path: Path | None,
    repo_root: Path,
    data_root: Path,
    dotnet_bin: str | None,
) -> Path:
    if _is_kirikae_direct_input(src):
        print(f"[CastNX] 检测到 Kirikae 直读输入：{src}", flush=True)
        return src

    # Reuse previously extracted dump inside isolated build-work/<TID>/kirikae-dump
    dump_dir = data_root / "build-work" / title_id / "kirikae-dump"
    if (dump_dir / "exefs").is_dir() and any((dump_dir / "exefs").iterdir()):
        print(f"[CastNX] 复用已解密游戏转储（跳过重复解包）：{dump_dir}", flush=True)
        return dump_dir

    if not keys_path or not keys_path.is_file():
        raise RuntimeError(
            "Kirikae 需要已解密目录（exefs/+romfs/）或提供 prod.keys 自动解密 XCI/NSP"
        )

    base_pkg = _pick_base_container(src, title_id)
    nx_extract = _find_or_build_nx_extract(repo_root, data_root, dotnet_bin)
    dump_dir.mkdir(parents=True, exist_ok=True)
    print(f"[CastNX] 正在解密本体供 Kirikae 重编译：{base_pkg.name} → {dump_dir}", flush=True)
    res = subprocess.run(
        [str(nx_extract), str(keys_path), str(base_pkg), "-", str(dump_dir)],
        check=False,
    )
    if res.returncode != 0 or not (dump_dir / "exefs").is_dir():
        raise RuntimeError(f"nx_extract 解密失败（退出码 {res.returncode}）")
    return dump_dir


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="CastNX Windows Kirikae AOT build wrapper")
    ap.add_argument("--kirikae", required=True, help="Path to kirikae.exe")
    ap.add_argument("--input", required=True, help="Game file, folder, decrypted dump, or .dnsp")
    ap.add_argument("--out", required=True, help="Output directory for Windows .exe")
    ap.add_argument("--title-id", required=True, help="16-hex Switch TitleID")
    ap.add_argument("--keys", default=None, help="Path to prod.keys for automatic XCI/NSP decryption")
    ap.add_argument("--dotnet", default=None, help="Optional path to dotnet executable")
    ap.add_argument("--repo-root", default=str(Path(__file__).resolve().parent.parent))
    ap.add_argument("--profile", default=None, help="Optional .profile path for PGO rebuild")
    ap.add_argument("--auto-profile", action="store_true", help="Reuse *.profile found in --out if present")
    ap.add_argument("--no-plugin", action="store_true", help="Disable CastNX MIT friend:u Kirikae plugin")
    args = ap.parse_args(argv)

    tid = BC.normalize_title_id(args.title_id)
    data_root = BC.data_root()
    repo_root = Path(args.repo_root).resolve()
    out_dir = Path(args.out).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    src = Path(args.input).expanduser().resolve()
    keys_path = Path(args.keys).expanduser().resolve() if args.keys else (data_root / "keys" / "prod.keys")

    try:
        kirikae_input = _prepare_kirikae_input(src, tid, keys_path, repo_root, data_root, args.dotnet)
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr, flush=True)
        return 1

    profile = args.profile
    if not profile and args.auto_profile:
        existing_profiles = sorted(out_dir.glob("*.profile"))
        if existing_profiles:
            profile = str(existing_profiles[0])
            print(f"[CastNX] 检测到已有 PGO Profile，自动启用二次补编：{profile}", flush=True)

    cmd = [args.kirikae, "build", str(kirikae_input), "-o", str(out_dir)]
    if profile:
        cmd.extend(["--profile", profile])
    if not args.no_plugin:
        stager = repo_root / "tools" / "kirikae_plugins" / "stage_plugin.py"
        if stager.is_file():
            try:
                sys.path.insert(0, str(stager.parent))
                import stage_plugin  # type: ignore
                staged = stage_plugin.stage_plugin(
                    Path(args.kirikae),
                    data_root / "build-work" / "castnx-friend-plugin",
                )
                cmd.extend(["--plugin", str(staged)])
                print(f"[CastNX] 启用 MIT 离线 friend:* 插件：{staged}", flush=True)
            except Exception as exc:
                print(f"[CastNX] 警告：跳过 friend:* 插件（{exc}）", file=sys.stderr, flush=True)

    env = os.environ.copy()
    env.setdefault("CASTNX_DATA_DIR", str(data_root))
    env.setdefault("CARGO_TARGET_DIR", str(data_root / "build-work" / "kt"))
    env.setdefault("KIRIKAE_SAVES", str(data_root / "saves" / tid / "kirikae"))
    Path(env["CARGO_TARGET_DIR"]).mkdir(parents=True, exist_ok=True)
    Path(env["KIRIKAE_SAVES"]).mkdir(parents=True, exist_ok=True)

    print(f"[CastNX] 启动 Kirikae AOT 重编译 → {out_dir}", flush=True)
    res = subprocess.run(cmd, env=env, check=False)
    if res.returncode == 0:
        exes = sorted(out_dir.glob("*.exe")) if os.name == "nt" else sorted(p for p in out_dir.iterdir() if p.is_file())
        if exes:
            print(f"[CastNX] Windows .exe 构建完成：{exes[0]} ({exes[0].stat().st_size:,} bytes)", flush=True)
    return res.returncode


if __name__ == "__main__":
    raise SystemExit(main())
