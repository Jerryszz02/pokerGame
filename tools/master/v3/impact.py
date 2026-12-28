"""Reconcile paired returns and variance with the first divergent public action."""
import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path
import statistics as st

from synthesis import load


def kind(action):
    if action[8]:
        return "shove" if action[3]==action[6] else "raise"
    return "call" if action[3] else action[2]


def account(rows, arm, control, *, partition=None):
    """Optional attribution can also inspect public replies to the control after divergence."""
    strata = defaultdict(list)
    counts = Counter()
    hands = 0
    groups = {"swing/","street/","action/"}
    for row in rows:
        batch,n,bb,pool,style,_=row["stream"].split("/")
        if any(len(row["trace"][k])!=int(n) for k in (arm,control)):
            raise ValueError("Incomplete rotation")
        pairs = zip(row["trace"][arm],row["trace"][control])
        values = Counter()
        hands += int(n)
        for (x,a),(y,b) in pairs:
            if a==b:
                if x!=y:
                    raise ValueError("Inconsistent settlement")
                continue
            first = next(((i,ea,eb) for i,(ea,eb) in enumerate(zip(a,b)) if ea!=eb),None)
            if first is None:
                raise ValueError("Missing first divergent action")
            i,ea,eb = first
            if ea[:2]!=eb[:2] or ea[4:8]!=eb[4:8] or (ea[0]==0)==row["table"]:
                raise ValueError("Unpaired public decision")
            # Hand net is already signed for the fixed seat on table grids.
            swing = (x-y)/20
            band = "buy_in" if abs(swing)>=int(bb) else ("20_to_buy_in" if abs(swing)>=20 else "below_20")
            keys = ["all","swing/"+band,"street/"+ea[1],"action/"+ea[1]+"/"+kind(eb)+">"+kind(ea)]
            if partition:
                for group, label in partition(a[:i],ea,eb,b[i+1:]).items():
                    groups.add(group+"/")
                    keys.append(group+"/"+label)
            for k in keys:
                counts[k]+=1
                values[k]+=swing*100/int(n)
        if abs(values["all"]-(row["scores"][arm]-row["scores"][control]))>1e-5:
            raise ValueError("Unreconciled public attribution")
        strata[batch,n,bb,pool,style if row["table"] else "all"].append(values)
    if not strata or min(map(len,strata.values()))<2:
        raise ValueError("Need independent rotations in each stratum")
    result = {}
    m = len(strata)
    for key in sorted(counts):
        means, variances, covariance = [],[],[]
        for block in strata.values():
            x = [v[key] for v in block]
            y = [v["all"] for v in block]
            means.append(st.mean(x))
            variances.append(st.variance(x)/len(x))
            avg_y = st.mean(y)
            covariance.append(sum((a-means[-1])*(b-avg_y) for a,b in zip(x,y))/(len(x)*(len(x)-1)))
        mean = st.mean(means)
        radius = 1.96*math.sqrt(sum(variances))/m
        result[key]=dict(hands=counts[key],mean=mean,ci95=[mean-radius,mean+radius],cov=sum(covariance)/m**2)
    if not result:
        return dict(hands=hands,groups=len(rows),strata=m,breakdown={})
    variance=result["all"]["cov"]
    for group in groups:
        subset = [v for k,v in result.items() if k.startswith(group)]
        for field in ("hands","mean","cov"):
            if not math.isclose(sum(v[field] for v in subset),result["all"][field],abs_tol=1e-7):
                raise ValueError("Incomplete first-action partition")
    for v in result.values():
        cov = v.pop("cov")
        v["variance_share"] = round(cov/variance,6) if variance else None
        v["mean"] = round(v["mean"],3)
        v["ci95"] = [round(x,3) for x in v["ci95"]]
    return dict(hands=hands,groups=len(rows),strata=m,breakdown=result)


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("output",type=Path)
    p.add_argument("--arm",default="candidate")
    p.add_argument("--control",default="hard")
    a=p.parse_args()
    data,source=load(a.folder)
    out=dict(source=source,arm=a.arm,control=a.control)
    for mode, flag in (("single",False),("table",True)):
        part=[r for r in data if r["table"]==flag]
        if part:
            section=out[mode]=account(part,a.arm,a.control)
            print(mode,{k:v for k,v in section["breakdown"].items() if k=="all" or k.startswith("swing/")})
    a.output.write_text(json.dumps(out,indent=2)+"\n")
