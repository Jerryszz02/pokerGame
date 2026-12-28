"""Equal development grids for approximate responses, followed by new deals."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import statistics as st

from batch import run
from report import read, interval

STYLES = ("TightAggressive","LooseAggressive","CallingStation","Rock","Balanced")
GRID = [(opponent,style) for opponent in ("legacy_medium","legacy_hard") for style in STYLES]


def grid(root,name,arms,settings,n,deadline):
    jobs = [dict(split=name,pool=pool,style=style,arms=arms,controls=["hard","master_v2"],count=n)
            for pool,style in settings]
    new = ["policy" in arm for arm in arms.values()]
    if any(new) and not all(new):
        raise ValueError("Use a consistent candidate interface")
    entry = "paired_trace" if all(new) else "compare"
    run(root/name,dict(entry=entry,jobs=jobs),deadline,2)
    rows,elapsed = read(root/name)
    groups = defaultdict(list)
    for row in rows:
        _,_,_,pool,style,_ = row["stream"].split("/")
        groups[pool,style].append(row["scores"])
    result = {}
    for key,group in groups.items():
        result["/".join(key)] = {arm:interval([r[arm] for r in group]) for arm in group[0]}
        result["/".join(key)]["paired"] = {arm:interval([r[arm]-r["hard"] for r in group]) for arm in arms}
    return {"seconds":elapsed,"cells":result}


def assess(root,name,arms,n,deadline):
    search = grid(root,name+"-fit",arms,GRID,n,deadline)
    worst = {k:min(search["cells"],key=lambda cell:search["cells"][cell][k][0])
             for k in ["hard","master_v2",*arms]}
    frozen = sorted(set(worst.values()))
    lock = root/(name+"-opponents.json")
    plan = {"selection":worst,"frozen":frozen,"groups_per_arm":2*n,"arms":arms}
    if lock.exists() and json.loads(lock.read_text()) != plan:
        raise ValueError("Frozen grid changed")
    lock.write_text(json.dumps(plan,indent=2)+"\n")
    review = grid(root,name+"-cross",arms,[k.split("/") for k in frozen],2*n,deadline)
    minimum = {k:min(v[k][0] for v in review["cells"].values()) for k in worst}
    (root/(name+"-report.json")).write_text(json.dumps(dict(search=search,review=review,
             worst=worst,minimum=minimum),indent=2)+"\n")
    print(minimum)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("name")
    p.add_argument("--arms",type=json.loads,required=True)
    p.add_argument("--count",type=int,required=True)
    p.add_argument("--deadline",type=float,required=True)
    a = p.parse_args()
    assess(a.root.resolve(),a.name,a.arms,a.count,a.deadline)
