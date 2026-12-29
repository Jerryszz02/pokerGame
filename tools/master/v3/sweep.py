"""Development-only comparisons. No adaptive formal scoring or challenge allocation."""
import argparse
from pathlib import Path
import json
from trial import compare

INITIAL = {"anchor":{},"no_review":{"verify":False},"uniform":{"history":"none"},
           "updated":{"history":"hand"},"deep":{"deep":True}}


def evaluate(root,name,arms,deadline,groups):
    late = {"anchor":{},"late":{"deep":True,"late_only":True}}
    if name=="r1":
        compare(root,"hu-late",late,groups,deadline,"late")
    points = compare(root,name+"-loss",arms,3191,deadline,"points")
    single = compare(root,name+"-single",arms,groups,deadline,"single",900)
    summary = {}
    for arm in arms:
        pair = [single[name+"-single-"+k][arm]["vs_hard"] for k in ("a","b")]
        summary[arm] = {"paired":pair,"lower_batch":min(v[0] for v in pair),
                        "ms":single["all"][arm]["ms"],"loss":points["high"][arm]["pooled"]}
    (root/(name+"-summary.json")).write_text(json.dumps(summary,indent=2)+"\n")
    print(summary,flush=True)
    return summary


if __name__=="__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("name")
    p.add_argument("--arms",type=json.loads,default=INITIAL)
    p.add_argument("--groups",type=int,default=12)
    p.add_argument("--deadline",type=float,required=True)
    a = p.parse_args()
    evaluate(a.root.resolve(),a.name,a.arms,a.deadline,a.groups)
