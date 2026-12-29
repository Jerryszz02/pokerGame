"""Independent full-grid development estimates. Never score held-out opponents here."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import statistics as st

from precision import estimate
from report import arena, interval
from series import POOLS, STYLES
from synthesis import load

KNOWN = [*POOLS, "master"]


def paired(rows, mode, rival):
    """Match the primary grid weights using only the four development pools."""
    by_batch = {"a":defaultdict(list),"b":defaultdict(list)}
    table = mode=="table"
    groups = defaultdict(list)
    totals = defaultdict(list)
    expected = ({(4,50,p,s) for p in POOLS[:2] for s in STYLES} if table else
                {(n,bb,p,"all") for n in range(2,7) for bb in (50,100) for p in KNOWN})
    for r in rows:
        label,n,bb,pool,style,_ = r["stream"].split("/")
        key = int(n),int(bb),pool,style if table else "all"
        if key not in expected or table!=r["table"] or label[-1] not in by_batch:
            raise ValueError("Unexpected development cell")
        cell = f"{n}p-{bb}-{style+'-' if table else ''}{pool}"
        diff = r["scores"]["candidate"]-r["scores"][rival]
        groups[key].append(diff)
        by_batch[label[-1]][cell].append(diff)
    if set(groups)!=expected or any(len(b)!=len(expected) for b in by_batch.values()):
        raise ValueError("Incomplete development grid")
    stats = estimate(list(by_batch.values()),2)
    details = {}
    for (n,bb,pool,style),values in sorted(groups.items()):
        key = "/".join(map(str,(n,bb,pool,style)))
        details[key] = interval(values)
        avg = st.mean(values)
        totals[pool].append(avg)
        if not table:
            totals["heads_up" if n==2 else "multi"].append(avg)
            totals[str(bb)+"BB"].append(avg)
            if n==4 and bb==50:
                totals["default"].append(avg)
            for removed in KNOWN:
                if pool!=removed:
                    totals["without-"+removed].append(avg)
    stats["by_group"] = {k:round(st.mean(v),3) for k,v in totals.items()}
    stats["positive_cells"] = sum(st.mean(v)>0 for v in groups.values())
    stats["cells"] = details
    stats["adverse"] = [k for k,v in details.items() if v[2]<0]
    return stats


def inspect(folder, mode):
    rows, source = load(folder)
    lock = json.loads((folder/"manifest.json").read_text())
    jobs = lock["spec"]["jobs"]
    controls = ["hard"] if mode=="equal" else ["hard","master_v2"]
    ms = 900 if mode=="equal" else 1200
    settings = jobs[0]["arms"]
    if set(settings)!={"candidate"} or any(j["arms"]!=settings or j["ms"]!=ms or
                j["controls"]!=controls or not j["split"].startswith("dev-") for j in jobs):
        raise ValueError("Incompatible policies, controls, or clock")
    if lock.get("runtime",{}).get("fixed_only",False):
        raise ValueError("Fixed-work scorer cannot provide timing")
    timing = arena(rows)
    return dict(scope="development",settings=settings,ms=ms,source=source,
                hands_per_policy=sum(int(r["stream"].split("/")[1]) for r in rows),
                groups_per_cell_per_batch=jobs[0]["count"],
                timing={k:{s:timing[k][s] for s in ("n","ms","fallback")} for k in [*controls,"candidate"]},
                paired={k:paired(rows,mode,k) for k in controls})


if __name__=="__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("mode",choices=["single","equal","table"])
    a=p.parse_args()
    result=inspect(a.folder,a.mode)
    (a.folder/"review.json").write_text(json.dumps(result,indent=2)+"\n")
    for rival,x in result["paired"].items():
        print(rival,x["mean"],x["ci95"],x["lower"],x["batches"])
