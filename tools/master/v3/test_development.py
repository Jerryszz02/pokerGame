import unittest
import numpy as np
from diagnose_pairs import describe
from public_study import summarize as audit
from report import policy_value
from series import design, verify_groups
from synthesis import compare


class Development(unittest.TestCase):
    def test_distribution_round_trip(self):
        row = {"actions":{"m":0},"mixtures":{"m":[[0.0,.25],[1.0,.75]]}}
        ref = {"values":[-1,3]}
        self.assertEqual(policy_value(row,ref,"m"),2)
        for bad in ([[.5,1]],[[1.0,-.01],[0,1.01]],[[2,1]],[[0,.5]]):
            row["mixtures"]["m"]=bad
            with self.assertRaises(ValueError):
                policy_value(row,ref,"m")

    def test_complete_rotations(self):
        jobs=design("demo",{"m":{}},["hard"],"default",1,0,-1,["medium"])
        rows=[]
        for j in jobs:
            stream=j["split"]+"/4/50/medium/Rock/0"
            rows.append(dict(stream=stream,table=False,scores=dict(hard=0,m=10),
                fallback=dict(m=0,hard=0),us=dict(m=[],hard=[]),
                trace={"m":[[2,[]]]*4,"hard":[[0,[]]]*4}))
        verify_groups(rows,jobs)
        data=compare(rows,"m","hard",np.random.default_rng(1),32)
        self.assertEqual(data["groups"],2)
        self.assertEqual(data["ci95"],[10,10])
        for sample in (rows[:-1],rows+rows[:1]):
            with self.assertRaises(ValueError):
                verify_groups(sample,jobs)
        rows[0]["trace"]["m"].pop()
        with self.assertRaises(ValueError):
            verify_groups(rows,jobs)

    def test_first_difference_reconciles_only_once(self):
        a=[0,"flop","raise",25,0,50,200,2,True]
        b=[0,"flop","check",0,0,50,200,2,False]
        hand={"stream":"s","table":False,"scores":{"m":50,"b":0},
              "trace":{"m":[[20,[a,b]],[0,[]]],"b":[[0,[b,a]],[0,[]]]}}
        data=describe([hand],"m","b")
        self.assertEqual(data["changed"],1)
        self.assertEqual(data["moves"],{"flop/check>raise":[1,50]})
        hand["table"]=True
        with self.assertRaises(ValueError):
            describe([hand],"m","b")

    def test_clustered_response_ratios(self):
        row=[10,"turn",1,[.5,.4,.6],[.4,.3,.5],[.3,.2,.4]]
        records=[dict(switch=True,scores=[row]*n) for n in (2,5)]
        data=audit(records)
        self.assertEqual(data["overall"]["actions"],7)
        self.assertEqual(data["first_three_after_switch"]["tables"],2)
        self.assertEqual(data["overall"]["response"]["hand_vs_none"],[20,20,20])
        self.assertEqual(data["switch"]["response"]["table_vs_hand"],[25,25,25])


if __name__=="__main__":
    unittest.main()
