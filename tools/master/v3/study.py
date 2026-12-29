"""Development manifests. Intentionally no ability to create blind deals."""
import argparse
import json
from pathlib import Path
from batch import run
from report import report


def design(name, count, policies, ms=-1, full=False):
    if full:
        for n in range(2,7):
            for depth in [50,100]:
                for pool in ["legacy_medium","legacy_hard","medium"]:
                    yield dict(split=f"{name}-single", n=n, bb=depth, pool=pool, ids=policies,
                               ms=ms, count=count)
        for pool in ["legacy_medium","legacy_hard"]:
            for style in ["Rock","Balanced","CallingStation"]:
                yield dict(split=f"{name}-table", table=True, style=style, pool=pool, ids=policies,
                           ms=ms,count=count)
    else:
        for batch in ["a","b"]:
            yield dict(split=f"{name}-{batch}", ids=policies, ms=ms, count=count)


def study(a):
    folder = a.root / a.name
    variants = {s:"res://scripts/ai/master_v3/"+s+".gd" for s in a.arms.split(",")}
    if a.mode == "audit":
        spec = {"entry":"audit","jobs":[dict(bank=str(a.root/"points.jsonl"), count=a.count,
                        samples=a.samples, worlds=a.worlds, policies=variants)]}
    else:
        jobs = list(design(a.name,a.count,["hard","master_v2",*variants],a.ms,a.mode=="pilot"))
        for job in jobs:
            job.update(policies=variants,samples=a.samples)
        spec = dict(jobs=jobs)
    run(folder, spec, a.deadline, a.chunk)
    data = report(folder)
    (folder/"summary.json").write_text(json.dumps(data,indent=2,sort_keys=True)+"\n")
    if a.mode == "audit":
        for key in ["natural","stress","high","new"]:
            print(key,data[key]["n"],{k:r["pooled"] for k,r in data[key].items() if k!="n"})
    else:
        for k,v in data.items():
            if isinstance(v,dict):
                print(k,{p:v[p]["vs_hard"] for p in variants})


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root", type=Path)
    p.add_argument("name")
    p.add_argument("mode",choices=["pilot","audit","arena"])
    p.add_argument("--count",type=int,required=True)
    p.add_argument("--deadline",type=float,required=True)
    p.add_argument("--arms",default="strategy")
    p.add_argument("--samples",type=int,default=25)
    p.add_argument("--worlds",type=int,default=48)
    p.add_argument("--chunk",type=int,default=10)
    p.add_argument("--ms",type=int,default=-1)
    study(p.parse_args())
