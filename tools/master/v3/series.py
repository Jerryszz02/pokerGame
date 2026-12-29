"""Balanced, independently seeded development grids. Never issues a formal score."""
import argparse
from collections import defaultdict
from pathlib import Path
import json
import statistics as st
from batch import run
from report import read, interval, arena
from diagnose_pairs import describe
from learn import SEEDS

POOLS = ["legacy_medium","legacy_hard","medium"]
STYLES = ["Rock","Balanced","CallingStation"]
SNAPSHOT_LEVELS = {"path":4,"external":1}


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
                seats = [2] if mode=="heads" else range(2,7)
                sizes = [(4,50)] if mode=="default" else [(n,bb) for n in seats for bb in (50,100)]
                for n,bb in sizes:
                    for pool in pools:
                        jobs.append(dict(condition,n=n,bb=bb,pool=pool))
    return jobs


def verify_groups(rows, jobs):
    styles = STYLES + ["LooseAggressive","TightAggressive"]
    expected = {}
    for j in jobs:
        for i in range(j["count"]):
            key = "/".join(map(str,[j["split"],j["n"],j["bb"],j["pool"],j.get("style",styles[i%5]),i]))
            if key in expected:
                raise ValueError("Duplicate scheduled rotation")
            expected[key] = j
    for r in rows:
        job = expected.pop(r["stream"],None)
        if job is None or job["table"] != r["table"]:
            raise ValueError("Unexpected rotation or mode")
        keys = set(job["controls"]) | set(job["arms"])
        if any(set(r[k])!=keys for k in ("scores","us","fallback")):
            raise ValueError("Missing policy or inconsistent diagnostics")
        if any(not 0<=r["fallback"][k]<=len(r["us"][k]) for k in keys):
            raise ValueError("Invalid fallback count")
        if "trace" in r:
            if set(r["trace"])!=keys or any(len(t)!=job["n"] for t in r["trace"].values()):
                raise ValueError("Incomplete seat rotation")
            for arm, hands in r["trace"].items():
                if abs(sum(h[0] for h in hands)*5/len(hands)-r["scores"][arm])>1e-5:
                    raise ValueError("Scores and chip records disagree")
    if expected:
        raise ValueError("Incomplete rotation grid")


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
            # Keep every legal fallback in both timing and return estimates.
            detail=metrics["arms"][arm]=dict(score=t["score"],ms=t["ms"],decisions=t["n"],
                                            fallback=t["fallback"],delta={})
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
    for j in jobs:
        method=j["pool"]
        if method in SNAPSHOT_LEVELS:
            if not a.snapshots or a.mode!="default" or j["count"]%3:
                raise ValueError("Use complete seed rotations and 4p/50 BB for training snapshots")
            level=SNAPSHOT_LEVELS[method]
            j["snapshots"]=[str(a.snapshots.resolve()/f"{method}-{seed}-{level}.bin") for seed in SEEDS]
    run(folder, dict(entry="paired_trace",jobs=jobs),a.deadline,a.chunk)
    rows,seconds=read(folder)
    verify_groups(rows,jobs)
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
    p.add_argument("--mode",choices=("default","grid","heads"),default="default")
    p.add_argument("--pools",nargs="+",choices=[*POOLS,"master","c4_peer",*SNAPSHOT_LEVELS],default=POOLS)
    p.add_argument("--snapshots",type=Path,help="Directory of frozen development tables")
    p.add_argument("--single",type=int,default=10)
    p.add_argument("--table",type=int,default=5)
    p.add_argument("--ms",type=int,choices=[-1,900,1200],default=-1)
    p.add_argument("--chunk",type=int,default=5)
    evaluate(p.parse_args())
