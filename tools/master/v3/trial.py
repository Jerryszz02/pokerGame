"""Short development runs. Evaluate each component on the same paired units."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import statistics as st

from batch import run
from report import interval, read, report


def save(root, name, data):
    (root/name/"summary.json").write_text(json.dumps(data, indent=2, sort_keys=True)+"\n")


def forecast(root, name, count, deadline):
    spec = dict(entry="forecast",jobs=[dict(count=count,hands=20)])
    run(root/name,spec,deadline,2)
    rows,seconds = read(root/name)
    out = dict(seconds=seconds,tables=len(rows))
    for key,keep in {"all":lambda h,t:True,"first":lambda h,t:h<10,
                     "later":lambda h,t:h>=10,"switch":lambda h,t:t and h>=10,
                     "recovery":lambda h,t:t and h>=15}.items():
        groups = [[r for r in t["scores"] if keep(r[0],t["switch"])] for t in rows]
        groups = [g for g in groups if g]
        scores = [r for g in groups for r in g]
        out[key] = {"n":len(scores)}
        for i,metric in enumerate(["action","holding"]):
            out[key][metric] = [st.mean(r[j][i] for r in scores) for j in range(2,5)]
            out[key][metric+"_gain"] = [interval([st.mean(r[2][i]-r[j][i] for r in g)
                                                  for g in groups]) for j in (3,4)]
    save(root,name,out)
    print(out["all"])


def compare(root, name, arms, count, deadline, mode="single", ms=-1, controls=None, chunk=4):
    if controls is None:
        controls = ["hard"]
    if mode in ("points","points4","late"):
        target = root/"reference.jsonl"
        if not target.exists():
            data,_ = read(root/"reference")
            target.write_text("".join(json.dumps(r)+"\n" for r in data))
        bank = root/"points.jsonl"
        if mode in ("points4","late"):
            points = [json.loads(x) for x in bank.open()]
            refs = [json.loads(x) for x in target.open()]
            if len(points)!=len(refs):
                raise ValueError("Inconsistent bank")
            if mode=="points4":
                selected = [(x,r) for x,r in zip(points,refs) if x["n"]==4 and x["bb"]==50]
            else:
                selected = [(x,r) for x,r in zip(points,refs) if x["n"]==2 and x["street"] in ("turn","river")]
            bank,target = root/(mode+"-points.jsonl"),root/(mode+"-reference.jsonl")
            for i,path in enumerate((bank,target)):
                path.write_text("".join(json.dumps(pair[i])+"\n" for pair in selected))
            count = len(selected)
        if count>sum(1 for _ in target.open()):
            raise ValueError("No duplicate points")
        jobs = [dict(bank=str(bank),reference=str(target),count=count,arms=arms)]
        chunk = 32
    else:
        jobs = []
        for batch in ("a","b"):
            job = dict(split=f"{name}-{batch}",count=count,arms=arms,controls=controls,ms=ms)
            if mode=="table":
                for pool in ("legacy_medium","legacy_hard"):
                    for style in ("Rock","Balanced","CallingStation"):
                        jobs.append(dict(job,pool=pool,style=style,table=True))
            elif mode=="matrix":
                for n in range(2,7):
                    for bb in (50,100):
                        for pool in ("legacy_medium","legacy_hard","medium"):
                            jobs.append(dict(job,n=n,bb=bb,pool=pool))
            else:
                jobs.append(job)
    run(root/name,dict(entry="compare",jobs=jobs),deadline,chunk)
    data = report(root/name)
    save(root,name,data)
    for key,r in data.items():
        if not isinstance(r,dict):
            continue
        if mode in ("points","points4","late"):
            print(name,key,{arm:r[arm]["pooled"] for arm in arms if arm in r})
        else:
            print(name,key,{arm:r[arm]["vs_hard"] for arm in arms})
    return data


if __name__=="__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("name")
    p.add_argument("mode",choices=["single","table","matrix","points","forecast"])
    p.add_argument("--arms",type=json.loads,default={"anchor":{},"ranges":{"history":"hand"}})
    p.add_argument("--count",type=int,required=True)
    p.add_argument("--ms",type=int,default=-1)
    p.add_argument("--deadline",type=float,required=True)
    a = p.parse_args()
    if a.mode=="forecast":
        forecast(a.root.resolve(),a.name,a.count,a.deadline)
    else:
        compare(a.root.resolve(),a.name,a.arms,a.count,a.deadline,a.mode,a.ms)
