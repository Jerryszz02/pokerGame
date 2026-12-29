"""Select only from complete, named development checks. No formal inference."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import statistics as st

from challenge_dev import GRID
from report import policy_value, read
from synthesis import load
from review_dev import KNOWN, STYLES


def bank_losses(folder, arm, settings):
    rows, _ = read(folder)
    job = json.loads((folder/"manifest.json").read_text())["spec"]["jobs"][0]
    if {"policy":"development",**job["arms"][arm]} != settings:
        raise ValueError("Decision bank policy changed")
    high = [r for r in rows if r["high"]]
    if len(high)<1000 or len({r["tag"] for r in rows})!=len(rows):
        raise ValueError("Need the complete high-cost comparison")
    def loss(k):
        return st.mean(st.mean(ref["values"][ref["best"]]-policy_value(r,ref,k)
                               for ref in r["reference"]) for r in high)
    return dict(arm=loss(arm),r2=loss("r2"),points=len(high))


def screen(gains, high, worst, vs_c4, cost):
    return dict(gains=gains,loss=high,minimum=worst,vs_c4=vs_c4,p95_ms=cost,
                gates=dict(increment=min(gains)>0,high=high["arm"]<=.9*high["r2"],
                           worst=worst["arm"]>=worst["hard"],
                           single=vs_c4["single"]>0,table=vs_c4["table"]>0))


def rank(scores):
    eligible = [a for a,s in scores.items() if all(s["gates"].values())]
    eligible.sort(key=lambda a:(-min(scores[a]["gains"]),scores[a]["p95_ms"],a))
    return eligible


def investigation(scores):
    # A failed experiment remains a failure. Use the best observed tradeoff
    # to choose one isolated replay for fresh, non-promotional diagnostics.
    return min(scores,key=lambda a:(-sum(scores[a]["gates"].values()),
               -min(scores[a]["gains"]),scores[a]["p95_ms"],a))


def assess(folder, opponents, banks):
    rows, summary = load(folder)
    lock = json.loads((folder/"manifest.json").read_text())
    jobs = lock["spec"]["jobs"]
    plan = json.loads((opponents.parent/(opponents.name+"-opponents.json")).read_text())
    arms = jobs[0]["arms"]
    if any(j["ms"]!=900 or j["arms"]!=arms or j["controls"]!=["hard","r2"] for j in jobs):
        raise ValueError("Expected the same equal-time arms in every cell")
    if any(len({j["count"] for j in jobs if j["table"]==mode})!=1 for mode in (False,True)):
        raise ValueError("Selection requires equal cell weights")
    if lock.get("runtime",{}).get("fixed_only"):
        raise ValueError("Original evaluator required")
    if set(arms)!=set(banks) or set(plan["frozen"])!={"/".join(k) for k in GRID}:
        raise ValueError("Missing high-cost audit or frozen style")
    cross = opponents.parent/(opponents.name+"-cross")
    review,_ = read(cross)
    checks = json.loads((cross/"manifest.json").read_text())["spec"]["jobs"]
    if any(j["arms"]!=plan["arms"] or j["count"]!=plan["groups_per_arm"] for j in checks):
        raise ValueError("Cross-test changed")
    scores = {}
    for arm,settings in arms.items():
        if plan["arms"].get(arm)!=settings:
            raise ValueError("Cross-test policy changed")
        adv = defaultdict(list)
        effects = defaultdict(list)
        times = []
        cells = defaultdict(set)
        for row in rows:
            label,n,bb,pool,style,_ = row["stream"].split("/")
            is_table = row["table"]
            key = (int(n),int(bb),pool,style if is_table else "all")
            cells[is_table,label[-1]].add(key)
            score = row["scores"][arm]
            effects["table" if is_table else "single"].append(score-row["scores"]["hard"])
            if not is_table:
                adv[label[-1]].append(score-row["scores"]["r2"])
                times.extend(row["us"][arm])
        for label in ("a","b"):
            if (cells[False,label]!={(n,b,p,"all") for n in range(2,7) for b in (50,100) for p in KNOWN}
                    or cells[True,label]!={(4,50,p,s) for p in KNOWN[:2] for s in STYLES}):
                raise ValueError("Incomplete paired selection")
        minimum = {}
        for name in (arm,"hard"):
            by_style = defaultdict(list)
            for row in review:
                _,_,_,pool,style,_=row["stream"].split("/")
                by_style[pool+"/"+style].append(row["scores"][name])
            if sorted(by_style)!=plan["frozen"] or any(len(g)!=plan["groups_per_arm"] for g in by_style.values()):
                raise ValueError("Missing frozen challenge")
            minimum["arm" if name==arm else name]=min(map(st.mean,by_style.values()))
        costs = sorted(times)
        scores[arm]=screen([st.mean(adv[b]) for b in ("a","b")],
                           bank_losses(banks[arm],arm,settings),minimum,
                           {k:st.mean(v) for k,v in effects.items()},costs[(95*len(costs)-1)//100]/1000)
    eligible = rank(scores)
    return dict(scope="development",inputs=summary,arms=arms,comparisons=scores,
                eligible=eligible,selected=eligible[0] if eligible else None,
                diagnostic_replay=investigation(scores))


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("opponents",type=Path)
    p.add_argument("--banks",type=json.loads,required=True,help="Arm to measurement directory")
    a=p.parse_args()
    result=assess(a.folder,a.opponents,{k:Path(v) for k,v in a.banks.items()})
    (a.folder/"selection.json").write_text(json.dumps(result,indent=2)+"\n")
    print(result["eligible"])
