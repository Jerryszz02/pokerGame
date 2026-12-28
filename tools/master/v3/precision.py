"""Cost and analysis helpers. Inputs are complete paired rotations, never hands."""
from collections import defaultdict
import json
from math import ceil, isfinite
from pathlib import Path
import statistics as st
import sys

from report import read
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from strength_series import alpha, estimate, sample_size


def cost(folder, arm):
    rows,seconds = read(folder)
    single,table = defaultdict(list),defaultdict(list)
    for r in rows:
        label,n,bb,pool,style,_ = r["stream"].split("/")
        target = table if label.endswith("-table") else single
        key = (int(n),int(bb),pool,style if target is table else "")
        target[key].append(r["scores"][arm] - r["scores"]["hard"])
    if len(single)!=30 or len(table)!=6:
        raise ValueError("Need every development proxy cell")
    # A and B use observed development strata. Proxy C by a strong opponent
    # and D by an independent heterogeneous family of the same variance.
    proxy = {}
    for n in range(2,7):
        for bb in (50,100):
            for family,pool in zip("ABCD",["legacy_medium","medium","legacy_hard","medium"]):
                proxy[(n,bb,family)] = single[n,bb,pool,""]
    held = {k:v for k,v in proxy.items() if k[2] in "CD"}
    m2 = defaultdict(list)
    for r in rows:
        label,n,bb,pool,_,_ = r["stream"].split("/")
        if label.endswith("-single"):
            m2[int(n),int(bb),pool].append(r["scores"][arm]-r["scores"]["master_v2"])
    prior = {(n,b,f):m2[n,b,p] for n in range(2,7) for b in (50,100)
             for f,p in zip("ABCD",["legacy_medium","medium","legacy_hard","medium"])}
    mean_seconds = seconds/len(rows)
    report = {"alpha":alpha(2),"pilot_seconds":seconds,"seconds_per_three_arm_group":mean_seconds,
              "pilot_bytes":sum(p.stat().st_size for p in folder.glob("*.jsonl")),
              "cells":{str(k):[len(v),round(st.mean(v),3),round(st.stdev(v),3)]
                       for group in (single,table) for k,v in group.items()}}
    for name,p,t in [("standard",20,10),("original",10,5)]:
        primary = sample_size(proxy,2,p)
        third = sample_size(prior,2,p)
        holdout = sample_size(held,2,p)
        size = max(primary,third,holdout)
        table_size = sample_size(table,2,t)
        # Proxies for unobserved clocks and heads-up play: rerun these pilots
        # before any registration. Cost in single-process hours.
        hu = {(n,b):xs for (n,b,f),xs in proxy.items() if n==2 and f=="C"}
        duel = sample_size(hu,2,t)
        matches = ceil((st.NormalDist().inv_cdf(1-alpha(2))/.02)**2/2)
        groups = {"single":80*size,"table":12*table_size,"equal":80*primary,
                  "duel":4*duel,"free":2*matches,"night":2*matches}
        report[name] = {"single_n":primary,"m2_n":third,"held_n":holdout,
             "per_cell_per_batch":size,"table_n":table_size,"groups":groups,
             "hands_single_all_three":3*320*size,"hands_table_both":2*48*table_size,
             "single_three_hours":round(groups["single"]*mean_seconds/3600,2),
             "table_two_hours":round(groups["table"]*mean_seconds*2/3/3600,2),
             "equal_two_hours":round(groups["equal"]*mean_seconds*2/3/3600,2),
             "duel_hours":round(groups["duel"]*mean_seconds/3/3600,2)}
    return report


def directions(single, table):
    # Labels are e.g. 4p-50-A or medium-Rock. Average each cell first.
    def cells(batches):
        return {k:st.mean(st.mean(b[k]) for b in batches) for k in batches[0]}
    one, full = cells(single),cells(table)
    if set(one)!={f"{n}p-{bb}-{p}" for n in range(2,7) for bb in (50,100) for p in "ABCD"}:
        raise ValueError("Incomplete individual grid")
    if set(full)!={f"{d}-{s}" for d in ("medium","hard") for s in ("Rock","Balanced","CallingStation")}:
        raise ValueError("Incomplete table grid")
    subsets = [[v for k,v in one.items() if k.startswith("2p-")],
               [v for k,v in one.items() if not k.startswith("2p-")],
               [v for k,v in one.items() if k.startswith("4p-50-")]]
    subsets.extend([v for k,v in one.items() if f"-{bb}-" in k] for bb in (50,100))
    subsets.extend([v for k,v in one.items() if not k.endswith(p)] for p in "ABCD")
    subsets.extend([v for k,v in one.items() if k.endswith(p)] for p in "CD")
    subsets.extend([v for k,v in full.items() if k.startswith(d)] for d in ("medium","hard"))
    return all(st.mean(v)>0 for v in subsets) and sum(v>0 for v in full.values())>=4


def gate(matrices, round_id, reliability, clocks, registered):
    """Pass only with complete, paired two-batch matrices for all eight claims."""
    names = ("single","table","m2","held","equal","duel","free","night")
    if set(matrices)!=set(names) or round_id<2:
        raise ValueError("Need one full versioned challenge")
    # These are locked counts per batch per cell, not post hoc estimates.
    required = {"single","table","equal","duel","free","night"}
    if set(registered)!=required or any(type(n) is not int or n<30 for n in registered.values()):
        raise ValueError("Missing registered sample sizes")
    for name in names:
        n = registered["single" if name in ("m2","held") else name]
        parts = matrices[name]
        if (len(parts)!=2 or not parts[0] or set(parts[0])!=set(parts[1])
                or any(len(v)!=n for b in parts for v in b.values())):
            raise ValueError("Wrong batch or registration count for "+name)
    signs = directions(matrices["single"],matrices["table"])
    if matrices["held"] != [{k:v for k,v in b.items() if k.endswith(("-C","-D"))}
                            for b in matrices["single"]]:
        raise ValueError("Held score must be a subset of primary")
    primary = set(matrices["single"][0])
    for name,labels in (("m2",primary),("equal",primary),("duel",{"2p-50-duel","2p-100-duel"}),
                        ("free",{"4p-50-free"}),("night",{"4p-50-night"})):
        if set(matrices[name][0])!=labels:
            raise ValueError("Unexpected matrix cells for "+name)
    stats = {k:estimate(matrices[k],round_id) for k in names}
    for k,m in stats.items():
        target = {"single":40,"table":20}.get(k,0)
        lower = {"duel":-10,"free":-.03,"night":-.03}.get(k,0)
        m["passed"] = bool(m["nondegenerate"] and m["lower"]>lower and
            (k in ("free","night") or (m["mean"]>=target if target else m["mean"]>0))
            and (k not in ("single","table") or min(m["batches"])>0))
    valid = (reliability.get("hidden_swaps",0)>=10000 and
             all(reliability.get(k)==0 for k in ("illegal","leak","balance","corrupt","replay")))
    for limit in (1200,900):
        samples = clocks.get(limit,[])
        if any(not isfinite(t) or t<0 or f not in (0,1) for t,f in samples):
            raise ValueError("Malformed clock sample")
        ms = sorted(t for t,_ in samples)
        valid &= (len(ms)>=2000 and ms[ceil(len(ms)*.95)-1]<=limit and
                  ms[ceil(len(ms)*.99)-1]<=limit*1.1 and
                  sum(f for _,f in samples)/len(ms)<=.005)
    passed = all(stats[k]["passed"] for k in names) and valid and signs
    return {"stats":stats,"passed":bool(passed),"directions":signs,"reliability":bool(valid)}


if __name__ == "__main__":
    print(json.dumps(cost(Path(sys.argv[1]),sys.argv[2]),indent=2))
