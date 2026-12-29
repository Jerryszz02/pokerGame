"""Versioned development loops. Two fixed-work workers, then a single timed worker."""
import argparse
import json
from pathlib import Path
from trial import compare
from report import read, interval
from diagnostics import describe


def review(root,number,arms,groups,tables,deadline,baseline):
    name = f"r{number}"
    points = compare(root,name+"-loss",arms,3191,deadline,"points")
    single = compare(root,name+"-single",arms,groups,deadline,"single",900)
    table = compare(root,name+"-table",arms,tables,deadline,"table")
    report = {}
    for arm,config in arms.items():
        slot = {"settings":config,
                "high":points["high"][arm]["pooled"],"natural":points["natural"][arm]["pooled"],
                "timing":single["all"][arm]["ms"],"n":single["all"][arm]["n"],
                "fallback":single["all"][arm]["fallback"],
                "diagnostics":describe(root/(name+"-loss"),arm,"hard")}
        for key,stats in [("single",single),("table",table)]:
            slot[key] = {"vs_c4":stats["all"][arm]["vs_hard"],
                         "batches":[stats[f"{name}-{key}-{b}"][arm]["vs_hard"] for b in ("a","b")]}
            if arm!=baseline:
                slot[key]["paired"] = stats["all"][arm]["vs_"+baseline]
                slot[key]["increment"] = [stats[f"{name}-{key}-{b}"][arm]["vs_"+baseline][0] for b in ("a","b")]
        slot["lower_batch"] = min(v[0] for v in slot["single"]["batches"])
        report[arm] = slot
        print(arm,slot["high"],slot["single"],slot["table"],flush=True)
    (root/(name+"-review.json")).write_text(json.dumps(report,indent=2)+"\n")


if __name__=="__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("number",type=int,choices=range(2,7))
    p.add_argument("--arms",type=json.loads,required=True)
    p.add_argument("--base",required=True)
    p.add_argument("--groups",type=int,default=15)
    p.add_argument("--tables",type=int,default=3)
    p.add_argument("--deadline",type=float,required=True)
    args = p.parse_args()
    review(args.root.resolve(),args.number,args.arms,args.groups,args.tables,args.deadline,args.base)
