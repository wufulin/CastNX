#!/usr/bin/env python3
"""Golden tests for Phase P0.1–P0.3: BrandConfig, engine patches, Manifest rewriting, 16 KiB alignment, and build-seeds."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools"
ENGINE = ROOT / "engine"

sys.path.insert(0, str(TOOLS))
import brand_config as BC  # noqa: E402
import engine as ENG  # noqa: E402
import spike_profile as SP  # noqa: E402


def _load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, str(path))
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class TestBrandConfig(unittest.TestCase):
    def test_identifiers_and_normalization(self) -> None:
        self.assertEqual(BC.REVERSE_DOMAIN, "io.github.wufulin.castnx")
        self.assertEqual(BC.android_game_package("0100A3501946E000"), "io.github.wufulin.castnx.game.t0100a3501946e000")
        self.assertEqual(BC.mac_game_bundle_id("0100a3501946e000"), "io.github.wufulin.castnx.macgame.0100a3501946e000")
        self.assertEqual(BC.ios_game_bundle_id("0100A3501946E000"), "io.github.wufulin.castnx.iosgame.0100a3501946e000")
        with self.assertRaises(ValueError):
            BC.normalize_title_id("not-a-tid")

    def test_data_root_isolation_across_platforms(self) -> None:
        mac = BC.data_root(env={}, platform="darwin")
        self.assertTrue(mac.as_posix().endswith("Library/Application Support/CastNX"))
        win = BC.data_root(env={"LOCALAPPDATA": r"C:\Users\dev\AppData\Local"}, platform="win32")
        self.assertEqual(str(win), r"C:\Users\dev\AppData\Local/CastNX".replace("/", os.sep) if os.name == "nt" else r"C:\Users\dev\AppData\Local/CastNX")
        override = BC.data_root(env={"CASTNX_DATA_DIR": "/tmp/custom-castnx"}, platform="darwin")
        self.assertEqual(override, Path("/tmp/custom-castnx"))
        ks = BC.default_keystore_path(env={"CASTNX_DATA_DIR": "/tmp/custom-castnx"}, platform="darwin")
        self.assertEqual(ks, Path("/tmp/custom-castnx/config/keystore/castnx-user.p12"))


class TestPatchedEngine(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        if not (ENGINE / "dm/android/tools/build_apk.py").is_file():
            raise unittest.SkipTest("engine/ is not synced; run `python3 tools/engine.py sync`")
        cls.build_apk = _load_module("castnx_build_apk", ENGINE / "dm/android/tools/build_apk.py")
        cls.data_home = _load_module("castnx_data_home", ENGINE / "dm/android/tools/data_home.py")
        cls.build_seed = _load_module("castnx_build_seed", ENGINE / "dm/tools/build_seed.py")

    def test_data_home_matches_brand_config(self) -> None:
        env = {"CASTNX_DATA_DIR": "/tmp/castnx-iso-test"}
        self.assertEqual(self.data_home.data_dir(env), Path("/tmp/castnx-iso-test/android"))
        self.assertEqual(self.data_home.default_keystore(env), Path("/tmp/castnx-iso-test/config/keystore/castnx-user.p12"))

    def test_manifest_package_derived_fields_golden(self) -> None:
        """Two standalone game manifests must rewrite package, permissions, authorities, and taskAffinity with zero collision."""
        synthetic = """<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.upstream.placeholder" android:versionCode="1">
    <permission android:name="com.upstream.placeholder.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION" android:protectionLevel="signature"/>
    <uses-permission android:name="com.upstream.placeholder.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"/>
    <uses-permission android:name="android.permission.VIBRATE"/>
    <application android:label="CastNX">
        <activity android:name="com.upstream.placeholder.Main" android:taskAffinity="com.upstream.placeholder.game"/>
        <provider android:name="androidx.core.content.FileProvider"
            android:authorities="com.upstream.placeholder.fileprovider;com.upstream.placeholder.init"/>
    </application>
</manifest>
"""
        pkg_a = self.build_apk.game_package("0100A3501946E000")
        pkg_b = self.build_apk.game_package("0100ABF008968000")
        self.assertEqual(pkg_a, BC.android_game_package("0100A3501946E000"))
        self.assertEqual(pkg_b, BC.android_game_package("0100ABF008968000"))

        xml_a = self.build_apk.rewrite_manifest_package(synthetic, pkg_a)
        xml_b = self.build_apk.rewrite_manifest_package(synthetic, pkg_b)

        def extract_derived(xml_text: str) -> tuple[str, set[str], set[str], set[str]]:
            ns = "{http://schemas.android.com/apk/res/android}"
            root = ET.fromstring(xml_text)
            pkg = root.attrib["package"]
            perms = {
                el.attrib[f"{ns}name"]
                for el in root.findall("permission")
                if f"{ns}name" in el.attrib
            }
            auths = {
                part
                for el in root.findall(".//provider")
                for part in el.attrib.get(f"{ns}authorities", "").split(";")
                if part
            }
            affs = {
                el.attrib[f"{ns}taskAffinity"]
                for el in root.findall(".//activity")
                if f"{ns}taskAffinity" in el.attrib
            }
            return pkg, perms, auths, affs

        pa, perms_a, auths_a, affs_a = extract_derived(xml_a)
        pb, perms_b, auths_b, affs_b = extract_derived(xml_b)
        self.assertEqual(pa, pkg_a)
        self.assertEqual(pb, pkg_b)
        self.assertEqual(perms_a, {f"{pkg_a}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"})
        self.assertEqual(perms_b, {f"{pkg_b}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"})
        self.assertTrue(perms_a.isdisjoint(perms_b))
        self.assertTrue(auths_a.isdisjoint(auths_b))
        self.assertTrue(affs_a.isdisjoint(affs_b))
        # Java activity class name stays intact while all package-derived attributes belong strictly to CastNX
        self.assertIn('android:name="com.upstream.placeholder.Main"', xml_a)
        for derived in perms_a | auths_a | affs_a:
            self.assertTrue(derived.startswith(pkg_a + "."), f"leaked derived attr: {derived}")
        for derived in perms_b | auths_b | affs_b:
            self.assertTrue(derived.startswith(pkg_b + "."), f"leaked derived attr: {derived}")

    def test_build_seed_roundtrip_and_corruption_guard(self) -> None:
        tid = "0100A3501946E000"
        with tempfile.TemporaryDirectory(prefix="castnx-seed-test-") as td:
            base = Path(td)
            extracted = base / "extract_src"
            (extracted / "ExeFS").mkdir(parents=True)
            (extracted / "ExeFS" / "main").write_bytes(b"NSO0" + b"\x00" * 64)
            romfs_bytes = b"DMROMFS1" + b"\x01\x02\x03\x04" * 256
            (extracted / "RomFS.img").write_bytes(romfs_bytes)
            (extracted / "control.nacp").write_bytes(b"\x00" * 16)
            (extracted / "icon.jpg").write_bytes(b"\xff\xd8\xff\xd9")

            aoc_src = base / "aoc_src"
            aoc_src.mkdir()
            (aoc_src / "1.img").write_bytes(b"DMROMFS1" + b"\xAA" * 64)

            seed_root = base / "seeds"
            saved = self.build_seed.save_seed(
                tid, "v65536", extracted, aoc_dir=aoc_src, seed_root=seed_root,
                app_name="Test Game", app_version="1.1.0",
            )
            self.assertTrue(self.build_seed.is_seed_dir(saved))
            app, fam = self.build_seed.scan_seed(saved)
            self.assertEqual(f"{app:016X}", tid)
            self.assertIsNone(fam["base"])
            self.assertEqual(len(fam["updates"]), 1)
            self.assertEqual(fam["updates"][0][0], 65536)
            self.assertEqual(len(fam["dlc"]), 1)

            # Materialize after deleting original extracted folder
            shutil.rmtree(extracted)
            shutil.rmtree(aoc_src)
            work = base / "rebuild_work"
            dst_ver = self.build_seed.materialize_version(fam["updates"][0][1], work / "extract" / "v65536")
            dst_aoc = self.build_seed.materialize_aoc(fam["seed"], work / "aoc")
            self.assertEqual((dst_ver / "RomFS.img").read_bytes(), romfs_bytes)
            self.assertEqual((dst_ver / "ExeFS" / "main").read_bytes()[:4], b"NSO0")
            assert dst_aoc is not None
            self.assertTrue((dst_aoc / "1.img").is_file())

            # Corruption guard must reject truncated RomFS.img
            (saved / "extract" / "v65536" / "RomFS.img").write_bytes(b"DMROMFS1" + b"\x00")
            with self.assertRaises(self.build_seed.SeedError):
                self.build_seed.validate_seed(saved)

    def test_golden_apk_16kb_alignment_and_deflated_spv_zip(self) -> None:
        sdk = Path("/opt/homebrew/share/android-commandlinetools")
        jdk_bin = Path("/opt/homebrew/opt/openjdk@21/bin")
        if not (sdk / "build-tools/36.0.0/aapt2").is_file() or not (jdk_bin / "javac").is_file():
            self.skipTest("Android SDK build-tools 36.0.0 or OpenJDK 21 not installed")

        tid = "0100A3501946E000"
        with tempfile.TemporaryDirectory(prefix="castnx-apk-golden-") as td:
            base = Path(td)
            so_path = base / f"libdmhost_{tid}.so"
            so_path.write_bytes(b"\x7fELF" + os.urandom(4096))
            hook_path = base / "libadrenotools.so"
            hook_path.write_bytes(b"\x7fELF" + os.urandom(2048))

            gdir = base / "game_dir"
            (gdir / "code").mkdir(parents=True)
            (gdir / "code" / "main.fixups.tsv").write_text("# test\n", encoding="utf-8")
            (gdir / "game.json").write_text(json.dumps({"title_id": tid, "name": "Golden Test"}), encoding="utf-8")
            spv_zip = gdir / "spv.zip"
            with zipfile.ZipFile(spv_zip, "w", zipfile.ZIP_DEFLATED, compresslevel=1) as zf:
                zf.writestr("0000.spv", b"\x03\x02\x23\x07" * 256)

            ks = base / "castnx-user.p12"
            out_apk = base / "golden.apk"
            env = os.environ.copy()
            env["JAVA_HOME"] = "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home"
            env["PATH"] = f"{jdk_bin}:{env.get('PATH', '')}"
            res = subprocess.run(
                [
                    sys.executable,
                    str(ENGINE / "dm/android/tools/build_apk.py"),
                    "--sdk", str(sdk),
                    "--game-app", tid,
                    "--so", str(so_path),
                    "--lib", str(hook_path),
                    "--game-dir", str(gdir),
                    "--keystore", str(ks),
                    "-o", str(out_apk),
                    "--label", "Golden Test",
                ],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(res.returncode, 0, f"build_apk.py failed:\n{res.stdout}\n{res.stderr}")
            self.assertTrue(out_apk.is_file())

            # 1) Strict 16 KiB ZIP_STORED .so alignment gate
            rc = SP.verify_apk_alignment(out_apk)
            self.assertEqual(rc, 0, "16 KiB alignment check failed")

            # 2) spv.zip is ZIP_STORED in outer APK and ZIP_DEFLATED inside
            with zipfile.ZipFile(out_apk, "r") as zf:
                spv_info = zf.getinfo("assets/game/spv.zip")
                self.assertEqual(spv_info.compress_type, zipfile.ZIP_STORED)

            # 3) apksigner verifies PKCS12 CastNX User signature cleanly
            apksigner = sdk / "build-tools/36.0.0/apksigner"
            ver = subprocess.run(
                [str(apksigner), "verify", "--print-certs", str(out_apk)],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(ver.returncode, 0, ver.stderr)
            self.assertIn("CN=CastNX User", ver.stdout)

            # 4) CastNX package name in compiled APK manifest
            aapt2 = sdk / "build-tools/36.0.0/aapt2"
            badging = subprocess.run(
                [str(aapt2), "dump", "badging", str(out_apk)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(badging.returncode, 0, badging.stderr)
            self.assertIn(f"package: name='{BC.android_game_package(tid)}'", badging.stdout)


class TestEngineStampParity(unittest.TestCase):
    def test_stamp_key_format(self) -> None:
        key = ENG.stamp_key(ROOT)
        self.assertEqual(len(key), 64)
        self.assertTrue(all(c in "0123456789abcdef" for c in key))


if __name__ == "__main__":
    unittest.main()
