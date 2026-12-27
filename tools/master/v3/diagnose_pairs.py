"""Attribute each result once, at the first divergent public choice."""
from collections import defaultdict, Counter
import argparse
import json
from pathlib import Path
import statistics as st

from batch import run
from report import read, interval


def replay(root, source, deadline):
    """Only replay completed development grids, using their exact stream keys."""
    for mode in ("table", "single"):
        original = source / ("review-" + mode)
        jobs = json.loads((original / "manifest.json").read_text())["spec"]["jobs"]
        specs = []
        for job in jobs:
            if not job["split"].startswith("review-"):
                raise ValueError("Development replays only")
            specs.append(dict(job, ms=-1, controls=["hard","r2"], arms={}))
        folder = root / ("diagnose-" + mode)
        run(folder,dict(entry="paired_trace", jobs=specs),deadline,4)
        rows,_ = read(folder)
        old = {r["stream"]:r for r in read(original)[0]}
        mismatches = [r["stream"] for r in rows if any(abs(r["scores"][new] -
                      old[r["stream"]]["scores"][arm])>1e-5
                      for new,arm in (("r2","candidate"),("hard","hard")))]
        result = describe(rows,"r2","hard")
        result["unequal_fixed_vs_timed"] = mismatches
        (root / ("diagnosis-" + mode + ".json")).write_text(json.dumps(result,indent=2)+"\n")
        print(mode, len(rows),len(mismatches),result["streets"],flush=True)


def describe(rows, arm, base):
    contributions = defaultdict(dict)
    hands = Counter()
    groups = defaultdict(list)
    outliers = []
    total = 0
    kinds = Counter()
    for r in rows:
        stream = r["stream"]
        a,b = r["trace"][arm],r["trace"][base]
        assert len(a)==len(b)
        calc = 0
        for k,((net_a,pa),(net_b,pb)) in enumerate(zip(a,b)):
            total+=1
            delta = (net_a-net_b)*5/len(a)
            calc += delta
            if pa == pb:
                if delta:
                    raise ValueError("Identical choices must settle identically")
                continue
            ix = next(i for i,(x,y) in enumerate(zip(pa,pb)) if x!=y)
            x,y = pa[ix],pb[ix]
            if x[:2]!=y[:2] or x[4:8]!=y[4:8] or (x[0]==0)==r["table"]:
                raise ValueError("Changed control or mismatched state")
            def action(row):
                if not row[8]:
                    return "check" if not row[3] and row[2]=="check" else ("fold" if row[2]=="fold" else "call")
                return "shove" if row[3]==row[6] else "raise"
            label = x[1] + "/" + action(y) + ">" + action(x)
            if action(x)==action(y):
                label += "+" if x[3]>y[3] else "-"
            facing = "free" if not x[4] else ("all" if x[4]>=x[6] else ("big" if x[4]*2>=x[5] or x[4]>=120 else "small"))
            kinds["changed"]+=1
            categories = ["streets/"+x[1],"moves/"+label,"price/"+x[1]+"/"+facing,
                          "active/"+x[1]+"/"+str(x[7])]
            for category in categories:
                hands[category]+=1
                scores=contributions[category]
                scores[stream]=scores.get(stream,0)+delta
            if abs(net_a-net_b)>=400:
                outliers.append((round((net_a-net_b)/20,2),stream,k,ix,label,x[3:8],y[3]))
        if abs(calc-(r["scores"][arm]-r["scores"][base]))>1e-5:
            raise ValueError("Pair does not reconcile")
        groups[stream].append(calc)
    result = dict(hands=total,changed=kinds["changed"],rotation_delta=interval([sum(g) for g in groups.values()]),
                  worst=sorted(outliers)[:15],best=sorted(outliers,reverse=True)[:15])
    for category,values in sorted(contributions.items(),key=lambda item:sum(item[1].values())):
        name,key=category.split("/",1)
        result.setdefault(name,{})[key] = [hands[category],*interval([values.get(s,0) for s in groups])]
    return result


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("source",type=Path)
    p.add_argument("--deadline",type=float,required=True)
    a=p.parse_args()
    replay(a.folder.resolve(),a.source.resolve(),a.deadline)
