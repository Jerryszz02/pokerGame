"""Pair new development decisions with the locked M2/C4 diagnostic measurements."""
import argparse
import json
from pathlib import Path
from batch import run
from report import read, loss


def evaluate(folder,source,arms,deadline):
    rows,_=read(source/"mixed")
    baseline,_=read(source/"r2-loss")
    if len(rows)!=len(baseline):
        raise ValueError("Incomplete mixed reference")
    for r,b in zip(rows,baseline):
        if r["tag"]!=b["tag"] or r["moves"][:len(b["moves"])]!=b["moves"]:
            raise ValueError("Reference mismatch")
        r["actions"]={"hard":r["actions"]["hard"],"master_v2":r["actions"]["master_v2"],
                      "r2":b["actions"]["more"]}
        if "anchored" in r["mixtures"]:
            r["mixtures"]["r2"]=r["mixtures"].pop("anchored")
        r["new_risk"]=["r2"] if "more" in b["new_risk"] else []
    ref=folder.parent/"r2-reference.jsonl"
    content="".join(json.dumps(r,separators=(",",":"))+"\n" for r in rows)
    if not ref.exists():
        ref.write_text(content)
    if ref.read_text()!=content:
        raise ValueError("Changed diagnostic bank")
    spec=dict(arms=arms,bank=str(source/"points.jsonl"),reference=str(ref),count=len(rows))
    run(folder,dict(entry="measure",jobs=[spec]),deadline,32)
    data,elapsed=read(folder)
    output={"seconds":elapsed,"arms":arms}
    for name,group in [("high",[r for r in data if r["high"]]),
                       ("natural",[r for r in data if not r["stress"]]),
                       ("stress",[r for r in data if r["stress"]])]:
        summary=loss(group)
        output[name]=summary
        print(name,{k:summary[k]["pooled"] for k in ["r2",*arms]},flush=True)
    output["new"]={}
    for arm in arms:
        fresh=[r for r in data if arm in r["new_risk"]]
        output["new"][arm]=dict(n=len(fresh),audit=loss(fresh).get(arm),tags=[x["tag"] for x in fresh])
    (folder/"summary.json").write_text(json.dumps(output,indent=2)+"\n")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("source",type=Path)
    p.add_argument("--arms",type=json.loads,required=True)
    p.add_argument("--deadline",type=float,required=True)
    a=p.parse_args()
    evaluate(a.folder.resolve(),a.source.resolve(),a.arms,a.deadline)
