#!/usr/bin/env python3
"""Unit tests for Karto release bundle auditor and SPDX 2.3 SBOM generator."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent.parent
REPO_ROOT = TOOLS_DIR.parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import generate_release_sbom as rel_sbom  # noqa: E402


class ReleaseSbomTests(unittest.TestCase):
    def test_audit_bundle_passes_with_required_licenses(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            stage = Path(tmp)
            (stage / "Karto.app").mkdir()
            (stage / "Karto.app" / "KartoApp").write_bytes(b"binary")
            for name in rel_sbom.REQUIRED_LICENSE_FILES:
                (stage / name).write_text("license text\n", encoding="utf-8")
            self.assertEqual(rel_sbom.audit_bundle(stage), [])

    def test_audit_bundle_rejects_missing_license_and_forbidden_assets(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            stage = Path(tmp)
            (stage / "LICENSE").write_text("MIT\n", encoding="utf-8")
            (stage / "prod.keys").write_text("secret\n", encoding="utf-8")
            (stage / "dump.nsp").write_bytes(b"00")
            errors = rel_sbom.audit_bundle(stage)
            joined = "\n".join(errors)
            self.assertIn("prod.keys", joined)
            self.assertIn("dump.nsp", joined)
            self.assertIn("NOTICE", joined)
            self.assertIn("THIRD_PARTY_LICENSES.md", joined)

    def test_spdx_document_includes_artifacts_swift_cargo_and_upstreams(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            fake_dmg = tmp_dir / "Karto-0.6.0-macos-arm64-unsigned.dmg"
            fake_dmg.write_bytes(b"karto-macos-dmg-installer")
            fake_exe = tmp_dir / "Karto-0.6.0-windows-x64-setup-unsigned.exe"
            fake_exe.write_bytes(b"karto-windows-nsis-installer")
            fake_msi = tmp_dir / "Karto-0.6.0-windows-x64-unsigned.msi"
            fake_msi.write_bytes(b"karto-windows-msi-installer")
            out_path = tmp_dir / "sbom.spdx.json"

            rc = rel_sbom.main(
                [
                    "sbom",
                    "--version",
                    "v0.6.0",
                    "--commit",
                    "abcdef1234567890",
                    "--repo-root",
                    str(REPO_ROOT),
                    "--artifacts-dir",
                    str(tmp_dir),
                    "--out",
                    str(out_path),
                ]
            )
            self.assertEqual(rc, 0)
            doc = json.loads(out_path.read_text(encoding="utf-8"))
            self.assertEqual(doc["spdxVersion"], "SPDX-2.3")
            self.assertEqual(doc["dataLicense"], "CC0-1.0")
            self.assertEqual(doc["name"], "Karto-0.6.0")

            names = {pkg["name"] for pkg in doc["packages"]}
            self.assertIn("Karto", names)
            for fake in (fake_dmg, fake_exe, fake_msi):
                self.assertIn(fake.name, names)
            self.assertIn("KartoCore", names)
            self.assertIn("KartoApp", names)
            self.assertIn("karto-core", names)
            self.assertIn("tauri", names)

            for fake in (fake_dmg, fake_exe, fake_msi):
                artifact_pkg = next(pkg for pkg in doc["packages"] if pkg["name"] == fake.name)
                self.assertEqual(
                    artifact_pkg["checksums"][0]["checksumValue"],
                    rel_sbom.sha256_file(fake),
                )


if __name__ == "__main__":
    unittest.main()
