#!/usr/bin/env python3
"""Verify all engine game profiles (dm/games/*/game.tsv) across apple, android, and x64 targets.

Implements Gate GE0b's profile verification requirement (docs/08-karto-engine-spec.md):
  - Loads dm/games/game.py from the specified engine checkout.
  - Verifies every dm/games/<TID>/game.tsv parses cleanly and generates a valid
    game_profile.h under DM_TARGET=apple, DM_TARGET=android, and DM_TARGET=x64.
  - Syntax-checks every dm/games/<TID>/patches.py.
  - Optionally checks dm/tools/nso_asm.py + patch_nso.py multi-target readiness
    and dm/windows_x64/tools/gen_x64_adapters.py generation.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_TARGETS = ("apple", "android", "x64")
TID_RE = re.compile(r"^[0-9A-Fa-f]{16}$")


def load_module(path: Path, name: str):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load module {path}")
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


def check_header_text(tid: str, target: str, text: str) -> list[str]:
    errs: list[str] = []
    if "#pragma once" not in text:
        errs.append(f"{tid}[{target}]: missing #pragma once")
    for macro in ("DM_GAME_ID", "DM_GAME_NAME", "DM_GAME_PROGRAM_ID", "DM_GAME_MODULES"):
        if macro not in text:
            errs.append(f"{tid}[{target}]: missing {macro}")
    return errs


def verify_profiles(
    engine_dir: Path,
    targets: tuple[str, ...] = DEFAULT_TARGETS,
    *,
    check_rewriter: bool = True,
    check_x64_adapters: bool = True,
) -> dict:
    games_dir = engine_dir / "dm" / "games"
    game_py = games_dir / "game.py"
    if not game_py.is_file():
        raise FileNotFoundError(f"missing {game_py}")

    prev_sys_path = list(sys.path)
    prev_env = {
        k: os.environ.get(k)
        for k in ("DM_GAMES_DIR", "DM_GAMES_FIRST", "DM_TARGET", "DM_GAME")
    }
    errors: list[str] = []
    summary: dict = {
        "engineDir": str(engine_dir),
        "targets": list(targets),
        "totalProfiles": 0,
        "switch1Profiles": 0,
        "switch2Profiles": 0,
        "otherProfiles": 0,
        "multiProgramProfiles": 0,
        "patchesPyCount": 0,
        "perTargetPassed": {t: 0 for t in targets},
        "perTargetFailed": {t: 0 for t in targets},
        "rewriterTargetsOk": {},
        "x64AdaptersOk": None,
        "errors": errors,
    }

    try:
        os.environ.pop("DM_GAMES_DIR", None)
        os.environ.pop("DM_GAMES_FIRST", None)
        sys.path.insert(0, str(games_dir))
        game_mod = load_module(game_py, "_karto_verify_game")

        profile_dirs = sorted(
            d for d in games_dir.iterdir()
            if d.is_dir() and (d / "game.tsv").is_file()
        )
        summary["totalProfiles"] = len(profile_dirs)

        for d in profile_dirs:
            tid = d.name
            if not TID_RE.fullmatch(tid):
                errors.append(f"{tid}: profile directory name is not 16 hex digits")
            if tid.upper().startswith("0400"):
                summary["switch2Profiles"] += 1
            elif tid.upper().startswith("0100"):
                summary["switch1Profiles"] += 1
            else:
                summary["otherProfiles"] += 1

            patches_py = d / "patches.py"
            if patches_py.is_file():
                summary["patchesPyCount"] += 1
                try:
                    src = patches_py.read_text(encoding="utf-8")
                    compile(src, str(patches_py), "exec")
                except Exception as exc:
                    errors.append(f"{tid}: patches.py syntax error: {exc}")

            try:
                g = game_mod.Game(d)
                if g.get("programs", ""):
                    summary["multiProgramProfiles"] += 1
            except BaseException as exc:
                errors.append(f"{tid}: failed to parse game.tsv: {exc}")
                for t in targets:
                    summary["perTargetFailed"][t] += 1
                continue

            for t in targets:
                os.environ["DM_TARGET"] = t
                try:
                    hdr = game_mod.header(g)
                    hdr_errs = check_header_text(tid, t, hdr)
                    if hdr_errs:
                        errors.extend(hdr_errs)
                        summary["perTargetFailed"][t] += 1
                    else:
                        summary["perTargetPassed"][t] += 1
                except BaseException as exc:
                    errors.append(f"{tid}[{t}]: header generation failed: {exc}")
                    summary["perTargetFailed"][t] += 1

        if check_rewriter:
            tools_dir = engine_dir / "dm" / "tools"
            patch_nso = tools_dir / "patch_nso.py"
            nso_asm = tools_dir / "nso_asm.py"
            try:
                patch_src = patch_nso.read_text(encoding="utf-8")
                compile(patch_src, str(patch_nso), "exec")
                has_x64 = "nso_asm.TARGET == 'x64'" in patch_src or 'nso_asm.TARGET == "x64"' in patch_src
                has_non_apple = "nso_asm.TARGET != 'apple'" in patch_src or 'nso_asm.TARGET != "apple"' in patch_src
                if not has_x64:
                    errors.append("rewriter: patch_nso.py lost DM_TARGET=x64 handling")
                if not has_non_apple:
                    errors.append("rewriter: patch_nso.py lost non-apple TARGET tag handling")
            except Exception as exc:
                errors.append(f"rewriter: patch_nso.py compile error: {exc}")
                has_x64 = False
                has_non_apple = False

            for t in targets:
                expected_mrs = 0xAA1203E0 if t == "android" else 0xD53BD060
                probe = (
                    "import os, sys\n"
                    f"os.environ['DM_TARGET'] = {t!r}\n"
                    f"sys.path.insert(0, {str(tools_dir)!r})\n"
                    "import nso_asm\n"
                    f"assert nso_asm.TARGET == {t!r}, f'unexpected nso_asm target: {{nso_asm.TARGET!r}}'\n"
                    f"assert nso_asm.MRS_TPIDRRO(0) == {expected_mrs:#x}, f'unexpected MRS_TPIDRRO: {{nso_asm.MRS_TPIDRRO(0):#x}}'\n"
                )
                res = subprocess.run(
                    [sys.executable, "-B", "-c", probe],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                ok = res.returncode == 0 and has_x64 and has_non_apple
                summary["rewriterTargetsOk"][t] = ok
                if res.returncode != 0:
                    msg = (res.stderr or res.stdout).strip().splitlines()
                    tail = msg[-1] if msg else f"exit {res.returncode}"
                    errors.append(f"rewriter[{t}]: nso_asm target check failed ({nso_asm.name}): {tail}")

        if check_x64_adapters:
            gen_script = engine_dir / "dm" / "windows_x64" / "tools" / "gen_x64_adapters.py"
            thunks_s = engine_dir / "dm" / "gfx" / "nvn" / "nvn_thunks.S"
            protos_h = engine_dir / "dm" / "gfx" / "nvn" / "nvn_protos.h"
            if gen_script.is_file() and thunks_s.is_file() and protos_h.is_file():
                with tempfile.TemporaryDirectory(prefix="karto-x64-adapt-") as td:
                    out_c = Path(td) / "x64_nvn_adapters.c"
                    res = subprocess.run(
                        [sys.executable, "-B", str(gen_script), str(thunks_s), str(protos_h), str(out_c)],
                        capture_output=True,
                        text=True,
                        check=False,
                    )
                    ok = res.returncode == 0 and out_c.is_file() and out_c.stat().st_size > 1000
                    summary["x64AdaptersOk"] = ok
                    if not ok:
                        errors.append(
                            f"x64_adapters: gen_x64_adapters.py failed: {(res.stderr or res.stdout).strip()}"
                        )
            else:
                summary["x64AdaptersOk"] = False
                errors.append("x64_adapters: missing gen_x64_adapters.py / nvn_thunks.S / nvn_protos.h")
    finally:
        sys.path[:] = prev_sys_path
        sys.modules.pop("_karto_verify_game", None)
        for k, v in prev_env.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v

    return summary


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Verify all karto-engine game profiles across targets.")
    parser.add_argument("--engine", type=Path, default=ROOT / "engine", help="Path to karto-engine checkout")
    parser.add_argument(
        "--targets",
        default=",".join(DEFAULT_TARGETS),
        help="Comma-separated DM_TARGET values (default: apple,android,x64)",
    )
    parser.add_argument("--no-rewriter", action="store_true", help="Skip patch_nso/nso_asm target import check")
    parser.add_argument("--no-x64-adapters", action="store_true", help="Skip gen_x64_adapters.py check")
    parser.add_argument("--json", dest="json_out", type=Path, help="Optional path to write JSON report")
    args = parser.parse_args(argv)

    targets = tuple(t.strip() for t in args.targets.split(",") if t.strip())
    summary = verify_profiles(
        args.engine.resolve(),
        targets=targets,
        check_rewriter=not args.no_rewriter,
        check_x64_adapters=not args.no_x64_adapters,
    )

    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    print(
        f"verify_profiles: {summary['totalProfiles']} profiles "
        f"(Switch1={summary['switch1Profiles']}, Switch2={summary['switch2Profiles']}, "
        f"multi={summary['multiProgramProfiles']}, patches.py={summary['patchesPyCount']})"
    )
    for t in targets:
        print(
            f"  target={t:<8} header ok={summary['perTargetPassed'][t]} "
            f"failed={summary['perTargetFailed'][t]} "
            f"rewriter={summary['rewriterTargetsOk'].get(t, 'skip')}"
        )
    if summary["x64AdaptersOk"] is not None:
        print(f"  x64 adapters: {'PASS' if summary['x64AdaptersOk'] else 'FAIL'}")

    if summary["errors"]:
        print(f"\nFAIL: {len(summary['errors'])} error(s):", file=sys.stderr)
        for err in summary["errors"][:50]:
            print(f"  - {err}", file=sys.stderr)
        if len(summary["errors"]) > 50:
            print(f"  ... ({len(summary['errors']) - 50} more)", file=sys.stderr)
        return 1

    print("OK: all profiles and target checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
