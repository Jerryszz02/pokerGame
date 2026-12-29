"""Independent development counterchecks. Never pool with discovery scores."""
import argparse
from collections import defaultdict
from pathlib import Path
import json
from batch import run
from report import read, interval


def recheck(root, deadline):
    original = json.loads((root/"review.json").read_text())
    if set(original)!={"single","equal","table"}:
        raise ValueError("Wait for the full development review")
    targets = {("table",cell) for cell in original["table"]["hard"]["cells"]}
    frozen = json.loads((root/"counter2-opponents.json").read_text())
    for cell in frozen["frozen"]:
        targets.add(("counter","4/50/"+cell))
    for mode,stats in original.items():
        for other in ("hard","master_v2"):
            if other not in stats:
                continue
            for key,cell in stats[other]["cells"].items():
                if cell["mean"]+1.96*cell["sd"]/cell["n"]**.5<0:
                    targets.add((mode,key))
    # Retain the entire default table strata even if only one looks adverse.
    for pool in ("legacy_medium","legacy_hard","medium"):
        targets.add(("single","4/50/"+pool+"/all"))
    targets.add(("stress","4/200/legacy_medium/all"))
    jobs = []
    for mode,cell in sorted(targets):
        n,bb,pool,style = cell.split("/")
        controls = ["hard"] if mode in ("equal","stress") else ["hard","master_v2"]
        job = dict(split="recheck-"+mode,n=int(n),bb=int(bb),pool=pool,count=10,
                   arms={"candidate":{"samples":73}},controls=controls,table=mode=="table",
                   ms=900 if mode=="equal" else 1200)
        if style!="all":
            job["style"]=style
        jobs.append(job)
    folder = root/"recheck"
    run(folder,dict(entry="compare",jobs=jobs),deadline,5)
    rows,seconds = read(folder)
    cells = defaultdict(list)
    for row in rows:
        label,n,bb,pool,style,_ = row["stream"].split("/")
        key = "/".join((label,n,bb,pool,style if label in ("recheck-table","recheck-counter") else "all"))
        cells[key].append(row["scores"])
    out = {"seconds":seconds,"cells":{}}
    for key,group in cells.items():
        out["cells"][key] = {k:interval([r["candidate"]-r[k] for r in group])
                             for k in group[0] if k!="candidate"}
    (root/"recheck.json").write_text(json.dumps(out,indent=2)+"\n")
    print(out)


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("--deadline",type=float,required=True)
    a=p.parse_args()
    recheck(a.root.resolve(),a.deadline)
