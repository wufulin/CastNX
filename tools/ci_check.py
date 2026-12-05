#!/usr/bin/env python3
"""OmniNX repository hygiene, isolation, documentation, and build invariant checks.

Runs identically on developer machines (`python3 tools/ci_check.py`) and GitHub Actions CI.
Zero third-party Python dependencies required.
"""
from __future__ import annotations

import json
import py_compile
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parent.parent

REQUIRED_FILES = [
    "LICENSE",
    "NOTICE",
    "THIRD_PARTY_LICENSES.md",
    "README.md",
    "README.en.md",
    "AGENTS.md",
    "feature_list.json",
    "progress.md",
    "docs/images/architecture-zh.jpg",
    "docs/images/architecture-en.jpg",
]

FORBIDDEN_EXTS = {
    ".nsp", ".nsz", ".xci", ".xcz", ".nup",
    ".keys", ".apk", ".ipa", ".s2arm", ".p12", ".keystore", ".jks",
}
FORBIDDEN_NAMES = {"prod.keys", "title.keys"}

LEGACY_ISOLATION_PATTERNS = [
    "NS Port Builder",
    "org.nxnative.NSPortBuilder",
    "org.s2arm.app",
    "org.s2arm.android",
]

SWIFT_MAX_LINES = 800
MD_LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
HTML_ATTR_RE = re.compile(r"""(?:src|href)=["']([^"']+)["']""")


def tracked_files() -> list[Path]:
    res = subprocess.run(
        ["git", "ls-files"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode == 0 and res.stdout.strip():
        return [ROOT / line for line in res.stdout.splitlines() if line.strip()]
    return [p for p in ROOT.rglob("*") if p.is_file() and ".git" not in p.parts]


def check_required_files(errors: list[str]) -> None:
    for rel in REQUIRED_FILES:
        path = ROOT / rel
        if not path.is_file() or path.stat().st_size == 0:
            errors.append(f"[required] Missing or empty required file: {rel}")


def check_json_files(errors: list[str]) -> None:
    for path in sorted(ROOT.rglob("*.json")):
        if ".git" in path.parts or ".build" in path.parts:
            continue
        try:
            json.loads(path.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"[json] Invalid JSON in {path.relative_to(ROOT)}: {exc}")


def check_forbidden_assets(files: list[Path], errors: list[str]) -> None:
    for path in files:
        if not path.exists():
            continue
        name = path.name.lower()
        if name in FORBIDDEN_NAMES or path.suffix.lower() in FORBIDDEN_EXTS:
            errors.append(
                f"[forbidden-asset] Tracked restricted binary/key file: {path.relative_to(ROOT)}"
            )


def check_brand_isolation(errors: list[str]) -> None:
    code_dirs = ["frontend/Sources", "tools", "scripts", "engine-ext"]
    self_path = Path(__file__).resolve()
    for rel_dir in code_dirs:
        base = ROOT / rel_dir
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            if not path.is_file() or path.resolve() == self_path:
                continue
            if path.suffix.lower() not in {".swift", ".py", ".c", ".h", ".m", ".mm", ".cpp", ".sh"}:
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            for pat in LEGACY_ISOLATION_PATTERNS:
                if pat in text:
                    errors.append(
                        f"[isolation] Legacy identifier '{pat}' found in {path.relative_to(ROOT)}"
                    )


def check_swift_file_sizes(errors: list[str]) -> None:
    sources = ROOT / "frontend" / "Sources"
    if not sources.is_dir():
        return
    for path in sorted(sources.rglob("*.swift")):
        lines = len(path.read_text(encoding="utf-8").splitlines())
        if lines > SWIFT_MAX_LINES:
            errors.append(
                f"[swift-size] {path.relative_to(ROOT)} has {lines} lines (limit: {SWIFT_MAX_LINES})"
            )


def check_markdown_links(errors: list[str]) -> None:
    md_files = [ROOT / "README.md", ROOT / "README.en.md", ROOT / "AGENTS.md"]
    docs_dir = ROOT / "docs"
    if docs_dir.is_dir():
        md_files.extend(sorted(docs_dir.rglob("*.md")))

    for md in md_files:
        if not md.is_file():
            continue
        text = md.read_text(encoding="utf-8")
        # Strip fenced code blocks to avoid false positives on example snippets
        stripped = re.sub(r"```.*?```", "", text, flags=re.DOTALL)
        targets = MD_LINK_RE.findall(stripped) + HTML_ATTR_RE.findall(stripped)
        for raw in targets:
            link = raw.strip().split()[0]
            if not link or link.startswith(("#", "http://", "https://", "mailto:", "file://")):
                continue
            rel_part = unquote(link.split("#", 1)[0])
            if not rel_part:
                continue
            resolved = (md.parent / rel_part).resolve()
            if not resolved.exists():
                errors.append(
                    f"[broken-link] {md.relative_to(ROOT)} -> '{link}' does not exist"
                )


def check_python_syntax(errors: list[str]) -> None:
    for path in sorted(ROOT.rglob("*.py")):
        if ".git" in path.parts or ".venv" in path.parts or "venv" in path.parts:
            continue
        try:
            py_compile.compile(str(path), doraise=True)
        except py_compile.PyCompileError as exc:
            errors.append(f"[python-syntax] {path.relative_to(ROOT)}: {exc}")


def check_android_16k_alignment_flag(errors: list[str]) -> None:
    android_dir = ROOT / "engine-ext" / "android"
    if not android_dir.is_dir():
        return
    cmake_files = list(android_dir.rglob("CMakeLists.txt"))
    if not cmake_files:
        return
    combined = "\n".join(p.read_text(encoding="utf-8", errors="ignore") for p in cmake_files)
    if "max-page-size=16384" not in combined:
        errors.append(
            "[android-16k] engine-ext/android CMakeLists.txt must enforce -Wl,-z,max-page-size=16384"
        )


def main() -> int:
    errors: list[str] = []
    files = tracked_files()

    check_required_files(errors)
    check_json_files(errors)
    check_forbidden_assets(files, errors)
    check_brand_isolation(errors)
    check_swift_file_sizes(errors)
    check_markdown_links(errors)
    check_python_syntax(errors)
    check_android_16k_alignment_flag(errors)

    if errors:
        print(f"OmniNX CI check FAILED ({len(errors)} issue(s)):", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    print("OmniNX CI check PASSED (all gates green).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
