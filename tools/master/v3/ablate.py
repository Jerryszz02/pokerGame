"""Gate table use on paired development evidence. Never choose a seed on a blind score."""
import argparse
from pathlib import Path
import json
import statistics as st

from trial import compare
from report import read, loss
from learn import SEEDS


def ablate(root, name, count, base, deadline):
    learn = root/"learn"
    curves = json.loads((learn/"curves.json").read_text())
    summary = {}
    for method in ("path","external"):
        def gap(level):
            return st.median(r["gap"] for r in curves["kuhn"]
                             if r["level"]==level and r["external"]==(method=="external"))
        initial,final = gap(1),gap(16)
        summary[method] = dict(start=initial,end=final,eligible=final<=initial*.7 or final<.004)
    # One fixed order, one paired deal stream for all seeds and both samplers.
    settings = {"prior":dict(base,search=False), "search":base}
    for method in ("path","external"):
        for seed in SEEDS:
            for level in (1,4,16):
                key = f"{method}-{seed}-{level}"
                path = str(learn/"holdem"/(key+".bin"))
                settings[key] = dict(base,search=False,table=path)
    fits = compare(root,name+"-base",settings,count,deadline)
    arms = {"search":base}
    for method in ("path","external"):
        by_level = {}
        for level in (1,4,16):
            keys = [f"{method}-{seed}-{level}" for seed in SEEDS]
            by_level[level] = [fits["all"][k]["vs_prior"][0] for k in keys]
        # Prefer the lower-cost checkpoint on a tie. No 64x experiment here.
        level = max(by_level,key=lambda l:st.median(by_level[l]))
        summary[method].update(gains=by_level,level=level)
        for seed in SEEDS:
            key = f"{method}-{seed}-{level}"
            arms[key] = dict(settings[key],search=True)
    review = compare(root,name+"-paired",arms,count,deadline)
    compare(root,name+"-loss",arms,3191,deadline,"points4")
    rows,_ = read(root/(name+"-loss"))
    bank = {r["tag"]:r for r in map(json.loads,(root/"points.jsonl").open())}
    high = loss([r for r in rows if r["high"] and bank[r["tag"]]["n"]==4 and bank[r["tag"]]["bb"]==50])
    summary["high_points"] = high["n"]
    for method in ("path","external"):
        item = summary[method]
        keys = [k for k in arms if k.startswith(method)]
        keys.sort(key=lambda k:review["all"][k]["vs_search"][0])
        middle = keys[1]
        gain = [review["all"][k]["vs_search"][0] for k in keys]
        before = high["search"]["pooled"][0]
        after = high[middle]["pooled"][0]
        item.update(median=middle,with_search=gain,before=before,after=after)
        item["eligible"] &= gain[1]>0 and before>0 and after<=.9*before
        if item["eligible"]:
            check = compare(root,name+"-confirm-"+method,{"search":base,middle:arms[middle]},
                            count,deadline)
            item["confirmation"] = check["all"][middle]["vs_search"]
            item["eligible"] &= item["confirmation"][0]>0
    (root/(name+"-summary.json")).write_text(json.dumps(summary,indent=2)+"\n")
    print(summary)


if __name__=="__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("name")
    p.add_argument("--count",type=int,required=True)
    p.add_argument("--base",type=json.loads,default={})
    p.add_argument("--deadline",type=float,required=True)
    args = p.parse_args()
    ablate(args.root.resolve(),args.name,args.count,args.base,args.deadline)
