"""Prospective cost only. Recalibrate frozen blind sizes before registration."""
from collections import defaultdict
import json
from pathlib import Path
import statistics as st
import sys
from precision import alpha, sample_size
from report import read


def forecast(root, prefix=""):
    curves = {}
    data = {}
    bytes_per_group = {}
    for mode in ("single","equal","table","endurance"):
        folder = root/(prefix+("review-"+mode if mode!="endurance" else mode))
        rows,seconds = read(folder)
        elapsed = [float(p.read_text()) for p in sorted(folder.glob("*.seconds"))]
        sizes = defaultdict(list)
        for r in rows:
            sizes[r.get("kind",mode)].append(len(json.dumps(r,separators=(",",":")))+1)
        bytes_per_group.update({k:st.mean(v) for k,v in sizes.items()})
        groups = defaultdict(list)
        times = defaultdict(list)
        for i,r in enumerate(rows):
            _,n,bb,pool,style,_ = r["stream"].split("/")
            if mode=="endurance":
                k = r["kind"]
                if k=="stress":
                    continue
                times[k].append(elapsed[i])
                groups[k,int(bb)].append(r["scores"]["candidate"]-r["scores"].get("hard",0))
            elif mode=="table":
                groups[mode,pool,style].append(r["scores"]["candidate"]-r["scores"]["hard"])
            else:
                for other in ("hard","master_v2"):
                    if other in r["scores"]:
                        groups[mode,n,bb,pool,other].append(r["scores"]["candidate"]-r["scores"][other])
        if mode=="endurance":
            for k in times:
                data[k] = ({key:v for key,v in groups.items() if key[0]==k},st.mean(times[k]))
        elif mode=="table":
            data[mode] = (dict(groups),seconds/len(rows))
        else:
            for other in (["hard","master_v2"] if mode=="single" else ["hard"]):
                # Only development proxies enter the variance calculation.
                # The original three-pool pilot reused B3 for D. New pilots
                # with four distinct pools use the observed E3 variance.
                fourth = "master" if any(k[3]=="master" for k in groups) else "medium"
                proxy = {(n,d,family):groups[mode,str(n),str(d),pool,other]
                         for n in range(2,7) for d in (50,100)
                         for family,pool in zip("ABCD",("legacy_medium","medium","legacy_hard",fourth))}
                if other=="master_v2":
                    data["m2"] = (proxy,seconds/len(rows))
                else:
                    data[mode] = (proxy,seconds/len(rows))
                    if mode=="single":
                        data["held"] = ({k:v for k,v in proxy.items() if k[2] in "CD"},0)
    for label,p,t in [("standard",20,10),("original",10,5)]:
        precision = dict(single=p,table=t,m2=p,held=p,equal=p,duel=t,free=.02,night=.02)
        n = {k:sample_size(data[k][0],2,margin) for k,margin in precision.items()}
        shared = max(n[k] for k in ("single","m2","held"))
        groups = {k:2*len(data[k][0])*(shared if k=="single" else n[k])
                  for k in ("single","table","equal","duel","free","night")}
        hours = {k:round(v*data[k][1]/3600,2) for k,v in groups.items()}
        curves[label] = dict(alpha=alpha(2),per_batch_per_cell=n,shared_single=shared,groups=groups,
            estimated_jsonl_mib=round(sum(v*bytes_per_group[k] for k,v in groups.items())/2**20,1),
            hours=hours,total_hours=round(sum(hours.values()),2),
            single_hands_three_arms=groups["single"]*4*3,table_hands_three_arms=groups["table"]*4*3)
    return curves


if __name__=="__main__":
    print(json.dumps(forecast(Path(sys.argv[1]),*sys.argv[2:]),indent=2))
