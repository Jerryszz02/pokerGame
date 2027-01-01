"""Development-only variance and time pilots. Never opens formal streams."""
from collections import Counter, defaultdict
from statistics import mean, variance
from math import ceil
import json
import argparse
from time import perf_counter

from acceptance import TESTS, size, correction
from development import EVAL, SOURCES, setup, dispatch, pack, verify
from train import CELLS
from lab import DATA, DOC, ROOT, queue, atomic, sha
from match_report import read


def pilot(target):
    root = EVAL/f"dev-cost-v2-{target}"
    lab = DATA/"cost-opponents"
    if not (lab/"lab.json").exists():
        pack(lab)
    manifest = verify(lab)
    if manifest["files"]["tools/master/v5/events.gd"]!=sha(ROOT/"tools/master/v5/events.gd"):
        raise ValueError("Outdated cost harness")
    jobs = []
    for mode in ("free","night"):
        for pool in SOURCES[:2]:
            common = setup(["A"],target,["F"],["hard"])
            jobs.append(dict(common,mode=mode,n=4,bb=50,ms=1200,table=False,
                             pool=pool,count=15,split=f"dev-cost-{mode}-{pool}"))
    for pool in ("r9","hard"):
        for depth in (50,100):
            common = setup(["A"],target,["F"],[])
            jobs.append(dict(common,mode="reset",n=2,bb=depth,ms=1200,table=False,
                             pool=pool,count=30,split="dev-cost-direct-"+pool))
    # Match the two policies on fresh disclosed development groups for the
    # M2 variance. The other measurement arms come from the timed screens.
    for n,bb in CELLS:
        for pool in SOURCES:
            common = setup(["A"],target,["F"],["master_v2"])
            jobs.append(dict(common,mode="reset",n=n,bb=bb,ms=1200,table=False,
                             pool=pool,count=12,split="dev-cost-paired-"+pool))
    dispatch(root,jobs,1,"events",3,lab=DATA/"cost-opponents")


def totals(folder):
    manifest = json.loads((folder/"manifest.json").read_text())
    results = []
    for i,j in enumerate(manifest["jobs"]):
        seconds = 0
        for b in range(0,j["count"],manifest["chunk"]):
            mark = json.loads((folder/f"{i:04}-{b:07}.done").read_text())
            seconds += mark["seconds"]
        results.append(seconds/j["count"])
    return results


def wall(folder):
    # Makespan, including startup. Separate interrupted runs by their measured
    # shard intervals instead of charging unrelated queue users for gaps.
    intervals = []
    for file in folder.glob("*.done"):
        item = json.loads(file.read_text())
        end = file.stat().st_mtime
        intervals.append((end-item["seconds"],end))
    total = 0
    last = 0
    for a,b in sorted(intervals):
        total += max(0,b-max(a,last))
        last = max(b,last)
    return total


def bootstrap_cost(tests):
    # Measure the same index+gather+mean operation used by acceptance.interval.
    # Neither the inputs nor the resulting values are formal observations.
    import numpy as np
    rng = np.random.default_rng(47771)
    alpha,draws = correction(2)
    total = 0.0
    samples = []
    for i,test in tests.items():
        count = test["prefix"]
        if count is None:
            return dict(hours=None)
        v = rng.normal(size=count)
        step = max(1,1_000_000//count)
        r = min(10*step,draws)
        rng.integers(count,size=1000)
        start = perf_counter()
        for first in range(0,r,step):
            n = min(step,r-first)
            v[rng.integers(count,size=(n,count))].mean(axis=1)
        elapsed = perf_counter()-start
        secs = elapsed*draws/r*2*test["cells"]
        samples.append(dict(id=i,measured_draws=r,seconds=elapsed,projected=secs))
        total += secs
    start = perf_counter()
    np.quantile(rng.standard_t(29,draws),[alpha,.025,.975,1-alpha],method="inverted_cdf")
    overhead = 2*len(tests)*(perf_counter()-start)
    return dict(hours=(total+overhead)/3600,synthetic=True,draws=draws,alpha=alpha,
                repeated_kernel=samples,quantile_allowance_seconds=overhead)


def risk_cost():
    path = DOC/"pricing.json"
    if not path.exists():
        return dict(hours=None)
    raw = json.loads(path.read_text())
    target = sum(v["expected"] for v in raw["counts"].values())
    observed = sum(v["completed"] for v in raw["counts"].values())
    runtime = raw["full_population_worker_cost"]
    # One decision in each cell is a noisy pilot until there are enough
    # uniformly shuffled observations to estimate each cell separately.
    if runtime:
        projected = sum(v["seconds"] for v in runtime.values())
        se = sum(v["se"]**2 for v in runtime.values())**.5
        sample = sum(v["n"] for v in runtime.values())
    elif observed==10 and sum(raw["worker_seconds"].values())>0:
        projected = sum(raw["worker_seconds"].values())*target/observed
        se = None
        sample = observed
    else:
        return dict(hours=None)
    return dict(hours=projected/12/3600,estimated_worker_seconds=projected,se_worker_seconds=se,
                completed=observed,extrapolation_points=sample,target=target,workers=12,
                all_priced=raw["complete"],evidence=sha(path))


def project(target):
    cells = defaultdict(lambda:defaultdict(list))
    pilots = EVAL/f"dev-cost-v2-{target}"
    duration = defaultdict(list)
    early = defaultdict(list)
    exceptions = Counter()
    lengths = defaultdict(list)
    startup = dict()
    pilot_manifest = json.loads((pilots/"manifest.json").read_text())
    for j,seconds in zip(pilot_manifest["jobs"],totals(pilots),strict=True):
        startup[j["n"],j["bb"],j["split"]] = seconds
    for j,r in read(pilots):
        exceptions.update(r["exceptions"])
        if any(len(values)!=j["n"] for values in r["lengths"].values()):
            raise ValueError("Incomplete tournament group")
        mode = j["mode"]
        val = r["scores"]
        if mode in ("free","night"):
            i = 7 if mode=="free" else 8
            key = mode
            delta = val["A-F"]-val["hard"]
            early[mode].append(r["eliminated"])
            for arm,values in r["lengths"].items():
                lengths[mode+"/"+arm].extend(values)
        elif "direct" in j["split"]:
            i = 6 if j["pool"]=="hard" else 19
            key = j["bb"]
            delta = val["A-F"]
        else:
            i = 3
            key = (j["n"],j["bb"],j["pool"])
            delta = val["A-F"]-val["master_v2"]
        cells[i][key].append(delta)
        duration[i].append(startup[j["n"],j["bb"],j["split"]])
    measured = {}
    for exam in ("qualify","equal","table"):
        folder = EVAL/f"dev-{exam}-{target}-screen"
        measured[exam] = mean(totals(folder))
        for j,r in read(folder):
            key = (j["n"],j["bb"],j["pool"],j.get("style",""))
            val = r["scores"]
            f = val["A-F"]
            c,u = f-val["hard"],f-val["r9"]
            if exam=="qualify":
                for i,x in ((1,c),(9,u),(14,f-val["S"])):
                    cells[i][key].append(x)
                if j["n"]>2:
                    cells[11][key].append(u)
                if j["pool"] in SOURCES[2:]:
                    cells[4][key].append(c)
                    cells[13][key].append(u)
                cells[15+SOURCES.index(j["pool"])][key].append(f)
            else:
                a,b = (5,12) if exam=="equal" else (2,10)
                cells[a][key].append(c)
                cells[b][key].append(u)
    tests = {}
    for i,(_,k,e,*_) in enumerate(TESTS,1):
        scales = [variance(v) for v in cells[i].values()]
        if len(scales)!=k:
            raise ValueError("Incomplete proxy design "+str(i))
        tests[i] = dict(label=TESTS[i-1][0],prefix=size(i,scales) if sum(scales)>0 else None,groups=sum(map(len,cells[i].values())),
                        variance=mean(scales),zero_strata=scales.count(0),cells=k,precision=e,
                        by_stratum={str(key):variance(v) for key,v in cells[i].items()})
    def combined(ids,k,seconds):
        ns = [tests[i]["prefix"] for i in ids]
        if None in ns:
            return dict(hours=None)
        # A common physical deck prefix. Each primary contrast still uses
        # exactly its registered number of complete rotations per cell.
        return dict(seconds_per_group=seconds,groups=2*k*max(ns),
                    hours=2*k*max(ns)*seconds/3600)
    planning = dict(
        single=combined([1,3,4,9,11,13,14,15,16,17,18],40,measured["qualify"]+mean(duration[3])),
        table=combined([2,10],6,measured["table"]),
        equal=combined([5,12],40,measured["equal"]),
        duel_c4=combined([6],2,mean(duration[6])),
        duel_r9=combined([19],2,mean(duration[19])),
        free=combined([7],1,mean(duration[7])),
        night=combined([8],1,mean(duration[8])))
    base = EVAL/f"challenge-{target}"
    for label,places in dict(
            challenge_fit=[base/"training",base/"selection"],
            challenge_cross=[base/"styles",base/"cross"],
            reliability=[EVAL.parent/"banks"/f"{k}-{target}" for k in ("latency","hidden")],
            support=[DATA/"banks"/f"coverage-{target}",DATA/"banks"/f"forecast-{target}-all"],
            decisions=[DATA/"banks"/f"{n}-{bb}"/stage for n,bb in CELLS
                       for stage in ("natural","flop","turn","river") if
                       (DATA/"banks"/f"{n}-{bb}"/stage/"manifest.json").exists()]
            ).items():
        if not all((p/"manifest.json").exists() for p in places):
            planning[label] = dict(hours=None)
            continue
        for path in places:
            totals(path)
        planning[label] = dict(hours=sum(map(wall,places))/3600)
    planning["risk"] = risk_cost()
    planning["statistics"] = bootstrap_cost(tests)
    export = DATA/"play"/f"evidence-A-{target}"/"export.cost"
    seconds = json.loads(export.read_text())["seconds"]
    planning["delivery"] = dict(hours=seconds/3600+8,measured_export=seconds,
                                assumed_review_hours=8)
    # Deliberately separate approximate costs for the old-roster study.
    # The common M2 pilot contains two players on identical rotations.
    four = mean(value for (n,d,k),value in startup.items()
                if n==4 and d==50 and k.startswith("dev-cost-paired-"))/2
    direct = 60*(mean(duration[6])+mean(duration[19]))*2
    rerank = dict(initial_per_version=240*four/3600,
        pressure_per_version=180*four/3600,
        multi_per_finalist=2400*mean(duration[3])/2/3600,
        table_per_finalist=720*measured["table"]/3/3600,
        equal_per_finalist=2400*measured["equal"]/10/3600,
        direct_per_finalist=direct/3600)
    known = sum(row["hours"] or 0 for row in planning.values())
    missing = [key for key,row in planning.items() if row["hours"] is None]
    return dict(preregistered=False,authorized=False,round_assumption=2,tests=tests,
          early_eliminations={k:{a:sum(x[a] for x in v) for a in ("A-F","hard")} for k,v in early.items()},
          match_lengths={k:dict(rotations=len(v),hands=sum(v),maximum=max(v)) for k,v in lengths.items()},
          exceptions=exceptions,components=planning,known_hours=known,known_with_reserve=1.2*known,
          old_rerank_hours_separate=rerank,missing=missing,pilot=sha(pilots/"manifest.json"),
          limitations=["Disclosed development proxies only. Family C and D costs and variance unobserved.",
                       "The four development sources stand in for the four cells. No estimate certifies the real roster.",
                       "Equal-time proxy retains all ten development arms, including all three seeds.",
                       "Assume both tournament formats draw from original medium and hard equally.",
                       "Risk extrapolation assumes steady measured speed and 12 occupied slots.",
                       "Old-roster estimates use average cost per arm. Assume 60 groups per pressure source and duel cell.",
                       "Eight hours manual delivery and review are an allowance plus timed export.",
                       "Single seat conservatively charges a second F for the M2 run.",
                       "Identical groups or zero variance cannot establish a result."])


if __name__=="__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("kind",choices=["pilot","report"])
    ap.add_argument("--target",type=int,default=400000)
    args = ap.parse_args()
    with queue():
        if args.kind=="pilot":
            pilot(args.target)
        else:
            atomic(DOC/"cost-proxy.json",project(args.target))
