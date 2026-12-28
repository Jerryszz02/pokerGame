"""Compare public decisions across four fresh seeds per high-cost search."""
import argparse
from itertools import combinations
import json
from pathlib import Path
from statistics import mean

from batch import digest, run
from report import interval, read
from seed_audit import align, regret


def examine(root, deadline):
    bank = root / "meas17"
    all_points, _ = read(bank)
    points = [p for p in all_points if p["high"] and "mixed" not in p["mixtures"]]
    reference = json.loads((bank / "manifest.json").read_text())
    job, = reference["spec"]["jobs"]
    original = Path(job["bank"])
    if digest(original) != reference["inputs"][str(original)]:
        raise ValueError("Changed development bank")
    tags = {p["tag"] for p in points}
    lines = [line for line in original.read_text().splitlines() if json.loads(line)["tag"] in tags]
    if [json.loads(line)["tag"] for line in lines] != [p["tag"] for p in points] or len(tags)!=526:
        raise ValueError("Missing high-cost searches")
    subset = root / "strata-points.jsonl"
    subset.write_text("".join(line+"\n" for line in lines))
    arms = job["arms"]
    label, repeats = "dev-strata-repeat", 4
    count = repeats*len(tags)
    jobs = [dict(policy=f"res://scripts/ai/master_v3/{v['policy']}.gd", samples=73, ms=-1,
                 bank=str(subset.resolve()), split=label, count=count) for v in arms.values()]
    folder = root/"strata-repeats"
    run(folder,dict(entry="validation",jobs=jobs),deadline,32)
    records, seconds = read(folder)
    evidence = dict(scope="development", n=len(points), repetitions=repeats, seconds=seconds,
                    manifest=digest(folder/"manifest.json"), bank=digest(subset), arms={})
    values = {}
    for i, arm in enumerate(arms):
        choices = align(points, records[i*count:(i+1)*count], label)
        metrics = values[arm] = {"different":[],"different_type":[],"loss_bb":[]}
        for p in points:
            actions = choices[p["tag"]]
            if len(actions)!=repeats:
                raise ValueError("Incomplete repeated draws")
            pairs = list(combinations(actions,2))
            types = [move["action_type"] for move in p["moves"]]
            metrics["different"].append(mean(x!=y for x,y in pairs))
            metrics["different_type"].append(mean(types[x]!=types[y] for x,y in pairs))
            metrics["loss_bb"].append(mean(mean(regret(p,a)) for a in actions))
    for arm, metrics in values.items():
        result = evidence["arms"][arm] = {k:interval(v) for k,v in metrics.items()}
        if arm != "mixed":
            result["improvement"] = {k:interval([a-b for a,b in zip(values["mixed"][k],v)])
                                     for k,v in metrics.items()}
        print(arm,result)
    return evidence


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root",type=Path)
    parser.add_argument("--deadline",type=float,required=True)
    args = parser.parse_args()
    output = examine(args.root.resolve(),args.deadline)
    (args.root/"strata-study.json").write_text(json.dumps(output,indent=2)+"\n")
