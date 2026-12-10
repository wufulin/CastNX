#!/usr/bin/env python3
"""Phase I1 unit tests for Karto iOS 26+ Shared Shell, DMMSLTR1 trailer, and framework manifest."""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ENGINE = ROOT / "engine"
IOS_SHELL = ROOT / "ios-shell"


class TestPhaseIIOSShell(unittest.TestCase):
    def test_ios_shell_template_and_script_brand_isolation_and_cpu_target(self) -> None:
        yml = (IOS_SHELL / "project-shell.yml").read_text(encoding="utf-8")
        sh = (IOS_SHELL / "build_shell.sh").read_text(encoding="utf-8")
        self.assertIn('iOS: "26.0"', yml)
        self.assertIn("-mcpu=apple-m1", yml)
        self.assertNotIn("-mcpu=apple-a18", yml)
        self.assertIn("STRIP_BITCODE_FROM_COPIED_FILES: NO", yml)
        self.assertIn("PRODUCT_NAME: Karto", yml)
        self.assertIn("app.karto.shell", sh)
        self.assertNotIn("org.nxnative", yml)
        self.assertNotIn("org.nxnative", sh)
        # Verify bash syntax of build_shell.sh
        res = subprocess.run(["bash", "-n", str(IOS_SHELL / "build_shell.sh")], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_framework_project_uses_m1_cpu_and_dylib_header_macro(self) -> None:
        if not (ENGINE / "dm/ios/tools/gen_manifest.py").is_file():
            self.skipTest("engine/ not synced")
        yml = (ENGINE / "dm/ios/project-framework.yml").read_text(encoding="utf-8")
        self.assertIn('iOS: "26.0"', yml)
        self.assertIn("-mcpu=apple-m1", yml)
        self.assertIn("-D_mh_execute_header=_mh_dylib_header", yml)
        self.assertNotIn("-mcpu=apple-a18", yml)

    def test_gen_manifest_emits_karto_fh_schema(self) -> None:
        if not (ENGINE / "dm/ios/tools/gen_manifest.py").is_file():
            self.skipTest("engine/ not synced")
        script = ENGINE / "dm/ios/tools/gen_manifest.py"
        with tempfile.TemporaryDirectory() as td:
            out = Path(td) / "game.manifest.json"
            res = subprocess.run(
                [
                    sys.executable,
                    "-B",
                    str(script),
                    str(out),
                    "--game",
                    "0100A3501946E000",
                    "--name",
                    "OCTOPATH TRAVELER II",
                    "--display-version",
                    "1.1.1",
                    "--package-version",
                    "v131072",
                    "--modules",
                    "main subsdk0 sdk",
                    "--chain",
                    "b-testchain",
                    "--romfs-marker",
                    "Majesty/Content/Paks/Majesty-Switch.pak",
                    "--framework-name",
                    "DmGame0100A3501946E000",
                    "--loader",
                    "FH",
                    "--built-by",
                    "Karto",
                ],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            data = json.loads(out.read_text(encoding="utf-8"))
            self.assertEqual(data["schema"], 1)
            self.assertEqual(data["title_id"], "0100A3501946E000")
            self.assertEqual(data["loader"], "FH")
            self.assertEqual(data["framework"], "DmGame0100A3501946E000.framework")
            self.assertEqual(data["framework_executable"], "DmGame0100A3501946E000")
            self.assertEqual(data["image_marker"], "dmgame_image_marker")
            self.assertEqual(data["built_by"], "Karto")

    def test_dmmsltr1_trailer_append_replace_and_identity_invariance(self) -> None:
        if not (ENGINE / "dm/ios/tools/gen_manifest.py").is_file():
            self.skipTest("engine/ not synced")
        romfs_tool = ENGINE / "dm/tools/romfs_image.py"
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            romfs_src = root / "romfs_src"
            (romfs_src / "data").mkdir(parents=True)
            (romfs_src / "data/hello.txt").write_text("karto romfs payload\n", encoding="utf-8")

            msl_src = root / "b-kartotest"
            msl_src.mkdir()
            (msl_src / "0000.metallib").write_bytes(b"MTLB" + b"\x00" * 128)
            (msl_src / "inputs.tsv").write_text("game\t0100A3501946E000\n", encoding="utf-8")

            img = root / "romfs.img"
            pack = subprocess.run(
                [sys.executable, "-I", str(romfs_tool), str(romfs_src), str(img)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(pack.returncode, 0, pack.stderr)

            id_before = subprocess.run(
                [sys.executable, "-I", str(romfs_tool), "--identity", str(img), "0100A3501946E000", "1.0.0", "v0"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(id_before.returncode, 0, id_before.stderr)

            append = subprocess.run(
                [
                    sys.executable, "-I", str(romfs_tool),
                    "--replace-msl", "--gfx-api", "nvn", "--chain", "b-kartotest",
                    str(img), str(msl_src),
                ],
                capture_output=True,
                text=True,
            )
            self.assertEqual(append.returncode, 0, append.stderr)

            id_after = subprocess.run(
                [sys.executable, "-I", str(romfs_tool), "--identity", str(img), "0100A3501946E000", "1.0.0", "v0"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(id_after.returncode, 0, id_after.stderr)
            self.assertEqual(id_before.stdout.strip(), id_after.stdout.strip())

            inspect = subprocess.run(
                [sys.executable, "-I", str(romfs_tool), "--inspect-msl", str(img)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(inspect.returncode, 0, inspect.stderr)
            info = json.loads(inspect.stdout)
            self.assertTrue(info["has_trailer"])
            self.assertEqual(info["gfx_api"], "nvn")
            self.assertEqual(info["chain"], "b-kartotest")


if __name__ == "__main__":
    unittest.main()
