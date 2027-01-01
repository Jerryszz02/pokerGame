"""Validate locked inventories and report failures without pooling seeds."""
from collections import Counter, defaultdict
from math import ceil, sqrt, isclose, isfinite
import argparse
import json
from statistics import mean, stdev
from train import BASE, MODELS, CELLS, TARGETS
from lab import DOC, DATA, sha, atomic, queue


def load(path):
    return json.loads(path.read_text())


def reason(s):
    flags = []
    if s[0]<64:
        flags.append("count")
    if s[1]<16:
        flags.append("batches")
    if min(s[2:4])<32:
        flags.append("ess")
    if max(s[4:6])>.1:
        flags.append("concentration")
    return flags


def quantiles(values):
    ordered = sorted(values)
    return [ordered[max(0,ceil(p*len(ordered))-1)] for p in (0,.1,.5,.9,.99,1)]


def verify_counts(raw, s):
    if not raw:
        if s!=[0,0,0,0,1,1]:
            raise ValueError("Missing row has support")
        return
    if raw[0]<raw[1] or raw[1]<s[0] or s[:2]!=raw[2:4] or s[0]<s[1]:
        raise ValueError("Inconsistent root or batch counts")
    for j,k in enumerate((5,8)):
        m,sq,peak = raw[k:k+3]
        if not isclose(s[2+j],m*m/sq if sq else 0,abs_tol=1e-9) or not isclose(
                s[4+j],peak/m if m else 1,abs_tol=1e-9):
            raise ValueError("ESS or concentration mismatch")


def cell_report(folder,key,target,history,times,out):
    records = []
    for t in history:
        p = folder/str(t)/(key+".json")
        if sha(p)!=history[t]["cells"][key]["sha"]:
            raise ValueError("Changed grid")
        r = load(p)
        if r["version"]!=history[t]["version"] or r["cell"]!=key or r["roots"]!=t:
            raise ValueError("Changed identity")
        records.append(r)
    n = int(key.split("-")[0])
    sample = records[-1]
    earlier = records[-2]
    deals = sample["deals"]
    core = sample["core"]
    if len(deals)!=169*n or len(core)!=169*(n-1+n*(n-1)//2) or sum(r[0] for r in deals.values())!=target:
        raise ValueError("Missing inventory cells")
    if any(set(r["core"])!=set(core) or set(r["deals"])!=set(deals) for r in records):
        raise ValueError("Changed inventory")
    counts = Counter()
    flags = Counter()
    no_progress = Counter()
    sampling = defaultdict(list)
    slowest = None
    for id,(sent,acted) in deals.items():
        if not 0<=acted<=sent:
            raise ValueError("Bad deal counts")
        if sent<100:
            print(json.dumps([key,id,"under100",sent,acted]),file=out)
    for k,(identity,s,row,p) in core.items():
        verify_counts(row,s)
        if row and (len(p)!=len(k.split("/")[4]) or not isclose(sum(p),1,abs_tol=1e-8)
                    or min(p)<0 or not all(map(isfinite,row))):
            raise ValueError("Invalid ledger or probabilities")
        bad = reason(s)
        status = ("zero" if not s[0] else "urgent" if s[0]<40 else "short" if s[0]<64
                  else "quality" if bad else "qualified")
        counts[status] += 1
        flags.update(bad)
        changes = [r["stability"][k] for r in (earlier,sample)]
        stable = [d is not None and d<=.10 for d in changes]
        if bad or not all(stable):
            print(json.dumps([key,k,identity,status,bad,s,changes]),file=out)
        if s[0]<64:
            recent = [r["core"][k][1][0] for r in records[-6:]]
            diff = [b-a for a,b in zip(recent,recent[1:])]
            if not sum(diff):
                no_progress["zero_recent_count"] += 1
            elif len(diff)>1:
                pace = mean(diff)
                # Last five windows, descriptive block interval. It cannot
                # guarantee the proposal or effective support will persist.
                lo = pace-2.776*stdev(diff)/sqrt(len(diff))
                hi = 2*pace-lo
                cost = (64-s[0])*mean(times[-len(diff):])/3600
                estimate = dict(key=k,positive=s[0],increments=diff,hours=cost/pace,
                                interval=[cost/hi,cost/lo if lo>0 else None])
                if not slowest or slowest["hours"]<estimate["hours"]:
                    slowest = estimate
        elif bad:
            no_progress["quality_only"] += 1
        for j,field in enumerate(("positive","batches","ess_regret","ess_average","peak_regret","peak_average")):
            sampling[field].append(s[j])
    actual = history[target]["cells"][key]
    if any(counts[k]!=v for k,v in actual["counts"].items()):
        raise ValueError("Classification mismatch")
    windows = []
    for r in (earlier,sample):
        changes = list(r["stability"].values())
        stable = sum(x is not None and x<=.1 for x in changes)
        windows.append(dict(stable=stable,stale=changes.count(None),share=stable/len(core),
                            passed=stable>=.95*len(core)))
    return dict(core=len(core),deals=len(deals),dealt=sum(v[0] for v in deals.values()),
        acted=sum(v[1] for v in deals.values()),deals_under100=actual["deals_under_100"],
        categories=counts,issues=flags,unvisited=actual["raw_unvisited"],zero_mass=actual["zero_positive"],
        samples={k:quantiles(v) for k,v in sampling.items()},deficits=actual["deficits"],
        windows=windows,sha=actual["sha"],slowest_advancing_count=slowest,unpriced=no_progress,
        worst=actual["worst"])


def report(name,target):
    folder = BASE/name
    at = load(folder/f"at-{target}.json")
    logs = [json.loads(line) for line in (folder/"cost.jsonl").read_text().splitlines()]
    logs = [row for row in logs if row["steps"]<=at["batches"]]
    if logs[-1]["version"]!=at["version"] or len(logs)!=at["batches"] or any(
            r["steps"]!=i for i,r in enumerate(logs,1)):
        raise ValueError("Incomplete timing evidence")
    history = {t:load(folder/f"audit/{t}/summary.json") for t in TARGETS if 180000<=t<=target}
    cells = {}
    path = DATA/"reports"/f"{name}-{target}-failures.jsonl"
    path.parent.mkdir(exist_ok=True)
    with path.open("w") as out:
        for n,bb in CELLS:
            key = f"{n}-{bb}"
            times = defaultdict(float)
            count = 0
            prior = 0
            rows = []
            for r in logs:
                if r["n"]==n and r["bb"]==bb:
                    count += r["roots"]-prior
                    times[ceil(count/10000)] += r["seconds"]
                    rows.append(r)
                prior = r["roots"]
            if count!=target:
                raise ValueError("Incomplete training")
            block = cell_report(folder/"audit",key,target,history,list(times.values()),out)
            block.update(step_seconds=sum(times.values()),merge_seconds=sum(r["merge"] for r in rows),
                         leaves=sum(r["leaves"] for r in rows),steps=len(rows))
            cells[key] = block
    curve = {t:dict(qualified=x["qualified"],deals_under100=x["deals_under_100"],
              deficits=x["deficits"],version=x["version"]) for t,x in history.items()}
    result = dict(seed=MODELS[name],roots=at["roots"],table_rows=at["rows"],version=at["version"],
        failures=sha(path),curve=curve,cells=cells,quantiles=[0,.1,.5,.9,.99,1],
        timing_seconds=logs[-1]["wall"]-logs[0]["wall"]+logs[0]["seconds"],
        complete=all(not c["deals_under100"] and c["categories"]["qualified"]==c["core"]
                     and all(v["passed"] for v in c["windows"]) for c in cells.values()))
    atomic(DOC/f"training-{name}-{target}.json",result)
    print(name,target,at["roots"],curve[target],result["complete"],flush=True)


if __name__=="__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("seeds",nargs="+",choices=MODELS)
    ap.add_argument("--target",type=int,default=400000,choices=TARGETS[5:])
    args = ap.parse_args()
    with queue():
        for seed in args.seeds:
            report(seed,args.target)
