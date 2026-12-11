#!/usr/bin/env python3
"""Generate per-platform compatibility catalog design/profiles_index.json from karto-engine.

Strictly follows docs/08-karto-engine-spec.md Section 5:
  - Profile presence NEVER equals playable status.
  - macOS defaults to `nxnative_profile` ("nxnative Profile") when a profile exists.
  - Android / Windows / iOS default to `profile_unverified` ("Profile 已收录 · 本平台未验证").
  - Only entries backed by real hardware test reports in design/verified_games.json receive
    `verified_playable` ("已实测可玩") on that specific platform.
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_ENGINE = ROOT / "engine"
DEFAULT_VERIFIED = ROOT / "design" / "verified_games.json"
DEFAULT_OUT = ROOT / "design" / "profiles_index.json"

PLATFORMS = ("mac", "android", "windows", "ios")
LABELS = {
    "verified_playable": "已实测可玩",
    "profile_unverified": "Profile 已收录 · 本平台未验证",
    "nxnative_profile": "nxnative Profile",
    "generic_mode": "通用模式",
}


def parse_game_tsv(path: Path) -> dict[str, list[list[str]]]:
    rows: dict[str, list[list[str]]] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        cols = [c.strip() for c in line.split("\t")]
        rows.setdefault(cols[0], []).append(cols[1:])
    return rows


def first_val(rows: dict[str, list[list[str]]], key: str, default: str = "") -> str:
    vals = rows.get(key)
    if not vals:
        return default
    return "\t".join(vals[0])


def console_of(tid: str, tsv_path: Path) -> str:
    if tid.upper().startswith("0400"):
        return "switch2"
    try:
        first_line = tsv_path.read_text(encoding="utf-8", errors="replace").splitlines()[0]
        if first_line.startswith("#") and "(Switch 2" in first_line:
            return "switch2"
    except IndexError:
        pass
    return "switch1"


def engine_commit(engine_dir: Path) -> str:
    ref_file = ROOT / ".upstream-ref"
    if engine_dir.resolve() == DEFAULT_ENGINE.resolve() and ref_file.is_file():
        pinned = ref_file.read_text(encoding="utf-8").strip()
        if pinned:
            return pinned
    res = subprocess.run(
        ["git", "-C", str(engine_dir), "rev-parse", "HEAD"],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode == 0 and res.stdout.strip():
        return res.stdout.strip()
    if ref_file.is_file():
        return ref_file.read_text(encoding="utf-8").strip()
    return "unknown"


def build_index(engine_dir: Path, verified_path: Path) -> dict:
    games_dir = engine_dir / "dm" / "games"
    if not games_dir.is_dir():
        raise FileNotFoundError(f"missing {games_dir}")

    verified_raw = json.loads(verified_path.read_text(encoding="utf-8")) if verified_path.is_file() else {}
    verified_by_platform: dict[str, dict[str, dict]] = verified_raw.get("platforms", {})

    profiles: dict[str, dict] = {}
    switch1_count = 0
    switch2_count = 0
    verified_counts = {p: 0 for p in PLATFORMS}

    for d in sorted(games_dir.iterdir(), key=lambda p: p.name.upper()):
        tsv = d / "game.tsv"
        if not d.is_dir() or not tsv.is_file():
            continue
        tid = d.name.upper()
        rows = parse_game_tsv(tsv)
        console = console_of(tid, tsv)
        if console == "switch2":
            switch2_count += 1
        else:
            switch1_count += 1

        plat_status: dict[str, dict] = {}
        for p in PLATFORMS:
            v = verified_by_platform.get(p, {}).get(tid)
            if v:
                tier = "verified_playable"
                entry = {
                    "tier": tier,
                    "label": LABELS[tier],
                    "device": v.get("device", ""),
                    "report": v.get("report", ""),
                }
                if v.get("note"):
                    entry["note"] = v["note"]
                verified_counts[p] += 1
            elif p == "mac":
                tier = "nxnative_profile"
                entry = {"tier": tier, "label": LABELS[tier]}
            else:
                tier = "profile_unverified"
                entry = {"tier": tier, "label": LABELS[tier]}
            plat_status[p] = entry

        fps_target_s = first_val(rows, "fps_target", "0")
        fps_max_s = first_val(rows, "fps_max", "60")
        profiles[tid] = {
            "titleId": tid,
            "name": first_val(rows, "name", tid),
            "console": console,
            "hasPatchesPy": (d / "patches.py").is_file(),
            "multiProgram": bool(first_val(rows, "programs", "")),
            "fpsTarget": int(fps_target_s) if fps_target_s.isdigit() else 0,
            "fpsMax": int(fps_max_s) if fps_max_s.isdigit() else 60,
            "platforms": plat_status,
        }

    return {
        "schema": 1,
        "engineCommit": engine_commit(engine_dir),
        "policy": "Profile 收录数不等于可玩数量；仅具备真实设备留档报告的作品在该平台标记为已实测可玩。",
        "labels": LABELS,
        "summary": {
            "totalProfiles": len(profiles),
            "switch1Profiles": switch1_count,
            "switch2Profiles": switch2_count,
            "verifiedCounts": verified_counts,
        },
        "profiles": profiles,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Generate design/profiles_index.json from karto-engine profiles.")
    parser.add_argument("--engine", type=Path, default=DEFAULT_ENGINE)
    parser.add_argument("--verified", type=Path, default=DEFAULT_VERIFIED)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--check", action="store_true", help="Exit non-zero if --out differs from generated content")
    args = parser.parse_args(argv)

    data = build_index(args.engine.resolve(), args.verified.resolve())
    rendered = json.dumps(data, indent=2, ensure_ascii=False) + "\n"

    if args.check:
        if not args.out.is_file() or args.out.read_text(encoding="utf-8") != rendered:
            print(f"FAIL: {args.out} is out of date with {args.engine}", file=sys.stderr)
            return 1
        print(f"OK: {args.out} matches ({data['summary']['totalProfiles']} profiles)")
        return 0

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(rendered, encoding="utf-8")
    print(
        f"Wrote {args.out} ({data['summary']['totalProfiles']} profiles: "
        f"Switch1={data['summary']['switch1Profiles']}, Switch2={data['summary']['switch2Profiles']}, "
        f"verified={data['summary']['verifiedCounts']})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
