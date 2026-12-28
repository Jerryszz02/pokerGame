import unittest
from unittest.mock import patch
from copy import deepcopy
from precision import alpha, directions, estimate, sample_size, gate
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

    def test_registered_conditions(self):
        def grid(names,score):
            return [{k:[score]*30 for k in names} for _ in range(2)]
        single = [f"{n}p-{d}-{p}" for n in range(2,7) for d in (50,100) for p in "ABCD"]
        table = [f"{d}-{s}" for d in ("medium","hard") for s in ("Rock","Balanced","CallingStation")]
        matrices = dict(single=grid(single,40),table=grid(table,20),m2=grid(single,50),
                        held=grid([k for k in single if k.endswith(("-C","-D"))],40),
                        equal=grid(single,8),duel=grid(["2p-50-duel","2p-100-duel"],3),
                        free=grid(["4p-50-free"],0),night=grid(["4p-50-night"],0))
        counts = {k:30 for k in ("single","table","equal","duel","free","night")}
        checks = dict(illegal=0,leak=0,balance=0,corrupt=0,replay=0,hidden_swaps=10000)
        clocks = {ms:[(ms,False)]*1990+[(ms,True)]*10 for ms in (1200,900)}
        # Exercise gate boundaries independently of the resampling test.
        def stub(parts,round_id):
            m = next(iter(parts[0].values()))[0]
            return dict(mean=m,lower=-.02 if m==0 else m-1,batches=[m,m],nondegenerate=True)
        with patch("precision.estimate",side_effect=stub):
            def assess(data=matrices):
                return gate(data,2,checks,clocks,counts)["passed"]
            self.assertTrue(assess())
            checks["hidden_swaps"]=9999
            self.assertFalse(assess())
            checks["hidden_swaps"]=10000
            clocks[900][0]=(50,True)
            self.assertFalse(assess())
            clocks[900][0]=(50,False)
            bad=deepcopy(matrices)
            bad["m2"][0][single[0]].append(4)
            with self.assertRaises(ValueError):
                assess(bad)
            bad=deepcopy(matrices)
            for b in bad["equal"]:
                b["missing"]=b.pop(single[0])
            with self.assertRaises(ValueError):
                assess(bad)
            bad=deepcopy(matrices)
            bad["held"][1]["2p-50-C"][0]=41
            with self.assertRaises(ValueError):
                assess(bad)
            bad=deepcopy(matrices)
            bad["table"]=grid(table,19.99)
            self.assertFalse(assess(bad))
            counts["table"]=31
            with self.assertRaises(ValueError):
                assess()

    def test_match_units(self):
        matches = {b:{"4p-50-night":[-1,0,1]*10} for b in (0,1)}
        result = estimate(list(matches.values()),2)
        self.assertEqual(result["mean"],0)
        self.assertLess(result["lower"],-.03)


if __name__ == "__main__":
    unittest.main()
