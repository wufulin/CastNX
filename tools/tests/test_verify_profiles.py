"""Unit tests for tools/verify_profiles.py and tools/generate_profiles_index.py."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
TOOLS_DIR = ROOT / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import generate_profiles_index  # noqa: E402
import verify_profiles  # noqa: E402


class TestProfilesIndexPolicy(unittest.TestCase):
    def test_verified_games_reports_exist(self) -> None:
        verified_path = ROOT / "design" / "verified_games.json"
        self.assertTrue(verified_path.is_file(), "design/verified_games.json must exist")
        data = json.loads(verified_path.read_text(encoding="utf-8"))
        platforms = data.get("platforms", {})
        self.assertTrue(platforms, "verified_games.json must have platforms map")
        for plat, games in platforms.items():
            for tid, entry in games.items():
                report = entry.get("report", "")
                self.assertTrue(
                    report.startswith("docs/reviews/"),
                    f"{plat}/{tid}: report must be under docs/reviews/, got {report!r}",
                )
                self.assertTrue(
                    (ROOT / report).is_file(),
                    f"{plat}/{tid}: archived report missing: {report}",
                )

    def test_synthetic_index_never_promotes_unverified_profile_to_playable(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            eng = Path(td) / "engine"
            games = eng / "dm" / "games"
            (games / "0100111122220000").mkdir(parents=True)
            (games / "0100111122220000" / "game.tsv").write_text(
                "name\tSample Switch 1 Game\nprogram_id\t0100111122220000\nfps_target\t60\n",
                encoding="utf-8",
            )
            (games / "0400AAAABBBB0000").mkdir(parents=True)
            (games / "0400AAAABBBB0000" / "game.tsv").write_text(
                "name\tSample Switch 2 Game\nprogram_id\t0400AAAABBBB0000\nfps_target\t30\n",
                encoding="utf-8",
            )
            verified = Path(td) / "verified.json"
            verified.write_text(
                json.dumps(
                    {
                        "schema": 1,
                        "platforms": {
                            "android": {
                                "0100111122220000": {
                                    "device": "Test Device",
                                    "report": "docs/reviews/phase-e0a-regression-report.md",
                                }
                            }
                        },
                    }
                ),
                encoding="utf-8",
            )

            idx = generate_profiles_index.build_index(eng, verified)
            self.assertEqual(idx["summary"]["totalProfiles"], 2)
            self.assertEqual(idx["summary"]["switch1Profiles"], 1)
            self.assertEqual(idx["summary"]["switch2Profiles"], 1)
            self.assertEqual(
                idx["summary"]["verifiedCounts"],
                {"mac": 0, "android": 1, "windows": 0, "ios": 0},
            )

            s1 = idx["profiles"]["0100111122220000"]["platforms"]
            self.assertEqual(s1["android"]["tier"], "verified_playable")
            self.assertEqual(s1["mac"]["tier"], "nxnative_profile")
            self.assertEqual(s1["windows"]["tier"], "profile_unverified")
            self.assertEqual(s1["ios"]["tier"], "profile_unverified")

            s2 = idx["profiles"]["0400AAAABBBB0000"]["platforms"]
            self.assertEqual(s2["mac"]["tier"], "nxnative_profile")
            for p in ("android", "windows", "ios"):
                self.assertEqual(s2[p]["tier"], "profile_unverified")

    def test_committed_profiles_index_integrity(self) -> None:
        index_path = ROOT / "design" / "profiles_index.json"
        self.assertTrue(index_path.is_file(), "design/profiles_index.json must be committed")
        data = json.loads(index_path.read_text(encoding="utf-8"))
        verified_raw = json.loads((ROOT / "design" / "verified_games.json").read_text(encoding="utf-8"))
        verified_plats = verified_raw.get("platforms", {})

        self.assertGreaterEqual(data["summary"]["totalProfiles"], 500)
        self.assertGreaterEqual(data["summary"]["switch2Profiles"], 30)

        # Every verified_playable entry in profiles_index.json MUST match verified_games.json.
        for tid, prof in data["profiles"].items():
            for plat, st in prof["platforms"].items():
                if st["tier"] == "verified_playable":
                    self.assertIn(
                        tid,
                        verified_plats.get(plat, {}),
                        f"{plat}/{tid} marked verified_playable without verified_games.json entry",
                    )
                    self.assertTrue(
                        (ROOT / st["report"]).is_file(),
                        f"{plat}/{tid} verified_playable missing report {st['report']}",
                    )

        # When engine/ is synced locally, profiles_index.json must match it with zero drift.
        engine_dir = ROOT / "engine"
        if (engine_dir / "dm" / "games" / "game.py").is_file():
            rc = generate_profiles_index.main(["--check"])
            self.assertEqual(rc, 0, "design/profiles_index.json drifted from engine/")


class TestVerifyProfiles(unittest.TestCase):
    def test_verify_profiles_on_synced_engine(self) -> None:
        engine_dir = ROOT / "engine"
        if not (engine_dir / "dm" / "games" / "game.py").is_file():
            self.skipTest("engine/ not synced")
        summary = verify_profiles.verify_profiles(engine_dir)
        self.assertEqual(summary["errors"], [], f"profile verification errors: {summary['errors'][:5]}")
        self.assertGreaterEqual(summary["totalProfiles"], 500)
        for t in ("apple", "android", "x64"):
            self.assertEqual(summary["perTargetFailed"][t], 0)
            self.assertEqual(summary["perTargetPassed"][t], summary["totalProfiles"])
            self.assertTrue(summary["rewriterTargetsOk"][t])
        self.assertTrue(summary["x64AdaptersOk"])


if __name__ == "__main__":
    unittest.main()
