"""Pair at the rotation level. Average seed replicas within each deal."""
from collections import Counter, defaultdict
import json
from pathlib import Path
from statistics import mean, variance
from math import sqrt, isfinite
import sys
from lab import DATA, sha, atomic, queue

REPORTS = DATA/"reports"


def read(folder):
    manifest = json.loads((folder/"manifest.json").read_text())
    seen = set()
    for i,job in enumerate(manifest["jobs"]):
        for b in range(0,job["count"],manifest["chunk"]):
            path = folder/f"{i:04}-{b:07}.jsonl"
            stamp = json.loads(path.with_suffix(".done").read_text())
            if stamp["sha"]!=sha(path):
                raise ValueError("Invalid evidence")
            rows = [json.loads(x) for x in path.read_text().splitlines()]
            if len(rows)!=min(manifest["chunk"],job["count"]-b):
                raise ValueError("Partial chunk")
            for r in rows:
                uid = (job.get("ms"),r.get("stream",r.get("tag")))
                if not uid[1] or uid in seen:
                    raise ValueError("Missing or repeated root")
                seen.add(uid)
                yield job,r


def paired(cells):
    if not cells or len({len(v) for v in cells.values()})!=1 or min(map(len,cells.values()))<2:
        raise ValueError("Incomplete rotation sample")
    m = mean(mean(v) for v in cells.values())
    error = sqrt(sum(variance(v)/len(v) for v in cells.values()))/len(cells)
    if not isfinite(error) or not isfinite(m):
        raise ValueError("Non-finite estimate")
    return dict(mean=m,interval=[m-1.96*error,m+1.96*error] if error else None,
                groups=sum(map(len,cells.values())),cells=len(cells))


def contrast(groups,left,right,names):
    values = defaultdict(list)
    by_seed = defaultdict(lambda:defaultdict(list))
    for job,r in groups:
        keys = r["scores"]
        def val(seed,arm):
            return keys[arm] if arm in keys else keys[f"{seed}-{arm}"]
        cell = (job["batch"],job["n"],job["bb"],job["pool"],job.get("style",""))
        diff = []
        for seed in names:
            delta = val(seed,left)-(val(seed,right) if right else 0)
            by_seed[seed][cell].append(delta)
            diff.append(delta)
        values[cell].append(mean(diff))
    if set(x[0] for x in values)!={0,1}:
        raise ValueError("Missing batch")
    def sections(data):
        return dict(paired(data),batches=[paired({k:v for k,v in data.items() if k[0]==b}) for b in (0,1)])
    def summarize(data):
        sources = sorted({k[3] for k in data})
        return dict(sections(data),seeds={s:sections({k:v[k] for k in data}) for s,v in by_seed.items()},
                    sources={p:sections({k:v for k,v in data.items() if k[3]==p}) for p in sources},
                    excluding={p:sections({k:v for k,v in data.items() if k[3]!=p})
                               for p in sources if len(sources)>1})
    cells = sorted({k[1:3] for k in values})
    out = dict(overall=summarize(values),by_table={f"{n}-{bb}":summarize(
        {k:v for k,v in values.items() if k[1:3]==(n,bb)}) for n,bb in cells})
    if any(n>2 for n,_ in cells):
        out["multi"] = summarize({k:v for k,v in values.items() if k[1]>2})
    specific = sorted({k[3:] for k in values if k[4]})
    if specific:
        out["fixed"] = {p+"/"+s:sections({k:v for k,v in values.items() if k[3:]==(p,s)})
                        for p,s in specific}
    return out


def matches(folder):
    records = list(read(folder))
    arms = records[0][0]["arms"]
    names = sorted({x.split("-")[0] for x in arms if x.endswith("-F")}) or ["A"]
    modes = {a.split("-",1)[-1] for a in arms}
    pairs = [("T","U"),("F","S"),("F","T"),("F","early"),("F","r9"),("F","m4"),
             ("F","hard"),("F","no_root"),("F","no_follow"),("F","no_range"),
             ("F","swap_reply"),("local","F"),("local_alt","F")]
    outputs = {a+"-"+b:contrast(records,a,b,names) for a,b in pairs if a in modes and b in modes}
    for mode in sorted(modes):
        outputs[mode] = contrast(records,mode,None,names)
    stats = {}
    for a in arms:
        times = sorted(t for _,r in records for t in r["us"][a])
        total = Counter()
        for _,r in records:
            total.update(r["sources"][a])
        stats[a] = dict(actions=len(times),fallback=sum(r["fallback"][a] for _,r in records),
                        seconds=sum(times)/1e6,sources=dict(total))
    return dict(label=folder.name,groups=len(records),hands_per_arm=sum(j["n"] for j,_ in records),
                source=sha(folder/"manifest.json"),actions=stats,contrasts=outputs)


if __name__=="__main__":
    with queue():
        for name in sys.argv[1:]:
            atomic(REPORTS/(name+".json"),matches(DATA/"dev"/name))
