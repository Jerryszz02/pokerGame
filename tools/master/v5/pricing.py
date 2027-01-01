"""Deterministic development pricing order with sealed, complete point triples.

Scheduling uses only membership in the frozen denominators, the presence of
new risky actions and a fixed tag hash. It never observes the sign of a loss.
"""
from collections import Counter, defaultdict
import argparse
import hashlib
import json
from pathlib import Path
from statistics import mean, stdev
from math import sqrt

from banks import BASE
from diagnostics import REFS, plan, score_trios
from development import dispatch, verify, LAB, pack
from lab import DATA, ROOT, DOC, END, atomic, queue, sha
from match_report import read
from train import pinned, CELLS

RESERVE = 8*3600
PREFIXES = ('reference_prefix','additional_prefix','natural_prefix','cost_prefix')


def schedules(target):
    source = BASE/f"coverage-{target}"
    tags = defaultdict(list)
    extra = Counter()
    for j,r in read(source):
        k = (j["n"],j["bb"])
        risky = [a for a,v in r["actions"].items() if v["risk"] and not r["high"]]
        extra.update(risky)
        tags[k].append((r["tag"],r["natural"],r["high"],risky))
    orders = {}
    results = {}
    for cell in CELLS:
        rows = tags[cell]
        # Independent random permutations of the full natural list,
        # reference-costly list and new high-cost actions. Take their union
        # in round robin order. Previously measured tags count only once.
        def permuted(which,ids):
            return sorted(ids,key=lambda i:hashlib.sha256(
                ("m5-risk-order/"+which+"/"+rows[i][0]).encode()).digest())
        streams = [permuted(str(k),[i for i,r in enumerate(rows) if r[k]]) for k in [2,3,1]]
        streams.append(permuted('cost',range(len(rows))))
        maximum = max(map(len,streams))
        order = {0:0}
        for pos in range(maximum):
            for s in streams:
                if pos<len(s):
                    order.setdefault(s[pos],len(order))
        if len(order)!=len(rows):
            raise ValueError("Changed score denominator")
        orders[cell] = order
        results["%d-%d"%cell] = dict(ordered_ids=list(order),high=len(streams[0]),
            new_high=len(streams[1]),natural=len(streams[2]),reference_prefix=streams[0],
            additional_prefix=streams[1],natural_prefix=streams[2],cost_prefix=streams[3])
    return orders,dict(cells=results,additional=extra,coverage=sha(source/"manifest.json"))


def launch(target,width,deadline,limit):
    folder = BASE/f"pricing-v2-{target}"
    tasks = plan(target,"risk",0)
    jobs = [dict(t,ref=ref) for t in tasks for ref in REFS]
    orders,record = schedules(target)
    pinned(folder/"order.json",record)
    def rank(task):
        i,j = task
        return (orders[j["n"],j["bb"]][j["begin"]],i)
    # Do not mix results from the earlier fail-fast logging harness.
    # The new run repeats the old prefix in exactly the same order.
    lab = DATA/"price-opponents"
    if not (lab/"lab.json").exists():
        pack(lab)
    current = verify(lab)
    original = verify(LAB)
    diff = {k for k in set(current["files"])|set(original["files"])
            if current["files"].get(k)!=original["files"].get(k)}
    if diff-{"tools/master/v5/events.gd","tools/master/v5/risk.gd"} or (
            sha(ROOT/"tools/master/v5/risk.gd")!=current["files"]["tools/master/v5/risk.gd"]):
        raise ValueError("Changed decisions or stale instrumentation")
    previous = BASE/f"pricing-{target}"
    if previous.exists():
        pinned(previous/"order.json",record)
        if json.loads((previous/"manifest.json").read_text())["jobs"]!=jobs:
            raise ValueError("Changed pricing jobs")
    dispatch(folder,jobs,width,"risk",1,lab=lab,deadline=deadline,order=rank,limit=limit)


def compare_attempts(target):
    old = BASE/f"pricing-{target}"
    new = BASE/f"pricing-v2-{target}"
    count = 0
    for marker in old.glob("*.done"):
        replacement = new/marker.name
        if not replacement.exists():
            continue
        a,b = marker.with_suffix(".jsonl"),replacement.with_suffix(".jsonl")
        for f in [a,b]:
            if sha(f)!=json.loads(f.with_suffix(".done").read_text())["sha"]:
                raise ValueError("Invalid audit result")
        row = json.loads(b.read_text())
        if row.pop("fallbacks") or row.pop("calls")<0 or row!=json.loads(a.read_text()):
            raise ValueError("Changed answer on a previously successful point")
        count += 1
    return dict(checked=count,available=len(list(old.glob("*.done"))))



def progress(target):
    folder = BASE/f"pricing-v2-{target}"
    meta = json.loads((folder/"manifest.json").read_text())
    order = json.loads((folder/"order.json").read_text())
    counts = {k:dict(completed=0,expected=len(v["ordered_ids"]),high=v["high"],
            new_high=v["new_high"],natural=v["natural"]) for k,v in order["cells"].items()}
    seen = defaultdict(set)
    costs = defaultdict(float)
    for f in folder.glob("*.done"):
        i,b = map(int,f.stem.split("-"))
        j = meta["jobs"][i]
        cell = f'{j["n"]}-{j["bb"]}'
        stamp = json.loads(f.read_text())
        seen[cell,b].add(j["ref"])
        costs[j["ref"]] += stamp["seconds"]
    complete = defaultdict(set)
    for (cell,b),refs in seen.items():
        if set(REFS)==refs:
            complete[cell].add(b)
    for cell,x in counts.items():
        x["completed"] = len(complete[cell])
        for k in PREFIXES:
            permutation = order["cells"][cell][k]
            x[k] = next((i for i,b in enumerate(permutation) if b not in complete[cell]),len(permutation))
            x[k+"_completed"] = len(complete[cell].intersection(permutation))
    return counts,complete,costs


def report(target):
    folder = BASE/f"pricing-v2-{target}"
    meta = json.loads((folder/"manifest.json").read_text())
    order = json.loads((folder/"order.json").read_text())
    counts,complete,costs = progress(target)
    full = all(v["completed"]==v["expected"] for v in counts.values())
    # Completion order depends on how many decisions a hand contains.
    # Never infer losses from the set of fastest completed jobs. Keep only
    # complete, prespecified shuffled prefixes at matching depth by cell.
    depth = {key:min(x[key] for x in counts.values()) for key in PREFIXES}
    using = {cell:{k:set(v[k][:None if full else depth[k]]) for k in PREFIXES}
             for cell,v in order["cells"].items()}
    locked = {k:set() for k in counts}
    samples = defaultdict(list)
    by_arm = Counter()
    calls = Counter()
    fallbacks = Counter()
    def pair_iter():
        for i,cell in enumerate(CELLS):
            key = "%d-%d"%cell
            j = meta["jobs"][3*i]
            path = Path(j["bank"])
            if sha(path)!=j["sha"]:
                raise ValueError("Changed decision bank")
            points = [json.loads(r) for r in path.read_text().splitlines()]
            for index in sorted(complete[key]):
                group = []
                seconds = 0.0
                for offset in range(3):
                    f = folder/f"{3*i+offset:04}-{index:07}.jsonl"
                    seal = json.loads(f.with_suffix(".done").read_text())
                    if sha(f)!=seal["sha"]:
                        raise ValueError("Untrusted price")
                    seconds += seal["seconds"]
                    r = json.loads(f.read_text())
                    calls[r["assumption"]] += r["calls"]
                    fallbacks[r["assumption"]] += sum(r["fallbacks"].values())
                    original = points[index]
                    if any(original[k]!=r[k] for k in ("tag","natural","street","high","opportunities")):
                        raise ValueError("Different root")
                    group.append((meta["jobs"][3*i+offset],r))
                if index in locked[key]:
                    raise ValueError("Duplicate root")
                locked[key].add(index)
                if index in using[key]["cost_prefix"]:
                    samples[key].append(seconds)
                by_arm.update(group[0][1]["extra_arms"])
                yield group, {k:index in v for k,v in using[key].items()}
    result = score_trios(pair_iter(),masked=True)
    runtime = {}
    if depth["cost_prefix"]>=2:
        for cell,v in counts.items():
            data = samples[cell]
            n = len(data)
            pop = v["expected"]
            runtime[cell] = dict(n=n,population=pop,seconds=mean(data)*pop,
                se=stdev(data)*sqrt((1-n/pop)/n)*pop)
    # Preserve estimates and CIs for every arm locally. Publish the paired
    # contrasts and essential controls as a compact review artifact.
    raw = BASE/f"pricing-{target}-detail.json"
    atomic(raw,result)
    sampled = {k:{a:v for a,v in items.items() if " minus " in a or
               a in ("A-F","F","S","r9","master_v2","U","T","local")}
               for k,items in result["loss"].items() if "/pooled/" in k}
    atomic(DOC/"pricing.json",dict(complete=full,counts=counts,worker_seconds=costs,
           order=sha(folder/"order.json"),manifest=sha(folder/"manifest.json"),
           additional=order["additional"],extra_actions_priced=by_arm,
           continuation_calls=calls,continuation_fallbacks=fallbacks,
           repeated=compare_attempts(target),
           full_population_worker_cost=runtime,detail=sha(raw),depth=depth,
           loss=sampled,relative=result["relative"],interpretation="complete" if full else
           "partial, equal-depth shuffled prefixes only, no qualification"))


if __name__=="__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("kind",choices=["run","progress","report"])
    ap.add_argument("--target",type=int,default=400000)
    ap.add_argument("--width",type=int,default=12)
    ap.add_argument("--deadline",type=int,default=END-RESERVE)
    ap.add_argument("--limit",type=int)
    args = ap.parse_args()
    if args.kind=="progress":
        counts,_,times = progress(args.target)
        print(json.dumps(dict(cells=counts,seconds=times)))
    else:
        with queue():
            if args.kind=="run":
                launch(args.target,args.width,min(END-RESERVE,args.deadline),args.limit)
            report(args.target)
