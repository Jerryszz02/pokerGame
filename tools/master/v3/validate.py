"""Timed full calls on pre-recorded natural decisions, plus independent invariance runs."""
import argparse
from collections import Counter
from pathlib import Path
import json
import math
from batch import run
from report import read


def validate(root,name,policy,samples,deadline):
    bank = root/"points.jsonl"
    data = {}
    for ms,count in ((1200,3000),(900,3000),(-1,10000)):
        label = f"{name}-{ms}"
        folder = root/label
        job = dict(policy=policy,samples=samples,ms=ms,bank=str(bank),split=label,count=count)
        run(folder,dict(entry="validation",jobs=[job]),deadline,100)
        rows,elapsed = read(folder)
        times = sorted(r["us"]/1000 for r in rows)
        data[str(ms)] = {"count":len(rows),"fallback":sum(r["fallback"] for r in rows),
                         "ms":[times[math.ceil(q*len(rows))-1] for q in (.5,.95,.99,1)],
                         "stops":dict(Counter(r["stop"] for r in rows)),
                         "seconds":elapsed}
        print(ms,data[str(ms)],flush=True)
        (root/(name+"-validation.json")).write_text(json.dumps(data,indent=2)+"\n")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("name")
    p.add_argument("--policy",default="res://scripts/ai/master_v3/retained.gd")
    p.add_argument("--samples",type=int,required=True)
    p.add_argument("--deadline",type=float,required=True)
    a=p.parse_args()
    validate(a.root.resolve(),a.name,a.policy,a.samples,a.deadline)
