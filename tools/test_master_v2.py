"""Protocol checks independent of the game engine and NumPy."""
import argparse
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).parent / "master/v2"))
from challenge import CORE, ROSTER, design, matrix_plan
from series import SEEDS, SHARDS, target


class Protocol(unittest.TestCase):
    def test_training_counts(self):
        self.assertEqual(len(SHARDS), 20)
        self.assertEqual(sum(target(*s) for s in SHARDS) * 64 * len(SEEDS), 5013504)

    def test_blind_groups(self):
        args = argparse.Namespace(pilot=False, samples=13)
        streams = set()
        groups = {}
        for trial in design(False):
            for batch in (0, 1):
                part = matrix_plan(args, trial, batch, 401911 + batch)
                config = part["config"]
                name = trial[0]
                if name in ("individual", "table"):
                    self.assertEqual(config["arms"], ROSTER)
                    self.assertEqual(config["budgets"]["hard"], [32, 4])
                    groups[name] = groups.get(name, 0) + sum(2*j["seats"] for j in part["jobs"])
                if config["timed"]:
                    self.assertEqual(part["workers"], 1)
                    self.assertEqual(config["arms"], CORE)
                    self.assertIn(config["clocks"]["hard"], (600, 900))
                for job in part["jobs"]:
                    self.assertTrue(job["stream"].startswith("blind/"))
                    self.assertNotIn(job["stream"], streams)
                    streams.add(job["stream"])
        self.assertEqual(groups, dict(individual=11520, table=1440))
