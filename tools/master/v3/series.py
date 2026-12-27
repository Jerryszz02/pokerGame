"""Balanced, independently seeded development grids. Never issues a formal score."""
import argparse
from collections import defaultdict
from pathlib import Path
import json
import statistics as st
from batch import run
from report import read, interval, arena
from diagnose_pairs import describe

POOLS = ["legacy_medium","legacy_hard","medium"]
STYLES = ["Rock","Balanced","CallingStation"]


def design(name, arms, controls, mode, single, table, ms, pools):
    jobs=[]
    for kind,count in (("single",single),("table",table)):
        if not count:
            continue
        for label in ("a","b"):
            condition = dict(split=f"dev-{name}-{kind}-{label}",controls=controls,
                             count=count,arms=arms,table=kind=="table",ms=ms)
            if kind=="table":
                for pool in POOLS[:2]:
                    for style in STYLES:
                        jobs.append(dict(condition,n=4,bb=50,pool=pool,style=style))
            else:
                sizes = [(4,50)] if mode=="default" else [(n,bb) for n in range(2,7) for bb in (50,100)]
                for n,bb in sizes:
                    for pool in pools:
                        jobs.append(dict(condition,n=n,bb=bb,pool=pool))
    return jobs


def summarize(rows,arms,controls,base):
    result = {}
    for table in (False,True):
        grid=[r for r in rows if r["table"]==table]
        if not grid:
            continue
        mode="table" if table else "single"
        cells=defaultdict(list)
        batches=defaultdict(list)
        for r in grid:
            name,n,bb,pool,style,_=r["stream"].split("/")
            key="/".join([n,bb,pool,style if table else "all"])
            cells[key].append(r)
            batches[name[-1]].append(r)
        if set(batches)!={"a","b"} or len({len(g) for g in cells.values()})!=1:
            raise ValueError("Incomplete comparison")
        if len(set(x["stream"] for x in grid))!=len(grid):
            raise ValueError("Duplicate deal")
        full=arena(grid)
        metrics=dict(groups=len(grid),hands=sum(int(r["stream"].split("/")[1]) for r in grid),arms={})
        for arm in [*controls,*arms]:
            t=full[arm]
            if t["fallback"]:
                raise ValueError("Unexpected fallback in "+arm)
            detail=metrics["arms"][arm]=dict(score=t["score"],ms=t["ms"],decisions=t["n"],delta={})
            for other in dict.fromkeys([*controls,base]):
                if arm==other:
                    continue
                def diff(group):
                    return [p["scores"][arm]-p["scores"][other] for p in group]
                by_cell={k:interval(diff(g)) for k,g in cells.items()}
                by_pool=defaultdict(list)
                for k,v in by_cell.items():
                    by_pool[k.split("/")[2]].append(v[0])
                detail["delta"][other] = dict(overall=interval(diff(grid)),cells=by_cell,
                    pools={k:round(st.mean(g),3) for k,g in by_pool.items()},
                    batches=[interval(diff(batches[k])) for k in ("a","b")])
            if arm!=base and "trace" in grid[0]:
                detail["attribution"]=describe(grid,arm,base)
        result[mode]=metrics
    return result


def evaluate(a):
    folder = a.folder.resolve()
    arms = {k:dict(policy="development",**v) if "policy" not in v else v for k,v in a.arms.items()}
    if set(arms)&set(a.controls) or a.base not in [*a.controls,*arms]:
        raise ValueError("Invalid comparison arms")
    jobs = design(folder.name,arms,a.controls,a.mode,a.single,a.table,a.ms,a.pools)
    run(folder, dict(entry="paired_trace",jobs=jobs),a.deadline,a.chunk)
    rows,seconds=read(folder)
    data=summarize(rows,arms,a.controls,a.base)
    for mode,d in data.items():
        print(mode,d["hands"],"hands per policy",flush=True)
        for arm in arms:
            m=d["arms"][arm]
            print(arm,[(k,v["overall"],[s[0] for s in v["batches"]]) for k,v in m["delta"].items()],flush=True)
    data.update(arm_settings=arms,seconds=seconds,ms=a.ms)
    (folder/"summary.json").write_text(json.dumps(data,indent=2)+"\n")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("--deadline",type=float,required=True)
    p.add_argument("--arms",type=json.loads,required=True)
    p.add_argument("--controls",nargs="+",default=["hard","r2"])
    p.add_argument("--base",default="r2")
    p.add_argument("--mode",choices=("default","grid"),default="default")
    p.add_argument("--pools",nargs="+",choices=POOLS,default=POOLS)
    p.add_argument("--single",type=int,default=10)
    p.add_argument("--table",type=int,default=5)
    p.add_argument("--ms",type=int,choices=[-1,900,1200],default=-1)
    p.add_argument("--chunk",type=int,default=5)
    evaluate(p.parse_args())
