"""Natural query coverage, frozen inventory misses, and same-point ablations."""
from collections import Counter, defaultdict
from statistics import mean
import json

from banks import STREETS, BASE
from lab import DATA, DOC, queue, sha, atomic
from match_report import read
from train import CELLS

MINIMUM = dict(zip(STREETS,[.95,.80,.70,.60]))


def quantile(rows, index):
    by = sorted((v[index],w) for v,w in rows)
    threshold = sum(w for x,w in by)*.9
    cumulative = 0
    for x,w in by:
        cumulative += w
        if cumulative>=threshold:
            return x
    return None


def score_cell(cell,pairs,inventory,support):
    groups = {}
    variation = []
    for name in STREETS+["costly","postflop","all"]:
        tally = Counter()
        independent = 0
        denom = 0
        oversample = 0
        refused = 0
        unknown = 0
        external = 0
        new = 0
        for r,a in pairs:
            if name=="costly":
                if not r["high"]:
                    continue
                w = 1
            else:
                if not (name==r["street"] or name=="all" or name=="postflop" and r["street"]!="preflop"):
                    continue
                if not r["natural"]:
                    oversample += 1
                    continue
                w = r["opportunities"]
            independent += 1
            denom += w
            level = a["source"]
            if r["high"] and a["lookup"] and not a["strict"]:
                refused += w
                level = "uniform"
            if level=="uniform":
                level = "search" if a["worlds"]>0 else "uniform"
            if not r["high"] and a["risk"]:
                new += w
            tally[level] += w
            idx = cell+"-"+str(STREETS.index(r["street"]))
            if r["key"] not in inventory[idx]:
                external += w
            if name=="all":
                variation.append((support[a["lookup"]] if level in ("coarse","middle","fine") else [1,1],w))
        if not denom:
            raise ValueError("Missing query group")
        groups[name] = dict(n=independent,supplement=oversample,weight=denom,counts=tally,
            table=sum(tally[k] for k in ("fine","middle","coarse"))/denom,
            fine=tally["fine"]/denom,outside_inventory=external/denom,
            lost_strict_support=refused,new_risk_weight=new)
    p90 = [quantile(variation,i) for i in (0,1)]
    passed = (groups["all"]["n"]>=3000 and groups["costly"]["n"]>=1000
              and groups["costly"]["table"]>=.8 and groups["postflop"]["fine"]>=.4
              and max(p90)<=.15 and all(groups[s]["table"]>=MINIMUM[s] and
                  groups[s]["fine"]>=(.8 if s=="preflop" else .2)
                  and groups[s]["n"]+groups[s]["supplement"]>=500 for s in STREETS))
    return dict(groups=groups,p90=p90,passed=passed)


def shifts(pairs):
    result = {}
    for street in STREETS:
        sub = [(a,b) for s,a,b in pairs if s==street]
        if not sub:
            raise ValueError("Missing street")
        result[street] = dict(n=len(sub),
            changed=mean(a["move"]!=b["move"] for a,b in sub),
            variation=mean(sum(abs(x-y) for x,y in zip(a["final"],b["final"],strict=True))/2
                           for a,b in sub),
            searched=mean(b["worlds"]>0 for _,b in sub))
    return result


def report(target,kind):
    folder = BASE/f"{kind}-{target}"
    if kind=="ablate":
        pairs = defaultdict(list)
        for j,r in read(folder):
            for k,b in r["actions"].items():
                seed,mode = k.split("-",1)
                if mode!="F":
                    pairs[k].append((r["street"],r["actions"][seed+"-F"],b))
        atomic(DOC/f"changes-{target}.json",{k:shifts(v) for k,v in pairs.items()})
        return
    file = DATA/"pilot/inventory.json"
    if sha(file)!=json.loads((DOC/"pilot.json").read_text())["digest"]:
        raise ValueError("Changed pilot")
    inventory = {k:set(v["frequent"]+v["costly"]) for k,v in json.loads(file.read_text()).items()}
    bank = defaultdict(list)
    for j,r in read(folder):
        cell = f'{j["n"]}-{j["bb"]}'
        for arm,a in r["actions"].items():
            bank[cell,arm].append((r,a))
    result = {}
    for (cell,arm),pairs in bank.items():
        seed = arm.split("-")[0]
        path = DATA/"play"/f"evidence-{seed}-{target}"/(cell+".jsonl")
        support = {k:tv for k,_,tv in map(json.loads,path.read_text().splitlines())}
        result[cell+"/"+arm] = score_cell(cell,pairs,inventory,support)
    atomic(DOC/f"support-{target}.json",result)
