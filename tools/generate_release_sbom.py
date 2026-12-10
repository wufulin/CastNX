#!/usr/bin/env python3
"""Release bundle hygiene auditor and SPDX 2.3 JSON SBOM generator for Karto.

Zero third-party dependencies (Python 3.12 stdlib only). Used by `.github/workflows/release.yml`
to verify release staging directories contain no restricted game/key assets, include mandatory
license files, and emit a deterministic SPDX 2.3 JSON SBOM covering built archives, Rust crates
(`windows/Cargo.lock`), SwiftPM targets (`frontend/Package.swift`), and upstream attributions
(`THIRD_PARTY_LICENSES.md`).
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import re
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

FORBIDDEN_BUNDLE_EXTS = {
    ".nsp", ".nsz", ".dnsp", ".xci", ".xcz", ".nup", ".nx",
    ".nca", ".nso", ".nro", ".nacp", ".romfs", ".img",
    ".apk", ".xapk", ".ipa", ".s2arm",
    ".keys", ".p12", ".keystore", ".jks",
}
FORBIDDEN_BUNDLE_NAMES = {"prod.keys", "title.keys"}
REQUIRED_LICENSE_FILES = ("LICENSE", "NOTICE", "THIRD_PARTY_LICENSES.md")

SWIFT_TARGET_RE = re.compile(
    r"\.(?:target|executableTarget)\(\s*name:\s*\"([^\"]+)\"",
    re.MULTILINE,
)
MD_ROW_RE = re.compile(r"^\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|$")
MD_URL_RE = re.compile(r"\((https?://[^)]+)\)")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def sanitize_spdx_id(value: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9.\-]+", "-", value).strip("-")
    return cleaned or "item"


def audit_bundle(bundle_dir: Path) -> list[str]:
    errors: list[str] = []
    if not bundle_dir.is_dir():
        return [f"Bundle directory does not exist: {bundle_dir}"]

    found_licenses: set[str] = set()
    file_count = 0

    for path in sorted(bundle_dir.rglob("*")):
        if not path.is_file():
            continue
        file_count += 1
        name_lower = path.name.lower()
        suffix_lower = path.suffix.lower()
        if name_lower in FORBIDDEN_BUNDLE_NAMES or suffix_lower in FORBIDDEN_BUNDLE_EXTS:
            errors.append(
                f"Forbidden asset detected in release bundle: {path.relative_to(bundle_dir)}"
            )
        if path.name in REQUIRED_LICENSE_FILES and path.stat().st_size > 0:
            found_licenses.add(path.name)

    if file_count == 0:
        errors.append(f"Release bundle directory is empty: {bundle_dir}")

    for req in REQUIRED_LICENSE_FILES:
        if req not in found_licenses:
            errors.append(f"Missing required license/attribution file in release bundle: {req}")

    return errors


def parse_cargo_lock(lock_path: Path) -> list[dict[str, str]]:
    if not lock_path.is_file():
        return []
    data = tomllib.loads(lock_path.read_text(encoding="utf-8"))
    packages: list[dict[str, str]] = []
    seen: set[tuple[str, str]] = set()
    for pkg in data.get("package", []):
        name = str(pkg.get("name", "")).strip()
        version = str(pkg.get("version", "")).strip()
        if not name or not version or (name, version) in seen:
            continue
        seen.add((name, version))
        packages.append(
            {
                "name": name,
                "version": version,
                "source": str(pkg.get("source", "")).strip(),
                "checksum": str(pkg.get("checksum", "")).strip(),
            }
        )
    packages.sort(key=lambda item: (item["name"].lower(), item["version"]))
    return packages


def parse_swift_targets(package_swift: Path) -> list[str]:
    if not package_swift.is_file():
        return []
    text = package_swift.read_text(encoding="utf-8")
    return sorted(set(SWIFT_TARGET_RE.findall(text)))


def parse_third_party_licenses(md_path: Path) -> list[dict[str, str]]:
    if not md_path.is_file():
        return []
    items: list[dict[str, str]] = []
    in_integrated_section = False
    for raw_line in md_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if line.startswith("## "):
            in_integrated_section = "integrated" in line.lower() or "upstream" in line.lower()
            continue
        if not in_integrated_section:
            continue
        match = MD_ROW_RE.match(line)
        if not match:
            continue
        comp, repo, lic, _use = (g.strip() for g in match.groups())
        if comp.lower() in {"component", "---"} or set(comp) <= {"-"}:
            continue
        url_match = MD_URL_RE.search(repo)
        items.append(
            {
                "name": re.sub(r"`+", "", comp),
                "url": url_match.group(1) if url_match else "NOASSERTION",
                "license": lic,
            }
        )
    return items


def build_spdx_document(
    *,
    version: str,
    commit: str,
    repo_root: Path,
    artifacts: list[Path],
    created: str | None = None,
) -> dict:
    timestamp = created or dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    clean_version = version.lstrip("v") or "0.0.0-dev"
    root_id = "SPDXRef-Package-Karto"

    packages: list[dict] = [
        {
            "name": "Karto",
            "SPDXID": root_id,
            "versionInfo": clean_version,
            "downloadLocation": "https://github.com/wufulin/Karto",
            "filesAnalyzed": False,
            "licenseConcluded": "MIT",
            "licenseDeclared": "MIT",
            "copyrightText": "Copyright (c) 2026 Karto Contributors",
            "comment": f"Git commit: {commit}" if commit else "Karto desktop launcher release",
        }
    ]
    relationships: list[dict] = [
        {
            "spdxElementId": "SPDXRef-DOCUMENT",
            "relationshipType": "DESCRIBES",
            "relatedSpdxElement": root_id,
        }
    ]

    used_ids: set[str] = {root_id}

    def alloc_id(prefix: str, label: str) -> str:
        base = f"SPDXRef-{prefix}-{sanitize_spdx_id(label)}"
        candidate = base
        idx = 2
        while candidate in used_ids:
            candidate = f"{base}-{idx}"
            idx += 1
        used_ids.add(candidate)
        return candidate

    for artifact in sorted(artifacts, key=lambda p: p.name):
        if not artifact.is_file():
            continue
        spdx_id = alloc_id("Artifact", artifact.name)
        packages.append(
            {
                "name": artifact.name,
                "SPDXID": spdx_id,
                "versionInfo": clean_version,
                "downloadLocation": (
                    f"https://github.com/wufulin/Karto/releases/download/v{clean_version}/{artifact.name}"
                ),
                "filesAnalyzed": False,
                "checksums": [
                    {
                        "algorithm": "SHA256",
                        "checksumValue": sha256_file(artifact),
                    }
                ],
                "licenseConcluded": "MIT",
                "licenseDeclared": "MIT",
                "copyrightText": "Copyright (c) 2026 Karto Contributors",
            }
        )
        relationships.append(
            {
                "spdxElementId": root_id,
                "relationshipType": "CONTAINS",
                "relatedSpdxElement": spdx_id,
            }
        )

    for target in parse_swift_targets(repo_root / "frontend" / "Package.swift"):
        spdx_id = alloc_id("Swift", target)
        packages.append(
            {
                "name": target,
                "SPDXID": spdx_id,
                "versionInfo": clean_version,
                "downloadLocation": "https://github.com/wufulin/Karto",
                "filesAnalyzed": False,
                "licenseConcluded": "MIT",
                "licenseDeclared": "MIT",
                "copyrightText": "Copyright (c) 2026 Karto Contributors",
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": f"pkg:swift/github.com/wufulin/Karto/{target}@{clean_version}",
                    }
                ],
            }
        )
        relationships.append(
            {
                "spdxElementId": root_id,
                "relationshipType": "CONTAINS",
                "relatedSpdxElement": spdx_id,
            }
        )

    for crate in parse_cargo_lock(repo_root / "windows" / "Cargo.lock"):
        spdx_id = alloc_id("Cargo", f"{crate['name']}-{crate['version']}")
        is_local = not crate["source"]
        pkg_entry: dict = {
            "name": crate["name"],
            "SPDXID": spdx_id,
            "versionInfo": crate["version"],
            "downloadLocation": (
                "https://github.com/wufulin/Karto"
                if is_local
                else f"https://crates.io/crates/{crate['name']}/{crate['version']}"
            ),
            "filesAnalyzed": False,
            "licenseConcluded": "MIT" if is_local else "NOASSERTION",
            "licenseDeclared": "MIT" if is_local else "NOASSERTION",
            "copyrightText": "Copyright (c) 2026 Karto Contributors" if is_local else "NOASSERTION",
            "externalRefs": [
                {
                    "referenceCategory": "PACKAGE-MANAGER",
                    "referenceType": "purl",
                    "referenceLocator": f"pkg:cargo/{crate['name']}@{crate['version']}",
                }
            ],
        }
        if crate["checksum"]:
            pkg_entry["checksums"] = [
                {
                    "algorithm": "SHA256",
                    "checksumValue": crate["checksum"],
                }
            ]
        packages.append(pkg_entry)
        relationships.append(
            {
                "spdxElementId": root_id,
                "relationshipType": "CONTAINS" if is_local else "DEPENDS_ON",
                "relatedSpdxElement": spdx_id,
            }
        )

    for upstream in parse_third_party_licenses(repo_root / "THIRD_PARTY_LICENSES.md"):
        spdx_id = alloc_id("Upstream", upstream["name"])
        packages.append(
            {
                "name": upstream["name"],
                "SPDXID": spdx_id,
                "versionInfo": "pinned",
                "downloadLocation": upstream["url"],
                "filesAnalyzed": False,
                "licenseConcluded": "NOASSERTION",
                "licenseDeclared": "NOASSERTION",
                "comment": f"Declared upstream license in THIRD_PARTY_LICENSES.md: {upstream['license']}",
                "copyrightText": "NOASSERTION",
            }
        )
        relationships.append(
            {
                "spdxElementId": root_id,
                "relationshipType": "OPTIONAL_DEPENDENCY_OF",
                "relatedSpdxElement": spdx_id,
            }
        )

    return {
        "spdxVersion": "SPDX-2.3",
        "dataLicense": "CC0-1.0",
        "SPDXID": "SPDXRef-DOCUMENT",
        "name": f"Karto-{clean_version}",
        "documentNamespace": (
            f"https://github.com/wufulin/Karto/releases/tag/v{clean_version}/sbom-{commit[:12] or 'local'}"
        ),
        "creationInfo": {
            "created": timestamp,
            "creators": [
                "Tool: karto-generate-release-sbom-1.0",
                "Organization: Karto Contributors",
            ],
        },
        "packages": packages,
        "relationships": relationships,
    }


def cmd_audit_bundle(args: argparse.Namespace) -> int:
    errors = audit_bundle(Path(args.dir).resolve())
    if errors:
        for err in errors:
            print(f"[audit-bundle] ERROR: {err}", file=sys.stderr)
        return 1
    print(f"[audit-bundle] PASSED: {args.dir}")
    return 0


RELEASE_ARTIFACT_EXTS = {".dmg", ".exe", ".msi", ".zip", ".tar", ".gz"}


def cmd_sbom(args: argparse.Namespace) -> int:
    artifacts: list[Path] = [Path(p).resolve() for p in (args.artifact or [])]
    if args.artifacts_dir:
        adir = Path(args.artifacts_dir).resolve()
        if adir.is_dir():
            for child in sorted(adir.iterdir()):
                if child.is_file() and child.suffix.lower() in RELEASE_ARTIFACT_EXTS:
                    artifacts.append(child)

    doc = build_spdx_document(
        version=args.version,
        commit=args.commit or "",
        repo_root=Path(args.repo_root).resolve(),
        artifacts=artifacts,
    )
    out_path = Path(args.out).resolve()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(doc, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"[sbom] Wrote SPDX 2.3 JSON with {len(doc['packages'])} packages to {out_path}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Karto release bundle auditor & SPDX 2.3 SBOM generator")
    sub = parser.add_subparsers(dest="command", required=True)

    p_audit = sub.add_parser("audit-bundle", help="Check a release staging directory for hygiene & license files")
    p_audit.add_argument("--dir", required=True, help="Path to staging directory to inspect")
    p_audit.set_defaults(func=cmd_audit_bundle)

    p_sbom = sub.add_parser("sbom", help="Generate SPDX 2.3 JSON SBOM for a Karto release")
    p_sbom.add_argument("--version", required=True, help="Release version or tag (e.g. v0.6.0)")
    p_sbom.add_argument("--commit", default="", help="Git commit SHA")
    p_sbom.add_argument("--repo-root", default=str(ROOT), help="Repository root directory")
    p_sbom.add_argument("--artifacts-dir", default="", help="Directory containing built release archives")
    p_sbom.add_argument("--artifact", action="append", default=[], help="Explicit release archive path(s)")
    p_sbom.add_argument("--out", required=True, help="Output SPDX JSON file path")
    p_sbom.set_defaults(func=cmd_sbom)

    parsed = parser.parse_args(argv)
    return int(parsed.func(parsed))


if __name__ == "__main__":
    raise SystemExit(main())
