import unittest
from precision import alpha, directions, estimate, sample_size
from report import interval
from confirm_dev import summarize


class Paired(unittest.TestCase):
    def test_known(self):
        self.assertAlmostEqual(alpha(2),.05/48)
        self.assertEqual(sample_size({"a":[10,10]},2,20),30)
        self.assertEqual(interval([4]*10),[4,4,4])

    def test_two_batches(self):
        matrices = {0:{"4p-50-A":[0,2]*15},1:{"4p-50-A":[2,4]*15}}
        result = estimate(list(matrices.values()),2)
        self.assertEqual(result["batches"],[1,3])
        self.assertEqual(result["mean"],2)
        self.assertLess(result["lower"],result["ci95"][0])
        bad = {0:{"4p-50-A":[1]*30},1:{"4p-50-A":[1]*29}}
        with self.assertRaises((ValueError,AssertionError)):
            estimate(list(bad.values()),2)

    def test_family_and_table_directions(self):
        one = {f"{n}p-{bb}-{p}":[10] for n in range(2,7) for bb in (50,100) for p in "ABCD"}
        full = {f"{d}-{s}":[10] for d in ("medium","hard") for s in ("Rock","Balanced","CallingStation")}
        self.assertTrue(directions([one,one],[full,full]))
        bad = {k:([-1] if k.endswith("C") else v) for k,v in one.items()}
        self.assertFalse(directions([bad,bad],[full,full]))
        few = {k:([-1] if i%2 else v) for i,(k,v) in enumerate(full.items())}
        self.assertFalse(directions([one,one],[few,few]))
        with self.assertRaises(ValueError):
            directions([one,one],[{},{}])

    def test_paired_development_cells(self):
        rows = [dict(stream=f"{b}/4/50/medium/Rock/{i}",scores=dict(candidate=i,hard=0),
                     us=dict(candidate=[100],hard=[10]),fallback=dict(candidate=0,hard=0))
                for b in ("a","b") for i in (1,3)]
        stats = summarize(rows)["hard"]
        self.assertEqual(stats["mean"],2)
        self.assertEqual(stats["cells"]["4/50/medium/all"]["ci95"],interval([1,3,1,3])[1:])
        with self.assertRaises(ValueError):
            summarize(rows+[rows[0]])
        rows[-1]["stream"] = "b/4/50/medium/Rock/1"
        with self.assertRaises(ValueError):
            summarize(rows)

    def test_match_units(self):
        matches = {b:{"4p-50-night":[-1,0,1]*10} for b in (0,1)}
        result = estimate(list(matches.values()),2)
        self.assertEqual(result["mean"],0)
        self.assertLess(result["lower"],-.03)


if __name__ == "__main__":
    unittest.main()
