"""Replay a complete five-style prefix of every timed development stratum."""
import argparse
import json
from pathlib import Path
import os

from batch import run
from report import read
from review_matches import PLAN, verify_schedule
from series import verify_groups
from synthesis import compare, load


def differences(original, replay):
    indexed = {row["stream"]:row for row in original}
    if len(indexed)!=len(original) or len({r["stream"] for r in replay})!=len(replay):
        raise ValueError("Duplicate replay source")
    changes = []
    for new in replay:
        row = indexed[new["stream"]]
        if row["table"]!=new["table"] or set(row["scores"]) | {"r2"} != set(new["scores"]):
            raise ValueError("Mismatched replay design")
        for arm in row["scores"]:
            fields = [key for key in ("trace","scores","fallback") if row[key][arm]!=new[key][arm]]
            if len(row["us"][arm])!=len(new["us"][arm]):
                fields.append("decision_count")
            if fields:
                changes.append([row["stream"],arm,fields])
    return changes


def repeat(root, deadline):
    import numpy as np
    plan = json.loads(PLAN.read_text())
    runtime = json.loads((Path(os.environ["M3_LAB"]) / "lab.json").read_text())
    rng = np.random.default_rng(171217)
    result = dict(scope="fixed-work development replay",count_per_batch_per_cell=5,grids={})
    for mode in ("single","table","equal"):
        original = root / ("final-review-" + mode)
        design = verify_schedule(original,plan,mode)
        before = json.loads((original / "manifest.json").read_text())["sources"]
        if any(runtime["sources"].get(k)!=v for k,v in before.items()):
            raise ValueError("Changed source from the timed run")
        jobs = [dict(j,ms=-1,count=5,controls=j["controls"]+["r2"]) for j in design]
        folder = root / ("fixed-prefix-" + mode)
        run(folder,dict(entry="paired_trace",jobs=jobs),deadline,5)
        timed, _ = read(original)
        verify_groups(timed,design)
        fixed, source = load(folder)
        changes = differences(timed,fixed)
        item = dict(source=source,hands=sum(int(r["stream"].split("/")[1]) for r in fixed),
                    changes=changes,r2_fallback=sum(r["fallback"]["r2"] for r in fixed))
        item["candidate_vs_r2"] = compare(fixed,"candidate","r2",rng)
        result["grids"][mode] = item
        print(mode, item["hands"], "hands per arm,",len(changes),"changed groups/arms", flush=True)
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root",type=Path)
    parser.add_argument("--deadline",type=float,required=True)
    args = parser.parse_args()
    summary = repeat(args.root.resolve(),args.deadline)
    (args.root / "fixed-prefix.json").write_text(json.dumps(summary,indent=2)+"\n")
    if any(g["changes"] for g in summary["grids"].values()):
        raise SystemExit("Unexplained replay changes")
