"""Lock point denominators before evaluating any candidate."""
from collections import Counter, defaultdict
import json
from pathlib import Path
import argparse
from math import ceil
from lab import DATA, DOC, queue, sha, atomic
from train import CELLS, pinned
from development import dispatch, setup, book
from match_report import read

BASE = DATA/"banks"
STREETS = ["preflop","flop","turn","river"]


def bank_job(n,bb,split,policy,target,count,street=""):
    return dict(n=n,bb=bb,split=split,books={"pilot":book(policy,target)},policy="pilot",
                reference=True,ms=-1,count=count,street=street)


def collect(folder, label, job, width):
    dest = folder/label
    dispatch(dest,[job],width,"points",50)
    return [r for _,r in read(dest)]


def lock_cell(n,bb,width,policy,target):
    path = BASE/f"{n}-{bb}"
    if (path/"lock.json").exists():
        lock = json.loads((path/"lock.json").read_text())
        if lock["target"]!=target or lock["policy"]!=policy or sha(path/"bank.jsonl")!=lock["sha"]:
            raise ValueError("Changed bank")
        return
    natural = collect(path,"natural",bank_job(n,bb,"natural",policy,target,3000),width)
    seen = Counter(r["street"] for r in natural)
    rows = list(natural)
    for street in STREETS:
        need = 500-seen[street]
        if need>0:
            extra = bank_job(n,bb,"extra-"+street,policy,target,need,street)
            rows.extend(collect(path,street,extra,width))
    high = [r for r in rows if r["high"]]
    for trial in range(20):
        if len(high)>=1000:
            break
        label = f"risk-{trial}"
        more = collect(path,label,bank_job(n,bb,label,policy,target,1000),width)
        additions = [r for r in more if r["high"]][:1000-len(high)]
        for r in additions:
            r["natural"] = False
        rows.extend(additions)
        high.extend(additions)
    if len(high)<1000 or len({r["tag"] for r in rows})!=len(rows):
        raise ValueError("Insufficient independent points")
    out = path/"bank.jsonl"
    out.write_text("".join(json.dumps(r,sort_keys=True)+"\n" for r in rows))
    lock = dict(sha=sha(out),policy=policy,target=target,count=len(rows),natural=len(natural),
                natural_by_street=dict(seen),costly=len(high),overlap=sum(r["high"] for r in natural))
    pinned(path/"lock.json",lock)
    print(n,bb,lock,flush=True)


def jobs(common,kind):
    rows = []
    for n,bb in CELLS:
        folder = BASE/f"{n}-{bb}"
        lock = json.loads((folder/"lock.json").read_text())
        for ms in ([900,1200] if kind=="latency" else [-1]):
            count = {"latency":2000,"hidden":1000,"coverage":lock["count"],"ablate":lock["count"]}[kind]
            rows.append(dict(common,n=n,bb=bb,ms=ms,hidden=kind=="hidden",split=kind,
                             count=count,sha=lock["sha"],bank=str(folder/"bank.jsonl")))
    return rows


def summarize(folder,kind):
    groups = defaultdict(list)
    for j,row in read(folder):
        cell = f'{j["n"]}-{j["bb"]}-{j["ms"]}'
        for arm,action in row["actions"].items():
            groups[cell,arm].append((row,action))
    out = {}
    for (cell,arm),data in groups.items():
        by = {}
        for name in STREETS+["costly","natural","postflop"]:
            if name=="costly":
                points = [(r,a) for r,a in data if r["high"]]
            else:
                points = [(r,a) for r,a in data if r["natural"] and
                          (name=="natural" or r["street"]==name or name=="postflop" and r["street"]!="preflop")]
            weights = Counter()
            for r,a in points:
                level = a["source"]
                if level=="uniform" and a["worlds"]>0:
                    level = "search"
                weights[level] += 1 if name=="costly" else r["opportunities"]
            total = sum(weights.values())
            by[name] = dict(decisions=len(points),weights=dict(weights),
                table=sum(weights[l] for l in ("fine","middle","coarse"))/total if total else None,
                fine=weights["fine"]/total if total else None)
        latency = sorted(a["us"]/1000 for _,a in data)
        p95,p99 = [latency[ceil(len(data)*q)-1] for q in (.95,.99)]
        forced = sum(a["forced"] for _,a in data)
        unit = dict(count=len(data),p95=p95,p99=p99,forced=forced,coverage=by,
            extra_high=sum(not r["high"] and a["risk"] for r,a in data),
            sources=dict(Counter(a["source"] for _,a in data)),
            search=dict(Counter(a["status"] for _,a in data)))
        if kind=="latency":
            ms = int(cell.split("-")[-1])
            unit["pass"] = len(data)>=2000 and p95<=ms and p99<=1.1*ms and forced/len(data)<=.005
            unit["timeouts"] = sum(x>ms for x in latency)
        out[cell+"/"+arm] = unit
    atomic(DOC/(folder.name+".json"),out)


if __name__=="__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("kind",choices=["bank","coverage","hidden","latency","ablate"])
    ap.add_argument("--target",type=int,default=400000)
    ap.add_argument("--width",type=int,default=8)
    args = ap.parse_args()
    with queue():
        if args.kind=="bank":
            for n,bb in CELLS:
                lock_cell(n,bb,args.width,"B",args.target)
        else:
            modes = ["F","no_root","no_range","no_follow","swap_reply"] if args.kind=="ablate" else ["F"]
            common = setup(list("ABC") if args.kind in ("coverage","ablate") else ["A"],args.target,modes,[])
            folder = BASE/(args.kind+"-"+str(args.target))
            dispatch(folder,jobs(common,args.kind),args.width,"points",50)
            if args.kind in ("coverage","ablate"):
                from coverage_report import report
                report(args.target,args.kind)
            else:
                summarize(folder,args.kind)
