"""Cross-platform tests for CastNX Phase W0/W1: token codegen parity, Rust stamp-key parity,
offline Windows UI integrity, and W0 RTX 4060 benchmark harness."""
from __future__ import annotations

import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT / "tools"))

import engine as ENGINE  # noqa: E402
import w0_benchmark as W0  # noqa: E402


class PhaseW0W1Tests(unittest.TestCase):
    def test_gen_tokens_swift_rust_css_zero_drift(self) -> None:
        res = subprocess.run(
            [sys.executable, "-B", str(ROOT / "tools" / "gen_tokens.py"), "--check"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, msg=res.stderr or res.stdout)
        self.assertTrue((ROOT / "windows" / "ui" / "tokens.css").is_file())
        self.assertTrue((ROOT / "windows" / "crates" / "castnx-core" / "src" / "design_tokens.rs").is_file())

    def test_windows_ui_assets_and_offline_integrity(self) -> None:
        ui_dir = ROOT / "windows" / "ui"
        self.assertTrue((ui_dir / "index.html").is_file())
        self.assertTrue((ui_dir / "tokens.css").is_file())
        self.assertTrue((ui_dir / "assets" / "Manrope-Variable.ttf").is_file())
        self.assertTrue((ui_dir / "assets" / "CastNXLogo.png").is_file())
        for path in ui_dir.rglob("*"):
            if path.is_file() and path.suffix in {".html", ".css", ".js"}:
                text = path.read_text(encoding="utf-8")
                self.assertNotIn("http://", text, msg=f"External URL in {path}")
                self.assertNotIn("https://", text, msg=f"External URL in {path}")

    def test_rust_core_stamp_key_matches_python_engine(self) -> None:
        if not shutil.which("cargo"):
            self.skipTest("cargo not installed on runner")
        res = subprocess.run(
            [
                "cargo",
                "run",
                "--quiet",
                "--manifest-path",
                str(ROOT / "windows" / "Cargo.toml"),
                "-p",
                "castnx-core-cli",
                "--",
                "stamp-key",
                str(ROOT),
            ],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, msg=res.stderr)
        self.assertEqual(res.stdout.strip(), ENGINE.stamp_key(ROOT))

    def test_w0_vulkan_and_kirikae_parsers(self) -> None:
        vk_sample = """
Devices:
========
GPU0:
        apiVersion         = 1.4.311
        vendorID           = 0x8086
        deviceType         = PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU
        deviceName         = Intel(R) Iris(R) Xe Graphics
        driverInfo         = 101.6790
GPU1:
        apiVersion         = 1.3.278
        vendorID           = 0x10de
        deviceType         = PHYSICAL_DEVICE_TYPE_DISCRETE_GPU
        deviceName         = NVIDIA GeForce RTX 4060 Laptop GPU
        driverInfo         = 555.97
"""
        parsed = W0.parse_vulkaninfo_summary(vk_sample)
        self.assertIsNotNone(parsed)
        assert parsed is not None
        self.assertEqual(parsed["device_name"], "NVIDIA GeForce RTX 4060 Laptop GPU")
        self.assertEqual(parsed["api_version"], "1.3.278")
        self.assertTrue(parsed["meets_vulkan_1_3"])
        self.assertEqual(len(parsed["all_gpus"]), 2)
        self.assertTrue(W0.is_gnu_coreutils_link_path(r"C:\Program Files\Git\usr\bin\link.exe"))
        self.assertFalse(W0.is_gnu_coreutils_link_path(r"D:\BuildTools\VC\Tools\MSVC\14.41\bin\Hostx64\x64\link.exe"))

        exts = W0.parse_vulkan_extensions("VK_EXT_external_memory_host\nVK_EXT_mesh_shader\n")
        self.assertTrue(exts["VK_EXT_external_memory_host"])
        self.assertTrue(exts["VK_EXT_mesh_shader"])
        self.assertFalse(exts["VK_KHR_dynamic_rendering"])

        stats = W0.parse_kirikae_stats(
            "10.0s: 300 frames, 30.0 fps (54.2 unthrottled), 98.5% native\n"
            "20.0s: 295 frames, 29.5 fps (52.0 unthrottled), 99.1% native\n"
        )
        self.assertEqual(stats["sample_count"], 2)
        self.assertEqual(stats["fps_min"], 29.5)
        self.assertEqual(stats["fps_max"], 30.0)
        self.assertEqual(stats["native_ratio_pct_p50"], 98.8)

        v012_stats = W0.parse_kirikae_stats(
            "kirikae: [  10s] 0 frames (0.0 fps, 0.0 without the limit, longest 0 ms), GPU: 3 submits; 1474560 native calls, 95711232 interpreted\n"
            "kirikae: [  40s] 120 frames (12.0 fps, 18.5 without the limit, longest 90 ms), GPU: 4 submits; 8633344 native calls, 395687936 interpreted\n"
        )
        self.assertEqual(v012_stats["sample_count"], 2)
        self.assertEqual(v012_stats["unthrottled_fps_p50"], 9.25)
        self.assertAlmostEqual(v012_stats["native_ratio_pct_p50"], 1.83, places=2)

    def test_w0_record_and_honest_report_rendering(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            d = Path(td)
            rec_file = d / "totk.json"
            rc = W0.main([
                "record",
                "--engine", "totk-pc-recomp",
                "--title-id", "0100F2C0115B6000",
                "--game-name", "Tears of the Kingdom",
                "--game-version", "1.2.1",
                "--build-seconds", "412.5",
                "--fps-p50", "60.0",
                "--fps-min", "54.2",
                "--status", "playable",
                "--save-layout", "exports\\windows\\TotK\\profile",
                "--out", str(rec_file),
            ])
            self.assertEqual(rc, 0)
            payload = json.loads(rec_file.read_text(encoding="utf-8"))
            self.assertIsNone(payload["peak_disk_gib"])

            md_file = d / "report.md"
            rc2 = W0.main(["render-report", "--in", str(d), "--out", str(md_file)])
            self.assertEqual(rc2, 0)
            md = md_file.read_text(encoding="utf-8")
            self.assertIn("totk-pc-recomp", md)
            self.assertIn("412.5 s", md)
            self.assertIn("60.0 / 54.2 fps", md)
            # Unmeasured fields must remain explicitly "未测", never fabricated
            self.assertIn("未测", md)

    def test_kirikae_friend_plugin_staging_is_idempotent(self) -> None:
        sys.path.insert(0, str(ROOT / "tools" / "kirikae_plugins"))
        import stage_plugin  # noqa: E402

        with tempfile.TemporaryDirectory() as td:
            d = Path(td)
            fake_kirikae = d / "kirikae-0.1.2" / "kirikae.exe"
            services_mod = fake_kirikae.parent / "runtime" / "crates" / "rt" / "src" / "services" / "mod.rs"
            services_mod.parent.mkdir(parents=True)
            fake_kirikae.write_bytes(b"MZ")
            services_mod.write_text(
                "use std::sync::Arc;\npub fn open(name: &str) -> Arc<dyn Service> {\n    unimplemented!()\n}\n",
                encoding="utf-8",
            )
            out_dir = d / "staged"
            stage_plugin.stage_plugin(fake_kirikae, out_dir)
            first_mod = services_mod.read_text(encoding="utf-8")
            self.assertIn("pub fn register(", first_mod)
            self.assertTrue((out_dir / "src" / "lib.rs").is_file())
            cargo = (out_dir / "Cargo.toml").read_text(encoding="utf-8")
            self.assertNotIn("__KIRIKAE_RT_PATH__", cargo)
            self.assertIn("runtime/crates/rt", cargo)
            # Second invocation must remain strictly idempotent
            stage_plugin.stage_plugin(fake_kirikae, out_dir)
            self.assertEqual(services_mod.read_text(encoding="utf-8"), first_mod)

    def test_windows_shared_font_prefers_cjk_and_sets_default_dm_lang(self) -> None:
        win_script = ROOT / "engine" / "scripts" / "build_windows_x64_from_nsp.py"
        and_script = ROOT / "engine" / "scripts" / "build_android_from_nsp.py"
        if not win_script.is_file() or not and_script.is_file():
            self.skipTest("engine/ not synced")

        import importlib.util

        spec = importlib.util.spec_from_file_location("build_windows_x64_from_nsp", win_script)
        assert spec and spec.loader
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)

        cands = list(mod.STANDARD_FONT_CANDIDATES)
        self.assertLess(cands.index(r"C:\Windows\Fonts\msyh.ttc"), cands.index(r"C:\Windows\Fonts\arial.ttf"))
        self.assertLess(cands.index(r"C:\Windows\Fonts\Deng.ttf"), cands.index(r"C:\Windows\Fonts\arial.ttf"))
        self.assertLess(cands.index(r"C:\Windows\Fonts\simhei.ttf"), cands.index(r"C:\Windows\Fonts\arial.ttf"))

        and_src = and_script.read_text(encoding="utf-8")
        self.assertLess(and_src.index(r"C:\Windows\Fonts\msyh.ttc"), and_src.index(r"C:\Windows\Fonts\arial.ttf"))
        self.assertIn("_extract_ttc_face0", and_src)

        self.assertEqual(mod.map_locale_to_dm_lang("zh_CN.UTF-8"), "zh-Hans")
        self.assertEqual(mod.map_locale_to_dm_lang("zh-Hans-CN"), "zh-Hans")
        self.assertEqual(mod.map_locale_to_dm_lang("zh_TW.UTF-8"), "zh-Hant")
        self.assertEqual(mod.map_locale_to_dm_lang("ja_JP.UTF-8"), "ja")
        self.assertEqual(mod.map_locale_to_dm_lang("ko_KR.UTF-8"), "ko")
        self.assertEqual(mod.map_locale_to_dm_lang("C"), "en-US")

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            exe = root / "dmhost_x64_0100ABF008968000.exe"
            exe.write_bytes(b"MZ")
            code = root / "code_in"
            code.mkdir()
            (code / "main.patched.bin").write_bytes(b"\x00")
            out_dir = root / "bundle"
            mod.pack_output(
                out_dir=out_dir,
                exe_path=exe,
                tid="0100ABF008968000",
                game_name="Pokémon Sword",
                code_dir=code,
                romfs_path=None,
                spv_dir=None,
                font_dir=None,
                aoc_dir=None,
                save_dir=root / "save",
                cache_file=root / "cache" / "pipeline.cache",
                portable=True,
                progress_mode="text",
                default_lang="zh-Hans",
            )
            bat = (out_dir / "Launch.bat").read_text(encoding="utf-8")
            self.assertIn('if not defined DM_LANG set "DM_LANG=zh-Hans"', bat)
            manifest = json.loads((out_dir / "castnx-win.json").read_text(encoding="utf-8"))
            self.assertEqual(manifest["defaultLang"], "zh-Hans")


if __name__ == "__main__":
    unittest.main()
