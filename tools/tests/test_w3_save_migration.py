"""Phase W3 end-to-end tests for cross-platform & cross-engine save migration."""

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
CARGO_MANIFEST = REPO_ROOT / "windows" / "Cargo.toml"


class TestPhaseW3SaveMigration(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        if not shutil.which("cargo"):
            raise unittest.SkipTest("cargo not available")
        subprocess.run(
            ["cargo", "build", "--manifest-path", str(CARGO_MANIFEST), "-p", "castnx-core-cli"],
            check=True,
            capture_output=True,
            text=True,
        )
        exe = "castnx-core-cli.exe" if os.name == "nt" else "castnx-core-cli"
        cls.cli = REPO_ROOT / "windows" / "target" / "debug" / exe

    def _run_cli(self, env: dict[str, str], *args: str) -> dict:
        proc = subprocess.run(
            [str(self.cli), *args],
            env=env,
            check=True,
            capture_output=True,
            text=True,
        )
        return json.loads(proc.stdout)

    def test_droidplay_portable_zip_export_preview_and_restore_roundtrip(self) -> None:
        tid = "0100ABF008968000"
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp) / "CastNX-Data"
            env = {**os.environ, "CASTNX_DATA_DIR": str(data_dir)}

            # Seed droidplay-x64 (DM_SAVE) account + device save + stale save.work
            dm_acct = data_dir / "saves" / tid / "save"
            dm_dev = data_dir / "saves" / tid / "save_device"
            dm_work = data_dir / "saves" / tid / "save.work"
            dm_acct.mkdir(parents=True)
            dm_dev.mkdir(parents=True)
            dm_work.mkdir(parents=True)
            payload_v1 = b"CastNX-PokemonSword-v1-mac-save" * 64
            dev_payload = b"device-save-payload"
            (dm_acct / "main").write_bytes(payload_v1)
            (dm_dev / "device.dat").write_bytes(dev_payload)
            (dm_work / "stale.tmp").write_bytes(b"uncommitted")

            # 1. Inspect local overview
            ov = self._run_cli(env, "save-inspect", tid)
            self.assertEqual(ov["droidplaySlot"]["fileCount"], 2)

            # 2. Export portable ZIP & verify Android/Mac standard saves/<TID>/ layout
            export_zip = Path(tmp) / "portable-v1.zip"
            exp = self._run_cli(env, "save-export", tid, "droidplay", str(export_zip), "Pokemon Sword")
            self.assertEqual(exp["exportedFiles"], 2)
            with zipfile.ZipFile(export_zip) as zf:
                names = set(zf.namelist())
                self.assertIn(f"saves/{tid}/main", names)
                self.assertIn(f"saves/{tid}_device/device.dat", names)
                self.assertIn("README.txt", names)

            # 3. Preview portable ZIP
            prev = self._run_cli(env, "save-preview", tid, str(export_zip))
            self.assertTrue(prev["titleIdMatchesTarget"])
            self.assertTrue(prev["hasDeviceSave"])
            self.assertEqual(prev["saveFileCount"], 2)

            # 4. Overwrite local save & restore portable ZIP with automatic pre-restore backup
            payload_v2 = b"CastNX-PokemonSword-v2-win-updated" * 64
            (dm_acct / "main").write_bytes(payload_v2)
            res = self._run_cli(env, "save-restore", tid, "droidplay", str(export_zip), "Pokemon Sword")
            self.assertIsNotNone(res["preRestoreBackupPath"])
            self.assertTrue(Path(res["preRestoreBackupPath"]).is_file())
            self.assertEqual(hashlib.sha256((dm_acct / "main").read_bytes()).hexdigest(), hashlib.sha256(payload_v1).hexdigest())
            self.assertEqual((dm_dev / "device.dat").read_bytes(), dev_payload)
            self.assertFalse(dm_work.exists(), "Stale save.work/ must be removed on restore")


if __name__ == "__main__":
    unittest.main()
