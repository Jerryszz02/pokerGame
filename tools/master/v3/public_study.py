"""Fit on complete development sessions and audit on different complete sessions."""
import argparse
import json
from collections import defaultdict
from pathlib import Path
from batch import digest, run
from report import read, interval


def make_bank(source, path, label):
    rows, cost = read(source)
    tables = [r["table"] for r in rows]
    if not all(t.startswith("public-"+label+"-") for t in tables) or len(tables) != len(set(tables)):
        raise ValueError("Expected distinct development tables from the correct split")
    for r in rows:
        if set(r) != {"table", "n", "bb", "hands", "switch"} or len(r["hands"]) != 20:
            raise ValueError("Invalid transition stream")
    content = "".join(json.dumps(r,separators=(",",":"))+"\n" for r in rows)
    if path.exists() and content != path.read_text():
        raise ValueError("Changed sessions")
    path.write_text(content)
    return set(tables), cost


def metrics(group):
    n = sum(len(rows) for rows in group)
    result = {"actions": n, "tables": len(group)}
    for j, key in enumerate(["response", "holding", "with_sizes"]):
        sums = [[sum(r[3+k][j] for r in rows) for k in range(3)] for rows in group]
        total = [sum(col) for col in zip(*sums)]
        means = [v/n for v in total]
        # Ratios weight actions. Estimate uncertainty with complete tables as
        # independent clusters, including variation in their number of actions.
        gains = []
        for a,b in [(0,1),(0,2),(1,2)]:
            ratio = total[b]/total[a]
            influences = [(1-ratio)+(ratio*row[a]-row[b])*len(sums)/total[a] for row in sums]
            gains.append(interval([100*x for x in influences]))
        result[key] = dict(scores=means, hand_vs_none=gains[0],
                           table_vs_none=gains[1], table_vs_hand=gains[2])
    return result


def summarize(rows):
    groups = defaultdict(list)
    for r in rows:
        parts = defaultdict(list)
        for action in r["scores"]:
            h, street, target, *scores = action
            if len(scores)!=3 or any(len(s)!=3 or any(not 0<=v<=2.000001 for v in s) for s in scores):
                raise ValueError("Invalid predictions")
            parts["overall"].append(action)
            parts[street].append(action)
            parts["early" if h<10 else "late"].append(action)
            if h>=10:
                parts["switch" if r["switch"] else "unchanged"].append(action)
            if r["switch"] and 10<=h<13:
                parts["first_three_after_switch"].append(action)
        for name, actions in parts.items():
            groups[name].append(actions)
    return {k:metrics(g) for k,g in groups.items()}


def evaluate(root, target, deadline):
    target.mkdir(parents=True, exist_ok=True)
    train = target/"train.jsonl"
    review = target/"review.jsonl"
    fit_ids, fit_s = make_bank(root/"response-fit",train,"fit")
    job = dict(mode="fit",epochs=6,bank=str(train),count=1)
    run(target/"fit",dict(entry="response_audit",jobs=[job]),deadline,1)
    [model], seconds = read(target/"fit")
    reference = target/"fit"/"000-000000.jsonl"
    checksum = digest(reference)
    review_ids, review_s = make_bank(root/"response-review",review,"review")
    if review_ids & fit_ids:
        raise ValueError("Overlapping tables")
    job = dict(mode="score",bank=str(review),reference=str(reference),checksum=checksum,
               count=len(review_ids))
    run(target/"score",dict(entry="response_audit",jobs=[job]),deadline,4)
    rows, audit_s = read(target/"score")
    if {r["table"] for r in rows}!=review_ids:
        raise ValueError("Missing review tables")
    data = summarize(rows)
    if data["overall"]["actions"] < 10000:
        raise ValueError("Incomplete development response sample")
    data["train"] = {k:v for k,v in model.items() if k!="weights"}
    data["checksum"] = checksum
    data["seconds"] = dict(generate_fit=fit_s,fit=seconds,generate_review=review_s,audit=audit_s)
    (target/"summary.json").write_text(json.dumps(data,indent=2)+"\n")
    print(data["train"],data["overall"],flush=True)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("target",type=Path)
    p.add_argument("--deadline",type=float,required=True)
    a = p.parse_args()
    evaluate(a.root.resolve(),a.target.resolve(),a.deadline)
