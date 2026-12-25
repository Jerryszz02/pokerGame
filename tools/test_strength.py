"""Run with GODOT set after import to include the engine integration tests."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from strength import ROOT, fingerprint, fixed_trace, options, plan, read, reuse_control, run_worker, check
from strength_series import Timing, alpha, compare, passes, sample_size
from strength_round import parts, setup, TIERS
from strength_report import audit_hand, bootstrap, score


class Scoring(unittest.TestCase):
    def test_pairing_and_equal_table_weights(self):
        # Huge common shocks disappear for paired differences. Six seats
        # must not get three times the weight of heads-up.
        values = {"2p-a": [(1001, 1000), (-999, -1000)], "6p-a": [(3, 0), (6, 3)]}
        result = bootstrap(values, 4, 1000)
        self.assertEqual(result["overall"][2]["95"], [2, 2])
        self.assertEqual(result["HU"][2]["98.75"], [1, 1])
        self.assertEqual(result["multi"][2]["mean"], 3)
        self.assertNotIn("95", bootstrap({"2p-a": [(1, 2)]}, 1, 10)["overall"][2])

    def test_candidate_tables_are_frozen(self):
        with tempfile.TemporaryDirectory() as tmp, patch("strength.ROOT", Path(tmp)):
            root = Path(tmp)
            for name in ("tools/strength.py", "tools/strength_report.py", "project.godot",
                         "scripts/ai/master/strategy.gd"):
                path = root / name
                path.parent.mkdir(exist_ok=True, parents=True)
                path.touch()
            with patch.object(sys, "argv", ["strength", "--hero", "master", "--out", "unused"]):
                with self.assertRaisesRegex(ValueError, "tests/fixtures/master"):
                    plan(options())
                table = root / "tests/fixtures/master/2p-100bb.bin"
                table.parent.mkdir(parents=True)
                table.write_bytes(b"before")
                plan(options())
                frozen = fingerprint()
                table.write_bytes(b"after")
                self.assertNotEqual(frozen, fingerprint())

    def test_design(self):
        def matrix(kind):
            return plan(options(["--out", "unused", "--matrix", kind, "--groups", "30"]))
        individual = matrix("individual")[1]
        table = matrix("table")[1]
        self.assertEqual((len(individual), len(table)), (720, 90))
        self.assertEqual(sum(2 * j["seats"] for j in individual + table) * 8, 51840)
        self.assertEqual({j["focal_style"] for j in table}, {"Balanced", "Rock", "CallingStation"})
        self.assertTrue(all(j["style"] == "default" and j["stack"] == 1000 for j in table))
        self.assertEqual(alpha(1), .003125)
        self.assertLess(alpha(2), alpha(1))
        self.assertGreater(sample_size({"a": [-500, 500]}, 1, 5), 30)
        with self.assertRaises(ValueError):
            plan(options(["--out", "unused", "--workers", "2", "--clock", "legacy_simple=1"]))
        fake = dict(nondegenerate=True, mean=10, lower=0, batches=[1, 1],
                    sections={f"s{i}": {"mean": 1} for i in range(3)})
        self.assertFalse(passes(fake, True))
        fake["lower"] = .01
        self.assertTrue(passes(fake, True))
        fake["batches"][1] = 0
        self.assertFalse(passes(fake, True))

    def test_schedule_and_clocks(self):
        counts = {k: 30 for k in ("individual", "table", "equal", "stress", "match", "duel")}
        spec = dict(round=2, seeds=[17, 23], counts={k: counts for k in TIERS[1:]})
        jobs = list(parts(spec))
        self.assertEqual(len(jobs), 48)
        job = next(x for x in jobs if x[0] == "equal" and x[2] == "master")
        args = setup(spec, job, Path("unused"))
        self.assertEqual(args.clock, ["master=900", "hell=900"])
        self.assertEqual(args.workers, 1)
        timing = Timing()
        timing.times["medium"] = [300] * 1999
        self.assertFalse(timing.results({"medium": 300})["medium"]["passed"])
        timing.times["medium"].append(301)
        timing.reasons["medium"]["check_fold"] = 10
        self.assertTrue(timing.results({"medium": 300})["medium"]["passed"])
        timing.reasons["medium"]["check_fold"] = 11
        self.assertFalse(timing.results({"medium": 300})["medium"]["passed"])

    def test_sessions_have_one_vote_each(self):
        games = [{"hands": [1], "outcome": "win"}, {"hands": [1] * 10, "outcome": "tie"}]
        self.assertEqual(score(games, 10, "night"), 50)
        self.assertEqual(score(games, 10, "match"), 50)

    def test_short_blind_and_split(self):
        hand = dict(start=[100, 4], end=[100, 4], blinds=[0, 1], actions=[],
                    refunds=[dict(player_index=0, amount=1)],
                    pots=[dict(amount=8, eligible=[0, 1], winner_indices=[0, 1],
                               payouts=[dict(player_index=i, amount=4) for i in (0, 1)])])
        audit_hand(hand, dict(sb=5, bb=10))
        hand["refunds"][0]["player_index"] = 1
        with self.assertRaises(ValueError):
            audit_hand(hand, dict(sb=5, bb=10))

    def test_matrix_and_partition(self):
        def make(*extra):
            with patch.object(sys, "argv", ["strength", "--out", "unused", "--seats", "2,4,6",
                                           "--stacks", "10,50,100,200", "--seed", "17", *extra]):
                return plan(options())[1]
        jobs = make()
        self.assertEqual(sum(j["seats"] for j in jobs), 240)
        self.assertEqual(jobs, make("--hero", "legacy_hell", "--workers", "2"))
        with self.assertRaises(ValueError):
            make("--split", "blind")
        locked = make("--split", "blind", "--batch", "test-only", "--lock-only")
        self.assertFalse({j["deal"] for j in jobs} & {j["deal"] for j in locked})
        with self.assertRaises(ValueError):
            make("--mode", "night")


@unittest.skipUnless(os.getenv("GODOT"), "requires imported Godot project")
class Runner(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name)

    def cli(self, path, *args, ok=True):
        result = subprocess.run([sys.executable, ROOT / "tools/strength.py", "--out", path, *args],
                                capture_output=True, text=True, timeout=90)
        self.assertEqual(result.returncode == 0, ok, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def test_parallel_replay_and_repair(self):
        one, two = self.out / "one", self.out / "two"
        args = ("--seats", "2,3,4,5,6", "--hero", "caller", "--pool", "caller",
                "--control", "weak", "--groups", "3", "--stacks", "10")
        self.cli(one, *args)
        self.cli(two, *args, "--workers", "2", "--estimate-from", str(one))
        for path in one.glob("g*.json"):
            self.assertEqual(fixed_trace(read(path)), fixed_trace(read(two / path.name)))
        expected = read(one / "summary.json")["estimates"]
        self.assertEqual(expected["HU"][2]["95"], [75, 75])
        self.assertEqual(expected["overall"][0]["mean"], 0)
        self.assertGreater(expected["overall"][2]["95"][0], 0)
        (two / "g0000000.json").unlink()
        (two / "g0000001.json").write_text("{")
        shutil.copy(two / "g0000002.json", two / "g0000003.json")
        shutil.copy(two / "g0000002.json", two / "extra.json")
        self.assertIn("Running 3 pending", self.cli(two, "--resume"))
        self.assertEqual(read(two / "summary.json")["estimates"], expected)
        self.assertIn("PASS replay", self.cli(two, "--replay", "g0000000"))
        self.assertNotIn("pending", self.cli(two, "--resume"))
        manifest = read(two / "manifest.json")
        manifest["config"]["samples"] = 1
        (two / "manifest.json").write_text(json.dumps(manifest))
        self.assertIn("Changed manifest", self.cli(two, "--resume", ok=False))

    def test_null_batches(self):
        for seed in ("18", "19"):
            path = self.out / seed
            self.cli(path, "--hero", "legacy_simple", "--control", "legacy_simple", "--seed", seed,
                     "--pool", "legacy_simple", "--seats", "2,4,6", "--groups", "4")
            report = read(path / "summary.json")
            for estimates in report["estimates"].values():
                self.assertEqual(estimates[2]["95"], [0, 0])
                self.assertAlmostEqual(estimates[0]["mean"], 0)
            for file in path.glob("g*.json"):
                a, b = read(file)["arms"]
                self.assertEqual(fixed_trace(a), fixed_trace(b))

    def test_table_sign_and_clocks(self):
        args = ("--swap-table", "--pool", "caller", "--seats", "4", "--groups", "3")
        for i, (a, b) in enumerate([("caller", "weak"), ("weak", "caller"), ("caller", "caller")]):
            path = self.out / str(i)
            self.cli(path, *args, "--hero", a, "--control", b, "--clock", "caller=300")
            group = read(path / "g0000000.json")
            self.assertEqual(group["arms"][0][0]["ids"], ["caller"] + [a] * 3)
            score_delta = read(path / "summary.json")["estimates"]["overall"][2]["mean"]
            self.assertEqual(score_delta, [112.5, -112.5, 0][i])
        self.assertEqual(compare(self.out / "1", self.out / "1", 1)["mean"], 0)
        self.assertEqual(read(self.out / "0/manifest.json")["jobs"], read(self.out / "1/manifest.json")["jobs"])

    def test_reuse_preserves_the_entire_trace(self):
        paths = [self.out / str(i) for i in range(3)]
        args = ("--pool", "pressure", "--seats", "4", "--groups", "2")
        self.cli(paths[0], "--hero", "weak", "--control", "legacy_simple", *args)
        self.cli(paths[1], "--hero", "caller", "--control", "weak", "--no-reuse", *args)
        self.cli(paths[2], "--hero", "caller", "--control", "weak", *args)
        baseline = read(paths[1] / "g0000000.json")
        self.assertEqual(fixed_trace(baseline), fixed_trace(read(paths[2] / "g0000000.json")))
        m = read(paths[2] / "manifest.json")
        a = options(["--out", str(self.out)])
        a.control_source = reuse_control(paths[0], m)
        run_worker(a, m["config"], m["jobs"], 0, 30000)
        result = check(self.out / "g0000000.json", m["jobs"][0], m["config"])
        self.assertEqual(fixed_trace(baseline), fixed_trace(result))
        m["jobs"][0]["deal"] = "123"
        with self.assertRaises(ValueError):
            reuse_control(paths[0], m)

    def test_fallback_and_night(self):
        self.cli(self.out, "--mode", "night", "--groups", "1", "--time-ms", "0")
        data = read(self.out / "g0000000.json")
        for games in data["arms"]:
            for game in games:
                self.assertEqual(len(game["hands"]), 10)
                self.assertEqual(game["ids"][1:], ["legacy_hard"] * 3)
                self.assertEqual(game["hands"][0]["start"], [1000] * 4)
        counts = read(self.out / "summary.json")["metrics"]["0/all"]["counts"]
        self.assertGreater(counts["fallback"], 0)
        self.assertEqual(counts["fallback"], counts["decisions"])

    def test_continuous_match(self):
        self.cli(self.out, "--mode", "match", "--groups", "2", "--hero", "weak",
                 "--control", "pressure", "--pool", "pressure", "--stacks", "10")
        summary = read(self.out / "summary.json")
        self.assertEqual(sum(summary["metrics"]["0/all"]["busts_by_hand"].values()), 4)
        self.assertGreater(summary["metrics"]["0/all"]["counts"]["hands"], 4)


if __name__ == "__main__":
    unittest.main()
