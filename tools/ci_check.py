#!/usr/bin/env python3
"""Karto repository hygiene, isolation, documentation, and build invariant checks.

Runs identically on developer machines (`python3 tools/ci_check.py`) and GitHub Actions CI.
Zero third-party Python dependencies required, and leaves no __pycache__ side effects.
"""
from __future__ import annotations

import ast
import json
import re
import subprocess
import sys
from html.parser import HTMLParser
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
    "docs/ui-preview/index.html",
    "design/tokens.json",
]

FORBIDDEN_EXTS = {
    ".nsp", ".nsz", ".dnsp", ".xci", ".xcz", ".nup", ".nx",
    ".nca", ".nso", ".nro", ".nacp", ".romfs", ".img",
    ".apk", ".xapk", ".ipa", ".s2arm",
    ".exe", ".dll", ".msi", ".pdb",
    ".keys", ".p12", ".keystore", ".jks",
}
FORBIDDEN_NAMES = {"prod.keys", "title.keys"}

LEGACY_ISOLATION_PATTERNS = [
    "OmniNX",
    "OmniNSX",
    "OminiNS",
    "org.omninx",
    "CastNX",
    "io.github.wufulin.castnx",
    "io.github.wufulin.karto",
    "castnx-user.p12",
    "Application Support/CastNX",
    "NS Port Builder",
    "org.nxnative.NSPortBuilder",
    "org.nxnative.android",
    "org.nxnative.game.",
    "org.nxnative.shell",
    "nxnative-debug.jks",
    "Application Support/nxnative",
    "Application Support/NX2Apple",
    "org.s2arm.",
]

SWIFT_MAX_LINES = 800
RUST_MAX_LINES = 800
MD_LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
HTML_ATTR_RE = re.compile(r"""(?:src|href)=["']([^"']+)["']""")
SKIP_DIRS = {".git", ".build", ".venv", "venv", "engine", "engines", "toolchains", "target"}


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
        if any(part in SKIP_DIRS for part in path.parts):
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
                f"[forbidden-asset] Tracked restricted binary/key/game file: {path.relative_to(ROOT)}"
            )


def check_brand_isolation(errors: list[str]) -> None:
    code_dirs = [
        "frontend/Sources",
        "ios-shell",
        "windows/crates",
        "windows/src-tauri/src",
        "windows/ui",
        "tools",
        "scripts",
        "patches",
        "design",
    ]
    self_path = Path(__file__).resolve()
    code_exts = {
        ".swift", ".py", ".c", ".h", ".m", ".mm", ".cpp", ".sh", ".ps1",
        ".rs", ".toml", ".js", ".mjs", ".ts", ".css", ".html",
        ".json", ".patch", ".diff",
    }
    for rel_dir in code_dirs:
        base = ROOT / rel_dir
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            if not path.is_file() or path.resolve() == self_path:
                continue
            suffix = path.suffix.lower()
            if suffix not in code_exts:
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            # In unified diff patches, only inspect added '+' lines so removing upstream IDs is allowed.
            if suffix in {".patch", ".diff"}:
                text = "\n".join(
                    ln for ln in text.splitlines()
                    if ln.startswith("+") and not ln.startswith("+++")
                )
            for pat in LEGACY_ISOLATION_PATTERNS:
                if pat in text:
                    errors.append(
                        f"[isolation] Disallowed legacy/upstream identifier '{pat}' found in {path.relative_to(ROOT)}"
                    )


def check_swift_file_sizes(errors: list[str]) -> None:
    sources = ROOT / "frontend" / "Sources"
    if not sources.is_dir():
        return
    forbidden_imports = {
        "KartoCore": ("SwiftUI", "AppKit", "KartoModel", "KartoLauncher", "KartoApp"),
        "KartoModel": ("SwiftUI", "AppKit", "KartoLauncher", "KartoApp"),
        "KartoLauncher": ("KartoApp",),
    }
    for path in sorted(sources.rglob("*.swift")):
        text = path.read_text(encoding="utf-8")
        lines = text.splitlines()
        if len(lines) > SWIFT_MAX_LINES:
            errors.append(
                f"[swift-size] {path.relative_to(ROOT)} has {len(lines)} lines (limit: {SWIFT_MAX_LINES})"
            )
        for forbidden_license in ("SPDX-License-Identifier: Apache-2.0", "S2Arm contributors"):
            if forbidden_license in text:
                errors.append(
                    f"[license] Disallowed S2Arm/Apache-2.0 marker '{forbidden_license}' in {path.relative_to(ROOT)} (see D-012)"
                )
        rel_parts = path.relative_to(sources).parts
        layer = rel_parts[0] if rel_parts else ""
        for mod in forbidden_imports.get(layer, ()):
            for ln in lines:
                stripped = ln.strip()
                if stripped == f"import {mod}" or stripped.startswith(f"import {mod}."):
                    errors.append(
                        f"[swift-layer] {path.relative_to(ROOT)} ({layer}) must not import {mod}"
                    )


def check_rust_file_sizes(errors: list[str]) -> None:
    win_root = ROOT / "windows"
    if not win_root.is_dir():
        return
    for path in sorted(win_root.rglob("*.rs")):
        if any(part in SKIP_DIRS for part in path.parts):
            continue
        lines = path.read_text(encoding="utf-8").splitlines()
        if len(lines) > RUST_MAX_LINES:
            errors.append(
                f"[rust-size] {path.relative_to(ROOT)} has {len(lines)} lines (limit: {RUST_MAX_LINES})"
            )


def check_windows_ui_offline(errors: list[str]) -> None:
    ui_dir = ROOT / "windows" / "ui"
    if not ui_dir.is_dir():
        return
    for path in sorted(ui_dir.rglob("*")):
        if not path.is_file() or path.suffix.lower() not in {".html", ".css", ".js", ".mjs"}:
            continue
        text = path.read_text(encoding="utf-8")
        if path.suffix.lower() == ".html":
            try:
                HTMLParser().feed(text)
            except Exception as exc:
                errors.append(f"[windows-ui] HTML parse error in {path.relative_to(ROOT)}: {exc}")
        for url_prefix in ("http://", "https://"):
            if url_prefix in text:
                errors.append(
                    f"[windows-ui] External network URL ({url_prefix}) is forbidden in offline UI {path.relative_to(ROOT)}"
                )


def check_markdown_links(errors: list[str]) -> None:
    md_files = sorted(
        p for p in ROOT.rglob("*.md")
        if not any(part in SKIP_DIRS for part in p.parts)
    )
    for md in md_files:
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
        if any(part in SKIP_DIRS for part in path.parts):
            continue
        try:
            ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
        except SyntaxError as exc:
            errors.append(f"[python-syntax] {path.relative_to(ROOT)}: {exc}")


def check_ui_prototype(errors: list[str]) -> None:
    proto = ROOT / "docs" / "ui-preview" / "index.html"
    if not proto.is_file():
        return
    text = proto.read_text(encoding="utf-8")
    try:
        HTMLParser().feed(text)
    except Exception as exc:
        errors.append(f"[prototype] HTML parse error in docs/ui-preview/index.html: {exc}")
    for url_prefix in ("http://", "https://"):
        if url_prefix in text:
            errors.append(
                f"[prototype] External network URL ({url_prefix}) is forbidden in offline prototype docs/ui-preview/index.html"
            )
    for legacy in ("OmniNX", "OmniNSX", "OminiNS", "CastNX"):
        if legacy in text:
            errors.append(f"[prototype] Legacy brand '{legacy}' found in docs/ui-preview/index.html")


def check_design_tokens(errors: list[str]) -> None:
    gen = ROOT / "tools" / "gen_tokens.py"
    if not gen.is_file():
        return
    res = subprocess.run(
        [sys.executable, "-B", str(gen), "--check"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        detail = (res.stderr or res.stdout).strip()
        errors.append(f"[design-tokens] {detail or 'DesignTokens.swift out of date with design/tokens.json'}")


def check_dex_template(errors: list[str]) -> None:
    tool = ROOT / "tools" / "build_dex_template.py"
    if not tool.is_file():
        return
    res = subprocess.run(
        [sys.executable, "-B", str(tool), "--check"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        detail = (res.stderr or res.stdout).strip()
        errors.append(f"[dex-template] {detail or 'tools/dex_template/classes.dex validation failed'}")


def main() -> int:
    errors: list[str] = []
    files = tracked_files()

    check_required_files(errors)
    check_json_files(errors)
    check_forbidden_assets(files, errors)
    check_brand_isolation(errors)
    check_swift_file_sizes(errors)
    check_rust_file_sizes(errors)
    check_windows_ui_offline(errors)
    check_design_tokens(errors)
    check_dex_template(errors)
    check_markdown_links(errors)
    check_python_syntax(errors)
    check_ui_prototype(errors)

    if errors:
        print(f"Karto CI check FAILED ({len(errors)} issue(s)):", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    print("Karto CI check PASSED (all gates green).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
