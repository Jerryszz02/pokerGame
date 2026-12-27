"""Compact completed development evidence. Never read an unfinished score."""
from pathlib import Path
import argparse
import json
from batch import digest
from report import read, report


def save(folder,name,data):
    # JSONL keeps one searchable item per method/cell rather than long float arrays.
    with (folder/(name+".jsonl")).open("w") as f:
        for item in data:
            f.write(json.dumps(item,sort_keys=True,separators=(",",":"))+"\n")


def collect(root,folder,through):
    folder.mkdir(parents=True,exist_ok=True)
    baseline = {"points_sha256":digest(root/"points.jsonl")}
    for name in ("reference","mixed","hidden1","forecast","resource","table1-loss","r1-loss",
                 "r1-single","r1-table","hu-late"):
        rows,seconds = read(root/name)
        baseline[name] = {"rows":len(rows),"worker_seconds":seconds,
                          "shards":[digest(p) for p in sorted((root/name).glob("*.jsonl"))]}
    (folder/"checksums.json").write_text(json.dumps(baseline,indent=2)+"\n")
    items = []
    for name in ("mixed","r1-loss","hu-late","table1-loss"):
        stats = json.loads((root/name/"summary.json").read_text())
        for group in ("high","natural","stress","new"):
            for arm,v in stats[group].items():
                if arm=="n":
                    continue
                items.append(dict(run=name,subset=group,n=stats[group]["n"],arm=arm,
                    estimates={k:v[k] for k in ("pooled","-0.09","0.0","0.09","vs_hard","vs_master_v2") if k in v},
                    errors=v.get("realized_errors",v.get("errors")),worst=v["worst"]))
    save(folder,"loss",items)
    paired = []
    for name in ("r1-single","r1-table","table1-base","table1-paired","resource"):
        stats = json.loads((root/name/"summary.json").read_text())
        for split,v in stats.items():
            if not isinstance(v,dict):
                continue
            for arm,r in v.items():
                if arm=="groups":
                    continue
                paired.append(dict(run=name,split=split,groups=v["groups"],arm=arm,
                      metrics={k:z for k,z in r.items() if not k.startswith("vs_") or k in
                            ("vs_hard","vs_anchor","vs_search","vs_prior","vs_master_v2")}))
    save(folder,"paired",paired)
    raw = {"hidden":report(root/"hidden1")}
    for path in ("forecast/summary","table1-summary","counter1-report","precision","learn/curves"):
        raw[path] = json.loads((root/(path+".json")).read_text())
    (folder/"studies.json").write_text(json.dumps(raw,indent=2,sort_keys=True)+"\n")
    rounds = []
    for j in range(2,through+1):
        data = json.loads((root/f"r{j}-review.json").read_text())
        for key,v in data.items():
            v["worst"] = v.pop("diagnostics")["worst"][:3]
            rounds.append(dict(version=j,arm=key,**v))
    save(folder,"rounds",rounds)


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("folder",type=Path)
    p.add_argument("--through",type=int,required=True)
    args=p.parse_args()
    collect(args.root,args.folder,args.through)
