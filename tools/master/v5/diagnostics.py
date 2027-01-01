"""Run independent development predictions and counterfactual pricing."""
import argparse
from collections import Counter, defaultdict
import json
from math import sqrt
from statistics import mean, median, variance
from banks import BASE, CELLS, STREETS
from development import setup, dispatch, book
from lab import DOC, atomic, queue, sha
from match_report import read

REFS = ("peer","legacy_hard","hard")


def plan(target, kind, limit):
    # The B policy that generated the bank also supplies the observed replies.
    if kind=="forecast":
        common = dict(books={"subject":book("A",target),"peer":book("B",target)})
    else:
        common = setup(["A","B","C"],target,["U","T","S","F","local"],["hard","r9","master_v2"])
        common["books"]["peer"] = book("B",target)
    tasks = []
    for n,bb in CELLS:
        p = BASE/f"{n}-{bb}"
        lock = json.loads((p/"lock.json").read_text())
        if lock["target"]!=target or lock["policy"]!="B" or lock["sha"]!=sha(p/"bank.jsonl"):
            raise ValueError("Unverified bank")
        count = lock["count"] if kind=="risk" else 1000
        tasks.append(dict(common,bank=str(p/"bank.jsonl"),sha=lock["sha"],ms=-1,
                          n=n,bb=bb,count=min(limit,count) if limit else count,worlds=96))
    return tasks


def calibration(folder):
    groups = defaultdict(list)
    families = defaultdict(list)
    folded = defaultdict(list)
    ids = set()
    for j,r in read(folder):
        ids.add(r["tag"])
        groups["all"].append(r)
        groups[r["street"]].append(r)
        families[r["hand"]].append(r)
        for hand,loss,prob in r["folded"]:
            folded[hand].append((loss,prob))
    def stats(items):
        return {k:dict(n=len(v),holding=mean(x["holding_brier"] for x in v),
                   action=mean(x["action_brier"] for x in v),size_bb=mean(x["size_error_bb"] for x in v),
                   ess=mean(x["ess"] for x in v),fallback=sum(x["range_fallback"] for x in v),
                   no_table=sum(x["no_table"] for x in v)) for k,v in items.items()}
    return dict(roots=len(ids),groups=stats(groups),hands=stats(families),
                folded={k:dict(n=len(v),brier=mean(x[0] for x in v),truth_mass=mean(x[1] for x in v))
                        for k,v in folded.items()})


def estimate(values):
    # Each independent deal is a cluster. The natural estimator uses
    # inverse point-selection probabilities, not one vote per street.
    weights = sum(w for w,x in values)
    m = sum(w*x for w,x in values)/weights
    n = len(values)
    se = sqrt(n/(n-1)*sum((w*(x-m))**2 for w,x in values))/weights if n>1 else None
    return dict(n=n,mean=m,interval=[m-1.96*se,m+1.96*se] if se else None)


def score(folder):
    parts = [read(folder/ref) for ref in REFS]
    return score_trios(zip(*parts,strict=True))


def score_trios(trios,masked=False):
    values = defaultdict(lambda:defaultdict(list))
    tally = Counter()
    for entry in trios:
        trio,mask = entry if masked else (entry,None)
        if len(trio)!=len(REFS):
            raise ValueError("Missing response policy")
        j,r = trio[0]
        if len({s["tag"] for _,s in trio})!=1 or any(
                t["ref"]!=ref or s["worlds_per_half"]!=96 or s["assumption"]!=ref
                or s["actions"]!=r["actions"] or s["moves"]!=r["moves"]
                or s["extra_arms"]!=r["extra_arms"] or set(s["losses"])!=set(j["arms"])
                for ref,(t,s) in zip(REFS,trio)):
            raise ValueError("Misaligned scoring worlds")
        cell = f'{j["n"]}-{j["bb"]}'
        tally[cell] += 1
        for t,s in list(trio)+[(dict(ref="pooled"),None)]:
            losses = s["losses"] if s else {arm:mean(row["losses"][arm] for _,row in trio)
                                            for arm in r["losses"]}
            losses = dict(losses)
            losses["F"] = mean(losses[k+"-F"] for k in "ABC")
            losses["T"] = mean(losses[k+"-T"] for k in "ABC")
            losses["local"] = mean(losses[k+"-local"] for k in "ABC")
            for a,b in (("F","S"),("local","F"),("A-F","master_v2"),("A-F","r9")):
                losses[a+" minus "+b] = losses[a]-losses[b]
            for k in ["natural","high","extra_high"]:
                if not r[k]:
                    continue
                if mask is not None:
                    key = {"natural":"natural_prefix","high":"reference_prefix","extra_high":"additional_prefix"}[k]
                    if not mask[key]:
                        continue
                weight = r["opportunities"] if k=="natural" else 1
                for arm,x in losses.items():
                    values[cell+"/"+t["ref"]+"/"+k][arm].append((weight,x))
    data = {key:{a:estimate(items) for a,items in arms.items()} for key,arms in values.items()}
    improvements = {}
    for a,b in (("F","S"),("local","F"),("A-F","master_v2"),("A-F","r9")):
        ratios = {}
        for n,bb in CELLS:
            k = f"{n}-{bb}"
            block = data.get(k+"/pooled/high",{})
            ref = block.get(b,{})
            ci = ref.get("interval")
            ratios[k] = 1-block[a]["mean"]/ref["mean"] if ci and ci[0]>0 else None
        ok = all(x is not None for x in ratios.values())
        improvements[a+" vs "+b] = dict(cells=ratios,median=median(ratios.values()) if ok else None)
    return dict(roots=tally,loss=data,relative=improvements)


def run(kind,target,width,limit):
    tasks = plan(target,kind,limit)
    folder = BASE/f"{kind}-{target}-{limit or 'all'}"
    if kind=="forecast":
        dispatch(folder,tasks,width,"forecast",50)
        result = calibration(folder)
    else:
        for ref in REFS:
            dispatch(folder/ref,[dict(x,ref=ref) for x in tasks],width,"risk",min(limit or 4,4))
        result = score(folder)
    atomic(DOC/(folder.name+".json"),dict(result,pilot=bool(limit)))


if __name__=="__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("kind",choices=["forecast","risk"])
    ap.add_argument("--width",type=int,default=12)
    ap.add_argument("--target",type=int,default=400000)
    ap.add_argument("--limit",type=int,default=0)
    args = ap.parse_args()
    with queue():
        run(args.kind,args.target,args.width,args.limit)
