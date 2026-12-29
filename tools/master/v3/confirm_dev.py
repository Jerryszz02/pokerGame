"""Fresh, fixed-size *development* confirmation on the three known pools.
Does not implement registration or issue a formal challenge score.
"""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import statistics as st

from batch import run
from report import read, arena, interval
from study import design


def summarize(rows):
    import numpy as np
    rng = np.random.default_rng(523187)
    groups = defaultdict(list)
    for row in rows:
        split,n,bb,pool,style,_ = row["stream"].split("/")
        cell = (n,bb,pool,style if split.endswith("table") else "all")
        groups[split,cell].append(row["scores"])
    starts = sorted(set(split for split,_ in groups))
    if (len(starts)!=2 or len({len(x) for x in groups.values()})!=1 or
        {k for b,k in groups if b==starts[0]} != {k for b,k in groups if b==starts[1]} or
        len({r["stream"] for r in rows})!=len(rows)):
        raise ValueError("Require equally sized complete development batches")
    result = {"groups":len(rows),"timing":arena(rows)["candidate"]}
    for other in rows[0]["scores"]:
        if other=="candidate":
            continue
        cells = defaultdict(list)
        total = np.zeros(20000)
        batches = defaultdict(list)
        for (split,cell),pairs in sorted(groups.items()):
            d = np.array([r["candidate"]-r[other] for r in pairs])
            total += d[rng.integers(len(d),size=(len(total),len(d)))].mean(axis=1)
            batches[split].append(float(d.mean()))
            cells["/".join(cell)].extend(d.tolist())
        batch = list(map(st.mean,batches.values()))
        by_pool = defaultdict(list)
        for cell,values in cells.items():
            by_pool[cell.split("/")[2]].append(st.mean(values))
        result[other] = {"mean":st.mean(batch),"batch":batch,
             "ci95":np.quantile(total/len(groups),[.025,.975]).tolist(),
             "by_pool":{k:st.mean(v) for k,v in by_pool.items()},
             "cells":{k:{"mean":st.mean(v),"sd":st.stdev(v),"n":len(v),
                         "ci95":interval(v)[1:]} for k,v in cells.items()}}
    return result


def validate(root,settings,deadline):
    out = {}
    for mode,n,ms in [("single",5,1200),("table",8,1200),("equal",3,900)]:
        jobs = []
        for batch in ("a","b"):
            for job in design(f"review-{mode}-{batch}",n,[],ms,True):
                if job.get("table",False)!=(mode=="table"):
                    continue
                job.pop("ids")
                job.update(arms={"candidate":settings},controls=["hard"] if mode=="equal" else ["hard","master_v2"])
                jobs.append(job)
        folder = root/("review-"+mode)
        run(folder,dict(entry="compare",jobs=jobs),deadline,n)
        rows,seconds = read(folder)
        stats = summarize(rows)
        stats.update(seconds=seconds,hands_per_arm=sum(int(r["stream"].split("/")[1]) for r in rows))
        out[mode] = stats
        print(mode,stats["hard"]["mean"],stats["hard"]["ci95"],stats["timing"]["n"],flush=True)
        (root/"review.json").write_text(json.dumps(out,indent=2)+"\n")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("--arm",type=json.loads,required=True)
    p.add_argument("--deadline",type=float,required=True)
    a=p.parse_args()
    validate(a.root.resolve(),a.arm,a.deadline)
