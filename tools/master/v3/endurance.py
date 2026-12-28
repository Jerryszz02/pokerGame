"""Standalone timed development probes including whole-match cost."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import statistics as st

from batch import run
from report import read, interval
from precision import sample_size


def probe(root,name,arm,count,deadline,duel_count=None,stress_count=None):
    jobs = []
    for kind,mode,n,depths in [("duel","reset",2,[50,100]),("free","match",4,[50]),
                               ("night","night",4,[50]),("stress","reset",4,[10,200,1000])]:
        required = {"duel":duel_count, "stress":stress_count}.get(kind) or count
        for bb in depths:
            jobs.append(dict(split=name+"-"+kind,kind=kind,mode=mode,n=n,bb=bb,candidate=arm,ms=1200,
                             pool="legacy_medium",count=required))
    run(root/name,dict(entry="endurance",jobs=jobs),deadline,1)
    rows,seconds = read(root/name)
    data = {"total_seconds":seconds}
    paths = sorted((root/name).glob("*.seconds"))
    for kind in ("free","night","duel","stress"):
        costs = []
        buckets = defaultdict(list)
        selected = []
        for path,r in zip(paths,rows):
            if r["kind"]!=kind:
                continue
            costs.append(float(path.read_text()))
            selected.append(r)
            buckets[r["stream"].split("/")[2]].append(r["scores"]["candidate"]-r["scores"].get("hard",0))
        cells = {k:interval(v) for k,v in buckets.items()}
        data[kind] = {"groups":len(selected),"seconds_per_group":st.mean(costs),"difference":cells,
                      "fallback":sum(r["fallback"]["candidate"] for r in selected)}
        if kind=="duel":
            data[kind]["overall"] = interval([r["scores"]["candidate"] for r in selected])
        if kind=="stress":
            continue
        n = sample_size(buckets,2,10 if kind=="duel" else .02)
        data[kind].update(n=n,process_hours=round(n*2*len(cells)*st.mean(costs)/3600,2))
        if kind!="duel":
            for k in ("hard","candidate"):
                data[kind][k] = {"win":st.mean(r["scores"][k] for r in selected),
                                "hands":st.mean(h for r in selected for h in r["hands"][k]),
                                "early":st.mean(h for r in selected for h in r["early"][k]),
                                "early_hands":sorted(h for r in selected for h,e in
                                    zip(r["hands"][k],r["early"][k]) if e)}
    (root/name/"summary.json").write_text(json.dumps(data,indent=2)+"\n")
    print(data)


if __name__=="__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("name")
    p.add_argument("--arm",type=json.loads,default={})
    p.add_argument("--count",type=int,required=True)
    p.add_argument("--duel-count",type=int)
    p.add_argument("--stress-count",type=int)
    p.add_argument("--deadline",type=float,required=True)
    a = p.parse_args()
    probe(a.root.resolve(),a.name,a.arm,a.count,a.deadline,a.duel_count,a.stress_count)
