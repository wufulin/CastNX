#!/usr/bin/env python3
"""Phase P2.1 golden tests: JDK-free & Android build-tools-free APK packaging (DEX template + mkapk/apksign)."""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools"
ENGINE = ROOT / "engine"

sys.path.insert(0, str(TOOLS))
import brand_config as BC  # noqa: E402
import build_dex_template as DEX_TPL  # noqa: E402
import spike_profile as SP  # noqa: E402


class TestJdkFreeApkPackaging(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        if not (ENGINE / "dm/android/tools/build_apk.py").is_file():
            raise unittest.SkipTest("engine/ is not synced; run `python3 tools/engine.py sync`")

    def test_dex_template_matches_patched_java_sources(self) -> None:
        rc = DEX_TPL.check_template(ENGINE / "dm/android/java", require_engine=True)
        self.assertEqual(rc, 0)

    def test_jdk_free_and_build_tools_free_standalone_apk_pack(self) -> None:
        """Pack a CastNX standalone game APK with PATH stripped of JDK/SDK and no --sdk argument."""
        tid = "0100A3501946E000"
        no_jdk_env = {
            "PATH": (os.environ.get("SYSTEMROOT", r"C:\Windows") + r"\System32") if os.name == "nt" else "/usr/bin:/bin",
            "HOME": os.environ.get("HOME", ""),
            "PYTHONDONTWRITEBYTECODE": "1",
        }
        if os.name == "nt":
            for k in ("SYSTEMROOT", "WINDIR", "TEMP", "TMP", "USERPROFILE", "LOCALAPPDATA"):
                if k in os.environ:
                    no_jdk_env[k] = os.environ[k]
        with tempfile.TemporaryDirectory(prefix="castnx-p2-nojdk-") as td:
            d = Path(td)
            so_path = d / f"libdmhost_{tid}.so"
            so_path.write_bytes(b"\x7fELF" + os.urandom(8192))
            hook_path = d / "libadrenotools.so"
            hook_path.write_bytes(b"\x7fELF" + os.urandom(4096))

            gdir = d / "game_dir"
            (gdir / "code").mkdir(parents=True)
            (gdir / "code" / "main.fixups.tsv").write_text("# test\n", encoding="utf-8")
            (gdir / "game.json").write_text(json.dumps({"title_id": tid, "name": "OCTOPATH TRAVELER II"}), encoding="utf-8")
            with zipfile.ZipFile(gdir / "spv.zip", "w", zipfile.ZIP_DEFLATED, compresslevel=1) as zf:
                zf.writestr("0000.spv", b"\x03\x02\x23\x07" * 256)

            romfs = d / "RomFS.img"
            romfs.write_bytes(b"DMROMFS1" + os.urandom(16384))
            icon = ROOT / "tools/dex_template/default_icon.png"

            for ks_name in ("castnx-user.p12", "castnx-user.json"):
                ks = d / ks_name
                out_apk = d / f"out-{ks_name}.apk"
                res = subprocess.run(
                    [
                        sys.executable, "-B",
                        str(ENGINE / "dm/android/tools/build_apk.py"),
                        "--game-app", tid,
                        "--so", str(so_path),
                        "--lib", str(hook_path),
                        "--game-dir", str(gdir),
                        "--romfs", str(romfs),
                        "--icon", str(icon),
                        "--keystore", str(ks),
                        "-o", str(out_apk),
                        "--label", "歧路旅人 2",
                        "--version-name", "0.2.0",
                    ],
                    env=no_jdk_env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(res.returncode, 0, f"JDK-free build_apk failed for {ks_name}:\n{res.stdout}\n{res.stderr}")
                self.assertIn("mkapk/apksign v2", res.stdout)
                self.assertTrue(out_apk.is_file())
                self.assertTrue(ks.is_file())

                # 1) 16 KiB ZIP_STORED .so alignment
                self.assertEqual(SP.verify_apk_alignment(out_apk), 0)

                # 2) Stored requirements for Android 11+ resources.arsc, spv.zip, and RomFS.img
                with zipfile.ZipFile(out_apk, "r") as zf:
                    for name in ("resources.arsc", "assets/game/spv.zip", "assets/game/RomFS.img"):
                        self.assertEqual(zf.getinfo(name).compress_type, zipfile.ZIP_STORED)
                    self.assertIn("classes.dex", zf.namelist())
                    self.assertIn("AndroidManifest.xml", zf.namelist())

                # 3) External verification via Google apksigner / aapt2 / zipalign when installed
                sdk = Path("/opt/homebrew/share/android-commandlinetools")
                bt = sdk / "build-tools/36.0.0"
                jdk_bin = Path("/opt/homebrew/opt/openjdk@21/bin")
                if (bt / "apksigner").is_file() and (jdk_bin / "java").is_file():
                    v_env = dict(os.environ)
                    v_env["JAVA_HOME"] = "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home"
                    v_env["PATH"] = f"{jdk_bin}:{v_env.get('PATH', '')}"
                    ver = subprocess.run(
                        [str(bt / "apksigner"), "verify", "--verbose", "--print-certs", str(out_apk)],
                        env=v_env,
                        capture_output=True,
                        text=True,
                        check=False,
                    )
                    self.assertEqual(ver.returncode, 0, ver.stdout + ver.stderr)
                    self.assertIn("Verified using v2 scheme (APK Signature Scheme v2): true", ver.stdout)
                    self.assertIn("CN=CastNX User", ver.stdout)
                if (bt / "aapt2").is_file():
                    badging = subprocess.run(
                        [str(bt / "aapt2"), "dump", "badging", str(out_apk)],
                        capture_output=True,
                        text=True,
                        check=False,
                    )
                    self.assertEqual(badging.returncode, 0, badging.stderr)
                    self.assertIn(f"package: name='{BC.android_game_package(tid)}'", badging.stdout)
                    self.assertIn("application-label:'歧路旅人 2'", badging.stdout)
                    self.assertIn("GameStart", badging.stdout)
                if (bt / "zipalign").is_file():
                    za = subprocess.run(
                        [str(bt / "zipalign"), "-c", "-P", "16", "-v", "4", str(out_apk)],
                        capture_output=True,
                        text=True,
                        check=False,
                    )
                    self.assertEqual(za.returncode, 0, za.stdout + za.stderr)

    def test_two_games_packaged_without_jdk_have_distinct_castnx_packages(self) -> None:
        no_jdk_env = {
            "PATH": (os.environ.get("SYSTEMROOT", r"C:\Windows") + r"\System32") if os.name == "nt" else "/usr/bin:/bin",
            "HOME": os.environ.get("HOME", ""),
        }
        if os.name == "nt":
            for k in ("SYSTEMROOT", "WINDIR", "TEMP", "TMP", "USERPROFILE", "LOCALAPPDATA"):
                if k in os.environ:
                    no_jdk_env[k] = os.environ[k]
        tids = ("0100A3501946E000", "0100ABF008968000")
        with tempfile.TemporaryDirectory(prefix="castnx-p2-dual-") as td:
            d = Path(td)
            ks = d / "shared.p12"
            apks = []
            for tid in tids:
                so = d / f"libdmhost_{tid}.so"
                so.write_bytes(b"\x7fELF" + os.urandom(4096))
                gdir = d / f"g_{tid}"
                gdir.mkdir()
                (gdir / "game.json").write_text(json.dumps({"title_id": tid}), encoding="utf-8")
                out = d / f"{tid}.apk"
                res = subprocess.run(
                    [
                        sys.executable, "-B",
                        str(ENGINE / "dm/android/tools/build_apk.py"),
                        "--game-app", tid,
                        "--so", str(so),
                        "--game-dir", str(gdir),
                        "--keystore", str(ks),
                        "-o", str(out),
                        "--label", f"Game {tid}",
                    ],
                    env=no_jdk_env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
                apks.append((tid, out))
            bt = Path("/opt/homebrew/share/android-commandlinetools/build-tools/36.0.0")
            if (bt / "aapt2").is_file():
                pkgs = set()
                for tid, out in apks:
                    r = subprocess.run([str(bt / "aapt2"), "dump", "badging", str(out)], capture_output=True, text=True, check=True)
                    expected = BC.android_game_package(tid)
                    self.assertIn(f"package: name='{expected}'", r.stdout)
                    pkgs.add(expected)
                self.assertEqual(len(pkgs), 2)


if __name__ == "__main__":
    unittest.main()
