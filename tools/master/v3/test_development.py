import unittest
import numpy as np
from diagnose_pairs import describe
from public_study import summarize as audit
from report import policy_value
from series import design, summarize as grid_summary, verify_groups
from synthesis import compare
from transitions import summarize as switches
from challenge_dev import summarize as counters
from review_dev import paired as development_grid
from review_matches import STYLES_FIVE, summarize as match_review
from review_recheck import targets as recheck_targets
from replay_grid import differences
from case_models import select_pair, summarize as model_summary
from seed_audit import align, describe as seed_report
from select_dev import screen, rank, investigation
from impact import account
from opening_review import branch, explain, partitions, reference_effects


class Development(unittest.TestCase):
    def test_model_contrasts_keep_the_reference_choice(self):
        actions = [{"action_type":k,"amount":0} for k in ("fold","call","all_in")]
        row = {"moves":actions, "actions":{"mixed":1},
               "reference":[dict(bias=b,best=i) for b,i in zip([-.09,0,.09],[2,0,1])]}
        case = {"original":actions[1],"289":{"actions":[dict(actions[2],count=57)]}}
        self.assertEqual(select_pair(row,case),[actions[1],actions[0]])
        row["reference"][0]["best"] = 1
        self.assertEqual(select_pair(row,case),[actions[2],actions[1]])
        points = [dict(tag="a",street="flop",comparison=actions[:2],source="original")]
        rows = [dict(i=i,tag="a",available=True,gaps=dict(selected=0,neutral=1,full=4,reference=3))
                for i in range(2)]
        labels = model_summary(points,rows,2)["a"]["shifts"]
        self.assertEqual(labels["full-minus-neutral"],[3,3,3])
        self.assertEqual(labels["reference-minus-full"],[-1,-1,-1])
        with self.assertRaises(ValueError):
            model_summary(points,rows[:1],2)

    def test_replay_ignores_elapsed_time_only(self):
        original = dict(stream="dev-s/2/50/medium/Rock/0", table=False, trace={"hard":[[0,[]],[0,[]]]},
                        scores={"hard":0}, us={"hard":[121]}, fallback={"hard":0})
        replay = dict(original, scores={"hard":0,"r2":10}, us={"hard":[62],"r2":[44]})
        self.assertEqual(differences([original],[replay]),[])
        replay["trace"] = {"hard":[[0,["check"]],[0,[]]]}
        replay["us"]["hard"].append(50)
        self.assertEqual(differences([original],[replay])[0][2], ["trace","decision_count"])
        with self.assertRaises(ValueError):
            differences([original],[replay,replay])

    def test_rechecks_keep_failed_cells_and_locked_controls(self):
        neutral = [0,-2,2]
        losses = [-3,-4,-2]
        single = {"4/50/medium/all":neutral,"5/100/master/all":neutral}
        grids = {k:{"paired":{"hard":{"cells":v}}} for k,v in
                 [("table",{"4/50/legacy_medium/Rock":neutral}),("single",single),
                  ("equal",{"2/100/medium/all":losses})]}
        grids["single"]["paired"]["master_v2"] = {"cells":{"5/100/master/all":losses}}
        matches = {"stress/200":{"paired":neutral},"night/50":{"paired":losses},"duel/50":{"paired":neutral}}
        cells, extra = recheck_targets(grids,matches)
        self.assertEqual(set(cells),{("table","4/50/legacy_medium/Rock"),("single","4/50/medium/all"),
                         ("single","5/100/master/all"),("profile","4/50/legacy_hard/Balanced"),
                         ("equal","2/100/medium/all"),("equal","6/50/legacy_medium/all")})
        self.assertEqual(extra,["night/50","stress/200"])

    def test_independent_draws_preserve_point_weights(self):
        moves = [dict(action_type="fold", amount=0), dict(action_type="call", amount=0)]
        points = [dict(tag=k, moves=moves, mixtures={}, actions={"mixed":1},
                       reference=[dict(best=0,values=[0,-v]) for v in (1,2,3)]) for k in ("a","b")]
        rows = [dict(tag=f"replay/{p}/{i}",fallback=False,worlds=72,amount=0,
                     action="fold" if p=="a" else "call") for i,p in enumerate("abababa")]
        choices = align(points,rows,"replay")
        out = seed_report(points,choices,3)
        self.assertEqual(out["independent_loss"][0],1)
        self.assertEqual(out["changed_action_type"][0],.5)
        self.assertEqual(out["stable_costly"],["b"])
        rows[-1]["fallback"]=True
        with self.assertRaises(ValueError):
            align(points,rows,"replay")
        with self.assertRaises(ValueError):
            seed_report(points,choices,4)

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

    def test_keep_legal_fallback(self):
        rows = [dict(stream=f"{name}/4/50/medium/Rock/0",table=False,
                   scores={"m":-12,"hard":3},us={"m":[1050000],"hard":[1]},
                   fallback={"m":1,"hard":0}) for name in ("a","b")]
        grid=grid_summary(rows,["m"],["hard"],"m")["single"]["arms"]["m"]
        self.assertEqual(grid["fallback"],2)
        self.assertEqual(grid["ms"][-1],1050)
        self.assertEqual(grid["delta"]["hard"]["overall"][0],-15)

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

    def test_payoff_partition(self):
        x=[0,"flop","check",0,0,60,1000,2,False]
        y=[0,"flop","raise",25,0,60,1000,2,True]
        rows=[dict(stream=f"dev-x-a/2/50/medium/Rock/{i}",table=False,
                   trace={"a":[[v,[x]],[0,[]]],"b":[[0,[y]],[0,[]]]},
                   scores={"a":v*2.5,"b":0}) for i,v in enumerate((1000,-400,20))]
        result=account(rows,"a","b")["breakdown"]
        self.assertEqual(result["swing/buy_in"]["hands"],1)
        self.assertEqual(result["swing/20_to_buy_in"]["hands"],1)
        self.assertAlmostEqual(sum(v["variance_share"] for k,v in result.items()
                                  if k.startswith("swing/")),1,places=5)
        self.assertEqual(result["action/flop/raise>check"],result["all"])
        rows[0]["scores"]["a"]=0
        with self.assertRaises(ValueError):
            account(rows,"a","b")

    def test_opening_gate_and_control_replies(self):
        first = [1,"preflop","raise",60,20,30,1000,2,True]
        fold = [0,"preflop","fold",0,40,80,980,2,False]
        raise_to = [0,"preflop","raise",160,40,80,980,2,True]
        end = [1,"preflop","fold",0,120,240,940,2,False]
        self.assertEqual(branch([],fold),"unraised")
        self.assertEqual(branch([first],fold),"facing_raise")
        for amount, stack in ((120,1000),(40,40),(40,30)):
            short = fold.copy()
            short[4], short[6] = amount, stack
            self.assertEqual(branch([first],short),"search")
        self.assertEqual(branch([first],[0,"turn"]),"postflop")
        call = [1,"preflop","call",120,120,240,940,2,False]
        for tail, value in (([end],"all_folded"),([call],"called"),([first,call],"raised_again")):
            self.assertEqual(partitions([first],fold,raise_to,tail)["response"],value)
        with self.assertRaises(ValueError):
            partitions([first],fold,raise_to,[])
        # One public divergence per two rotations. All unaltered hands count too.
        rows = []
        for pool in ("legacy_medium","legacy_hard","medium","master"):
            for i in range(2):
                x = [-20,[first,fold]]
                y = [60,[first,raise_to,end]] if i else x
                rows.append(dict(stream=f"dev/2/50/{pool}/Rock/{i}",table=False,
                                 trace={"candidate":[x,[0,[]]],"master_v2":[y,[0,[]]]},
                                 scores={"candidate":-50,"master_v2":y[0]*2.5}))
        result = explain(rows,["master_v2"])["original"]["master_v2"]
        self.assertEqual(result["hands"],8)
        for key in ("all","branch/facing_raise","facing/raise>fold","response/all_folded"):
            self.assertEqual(result["breakdown"][key]["mean"],-100)
            self.assertEqual(result["breakdown"][key]["hands"],2)
        for invalid in (rows[:-1], rows + rows):
            with self.assertRaises(ValueError):
                explain(invalid,["master_v2"])

    def test_opening_reference_keeps_the_mixed_strategy(self):
        line = [["raise",70,"unused"]]
        points = [dict(tag=name,line=line,index=i) for name,i in (("before",0),("after",1),("extra",1))]
        rows = [dict(tag=p["tag"],street="preflop",stress=p["tag"]=="extra",
                     actions={"mixed":0,"master_v2":1},moves=[{"action_type":a} for a in ("fold","raise")],
                     mixtures={"mixed":[[0,.25],[1,.75]]},
                     reference=[dict(bias=b,values=[0,v]) for b,v in ((.09,-4),(0,2),(-.09,8))])
                for p in points]
        data = reference_effects(rows,points)
        self.assertEqual(data["all"]["points"],1)
        self.assertEqual(data["raise>fold"]["sampled_actions"]["tight"],[-8])
        self.assertEqual(data["raise>fold"]["action_probabilities"]["average"],[-.5])
        self.assertEqual(data["call>fold"]["points"],0)
        with self.assertRaises(ValueError):
            reference_effects(rows[:-1],points)

    def test_search_promotion(self):
        def result(gains, loss=.89, worst=-5, table=1, ms=90):
            return screen(gains,dict(arm=loss,r2=1),dict(arm=worst,hard=-5),
                          dict(single=1,table=table),ms)
        trials={"a":result([4,100]),"b":result([5,9]),"c":result([5,6],ms=81),
                "weak":result([12,0]),"high":result([10,15],loss=.91),
                "minimum":result([7,9],worst=-5.01),"zero":result([11,15],table=0)}
        self.assertEqual(rank(trials),["c","b","a"])
        self.assertEqual(rank({"failed":trials["minimum"]}),[])
        self.assertEqual(investigation(trials),"c")
        failed={"one":trials["minimum"],"two":result([15,90],worst=-7,table=-5)}
        self.assertFalse(rank(failed))
        self.assertEqual(investigation(failed),"one")

    def test_balanced_review(self):
        rows=[dict(stream=f"dev-x-{batch}/4/50/{pool}/{style}/{i}",table=True,
                   scores={"candidate":10+(i%2),"hard":3})
              for pool in ("legacy_medium","legacy_hard")
              for style in ("Balanced","Rock","CallingStation")
              for batch in ("a","b") for i in range(30)]
        stats=development_grid(rows,"table","hard")
        self.assertEqual(stats["positive_cells"],6)
        self.assertEqual(stats["mean"],7.5)
        self.assertTrue(7<stats["lower"]<7.5)
        with self.assertRaises(ValueError):
            development_grid(rows,"single","hard")
        with self.assertRaises((AssertionError, ValueError)):
            development_grid(rows[:-1],"table","hard")

    def test_paired_match_review(self):
        jobs, rows = [], []
        for kind, depth, seats, count in (("duel",50,2,60),("duel",100,2,60),
                                            ("night",50,4,5),("free",50,4,5)):
            duel = kind == "duel"
            pool = "hard" if duel else "legacy_medium"
            jobs.append(dict(kind=kind, split="dev-"+kind, mode="reset" if duel else kind,
                             n=seats, bb=depth, count=count, pool=pool))
            for i in range(count):
                style = "default" if duel else STYLES_FIVE[i % 5]
                scores = {"candidate":depth+i%2} if duel else {"candidate":.5,"hard":.25}
                hands = [1,1] if duel else [9,10,10,10]
                rows.append(dict(kind=kind, stream=f"dev-{kind}/{seats}/{depth}/{pool}/{style}/{i}",
                                 scores=scores, hands={a:list(hands) for a in scores},
                                 early={a:[int(n==9) for n in hands] for a in scores},
                                 us={a:[42] for a in scores}, fallback={a:0 for a in scores}))
        data = match_review(rows, jobs, 30)
        self.assertEqual(data["direct"]["batches"],[75.5,75.5])
        night = data["cells"]["night/50"]
        self.assertEqual(night["paired"],[.25,.25,.25])
        self.assertEqual(night["candidate"]["wins"],10)
        self.assertEqual(night["candidate"]["by_hand"],{9:5})
        self.assertEqual(night["candidate"]["appearances"],20)
        for incomplete in (rows[:-1],rows[:-1]+rows[:1]):
            with self.assertRaises(ValueError):
                match_review(incomplete,jobs,30)
        rows[-1]["hands"]["candidate"].pop()
        with self.assertRaises(ValueError):
            match_review(rows,jobs,30)

    def test_frozen_opponents(self):
        settings = [("legacy_hard","Rock")]
        scores = {"hard":4,"master_v2":0,"mixed":6}
        rows = [dict(stream=f"test/4/50/legacy_hard/Rock/{i}",scores=scores,
                     fallback={k:0 for k in scores}) for i in range(2)]
        def check(sample):
            return counters(sample,["mixed"],settings,2)
        self.assertEqual(check(rows)["legacy_hard/Rock"]["paired"]["mixed"],[2,2,2])
        for bad in (rows[:1],rows+rows[:1]):
            with self.assertRaises(ValueError):
                check(bad)
        rows[0]["fallback"]["hard"]=1
        with self.assertRaises(ValueError):
            check(rows)

    def test_paired_switch_histories(self):
        rows=[dict(index=0,pool=p,before=f,after=t,scores={
                  "hard":[[1]*20,[3]*20],"m":[[5]*10+[9]*3+[4]*7,[5]*20]})
              for p in ("legacy_medium","legacy_hard")
              for f,t in (("Rock","LooseAggressive"),("LooseAggressive","Rock"))]
        result=switches(rows,["hard","m"],1)
        self.assertEqual(result["all/first_three"]["m-vs-C4"],[8,8,8])
        self.assertEqual(result["all/later"]["m-history"],[-1,-1,-1])
        with self.assertRaises(ValueError):
            switches(rows+rows[:1],["hard","m"],1)
        rows[0]["scores"]["m"][1].pop()
        with self.assertRaises(ValueError):
            switches(rows,["hard","m"],1)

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
