"""Describe complete development grids, keeping deals and whole rotations paired."""
from collections import Counter, defaultdict
import argparse
import hashlib
import json
from pathlib import Path
import statistics as st
from batch import digest
from report import read, interval, policy_value
from series import verify_groups


def load(folder):
    rows, cost = read(folder)
    manifest = json.loads((folder/"manifest.json").read_text())
    jobs = manifest["spec"]["jobs"]
    verify_groups(rows,jobs)
    fingerprint = hashlib.sha256()
    for f in sorted(folder.glob("*.sha")):
        fingerprint.update((f.stem+" "+f.read_text()+"\n").encode())
    details = dict(seconds=cost, groups=len(rows), manifest=digest(folder/"manifest.json"),
                   shards=fingerprint.hexdigest(), pack=manifest.get("runtime",{}).get("pack"))
    return rows, details


def compare(rows, arm, other, rng, draws=20000):
    import numpy as np
    cells, strata = defaultdict(list), defaultdict(list)
    counts = Counter()
    seen = set()
    for r in rows:
        stream = r["stream"]
        if stream in seen:
            raise ValueError("Repeated independent deal identifier")
        seen.add(stream)
        name,n,bb,pool,style,_ = stream.split("/")
        cell = "/".join([n,bb,pool,style if r["table"] else "all"])
        delta = r["scores"][arm]-r["scores"][other]
        cells[cell].append(delta)
        strata[name,cell].append(delta)
        for _, trace in r["trace"][arm]:
            counts["hands"] += 1
            counts.update({e[1] for e in trace})
    if not cells or len({len(v) for v in cells.values()})!=1:
        raise ValueError("Need complete equally represented development cells")
    names = {k[0] for k in strata}
    if len(strata)!=len(names)*len(cells) or any(len({len(strata[n,c]) for c in cells})!=1 for n in names):
        raise ValueError("Incomplete per-batch strata")
    samples = np.zeros(draws)
    batches = defaultdict(list)
    for (name,cell),values in sorted(strata.items()):
        v = np.array(values,dtype=float)
        if not np.isfinite(v).all():
            raise ValueError("Non-finite results")
        batches[name].append(float(v.mean()))
        step = max(1,500000//len(v))
        for i in range(0,draws,step):
            size = min(step,draws-i)
            samples[i:i+size] += v[rng.integers(len(v),size=(size,len(v)))].sum(axis=1)
    by_pool = defaultdict(list)
    by_group = defaultdict(list)
    for cell,v in cells.items():
        n,bb,pool,_=cell.split("/")
        by_pool[pool].append(st.mean(v))
        by_group["heads_up" if n=="2" else "multi"].append(st.mean(v))
        by_group[bb+"BB"].append(st.mean(v))
        if n=="4" and bb=="50":
            by_group["default"].append(st.mean(v))
    def means(d):
        return {k:round(st.mean(v),3) for k,v in sorted(d.items())}
    m = round(st.mean(st.mean(v) for v in cells.values()),3)
    lo,hi = np.quantile(samples/len(rows),[.025,.975])
    return dict(groups=len(rows),exposure=dict(counts),mean=m,ci95=[round(float(lo),3),round(float(hi),3)],
                batches=means(batches),pools=means(by_pool),groups_by_type=means(by_group),
                cells={k:interval(v) for k,v in sorted(cells.items())})


def bank_breakdown(folder, source):
    rows,seconds = read(folder)
    points = list(map(json.loads,(source/"points.jsonl").open()))
    if len(rows)!=len(points):
        raise ValueError("Incomplete diagnostic bank")
    cells = defaultdict(lambda:defaultdict(list))
    for r,p in zip(rows,points):
        if r["tag"]!=p["tag"]:
            raise ValueError("Misaligned reference")
        if not r["high"]:
            continue
        for arm in r["actions"]:
            regret = st.mean(ref["values"][ref["best"]]-policy_value(r,ref,arm) for ref in r["reference"])
            cells[p["street"]][arm].append(regret)
    return {"seconds":seconds,"high_total_bb":{k:dict(n=len(arms["r2"]),
             totals={a:round(sum(v),4) for a,v in arms.items()}) for k,arms in cells.items()}}


def analyze(folders, arms, controls, output, bank=None, source=None):
    import numpy as np
    rng = np.random.default_rng(660108)
    inputs = {}
    rows = []
    settings = None
    for f in folders:
        values,details = load(f)
        meta = json.loads((f/"summary.json").read_text())
        identity = [meta["ms"], {a:meta["arm_settings"].get(a,a) for a in [*arms,*controls]}]
        if settings is not None and identity!=settings:
            raise ValueError("Cannot combine different strategies or timing protocols")
        settings = identity
        rows.extend(values)
        inputs[f.name]=details
    result = dict(inputs=inputs,settings=settings,scope="development",resamples=20000)
    for mode in (False,True):
        grid = [r for r in rows if r["table"]==mode]
        if not grid:
            continue
        section = result["table" if mode else "single"] = {}
        for arm in arms:
            section[arm] = {c:compare(grid,arm,c,rng) for c in controls if arm!=c}
            for other,m in section[arm].items():
                print(mode,arm,other,m["mean"],m["ci95"],m["groups_by_type"])
    if bank:
        result["diagnostic"]=bank_breakdown(bank,source)
    output.write_text(json.dumps(result,indent=2,sort_keys=True)+"\n")


if __name__=="__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("output",type=Path)
    p.add_argument("folders",type=Path,nargs="+")
    p.add_argument("--arms",nargs="+",required=True)
    p.add_argument("--controls",nargs="+",default=["hard"])
    p.add_argument("--bank",type=Path)
    p.add_argument("--source",type=Path)
    a=p.parse_args()
    analyze(a.folders,a.arms,a.controls,a.output,a.bank,a.source)
