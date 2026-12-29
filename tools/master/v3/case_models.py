"""Diagnostic sensitivity in fixed error cases, never a policy selection method."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
from batch import run, digest
from report import interval, read


def select_pair(row, case):
    actual = row["moves"][row["actions"]["mixed"]]
    if case["original"] != actual:
        raise ValueError("Original decision changed")
    winners = {ref["bias"]:ref["best"] for ref in row["reference"]}
    candidates = [winners[b] for b in (0, -.09, .09)]
    # Prefer a majority. Ties keep the neutral winner first.
    other = row["moves"][max(candidates, key=candidates.count)]
    if other == actual:
        # Some cases became costly only on repeated draws. Test the modal
        # high-budget move against the same frozen reference winner.
        modal = case["289"]["actions"][0]
        actual = {k:modal[k] for k in ("action_type","amount")}
        if actual == other:
            raise ValueError("No contrasting choice")
    return [actual, other]


def summarize(points, rows, count):
    by_tag = defaultdict(list)
    for i, r in enumerate(rows):
        if i!=r["i"] or points[i%len(points)]["tag"]!=r["tag"]:
            raise ValueError("Changed block or order")
        by_tag[r["tag"]].append(r)
    output = {}
    for point in points:
        tag = point["tag"]
        blocks = by_tag[tag]
        if len(blocks)!=count or len({r["available"] for r in blocks})!=1:
            raise ValueError("Incomplete model comparison")
        scores = [r["gaps"] for r in blocks]
        estimates = {k:interval([s[k] for s in scores]) for k in scores[0]}
        effects = {b+"-minus-"+a:interval([s[b]-s[a] for s in scores])
                   for a,b in (("selected","neutral"),("neutral","full"),("full","reference"))}
        output[tag] = dict(street=point["street"], source=point["source"],
                           moves=point["comparison"], available=blocks[0]["available"],
                           gaps=estimates, shifts=effects)
    return output


def investigate(root, deadline):
    cases = json.loads((root/"case-repetition.json").read_text())["cases"]
    bank = root/"selected-cases.jsonl"
    rows = {r["tag"]:r for r in read(root/"meas15")[0]}
    points = [json.loads(line) for line in bank.read_text().splitlines()]
    if set(cases)!={p["tag"] for p in points} or len(cases)!=len(points):
        raise ValueError("Case set changed")
    for p in points:
        case = cases[p["tag"]]
        p["comparison"] = select_pair(rows[p["tag"]], case)
        p["source"] = "original" if p["comparison"][0]==case["original"] else "modal_289"
        p["line"] = p["line"][:p["index"]]
    path = root/"case-models.jsonl"
    path.write_text("".join(json.dumps(p,separators=(",",":"))+"\n" for p in points))
    count, n = 32, 64
    job = dict(bank=str(path),split="dev-model-contrast",samples=n,count=count*len(points))
    folder = root/"case-models"
    run(folder,dict(entry="case_models",jobs=[job]),deadline,len(points))
    records, elapsed = read(folder)
    return dict(scope="selected development errors",blocks=count,worlds_per_block=n,seconds=elapsed,
                manifest=digest(folder/"manifest.json"),bank=digest(path),cases=summarize(points,records,count))


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root",type=Path)
    parser.add_argument("--deadline",type=float,required=True)
    args=parser.parse_args()
    result=investigate(args.root.resolve(),args.deadline)
    (args.root/"case-models.json").write_text(json.dumps(result,indent=2)+"\n")
    print("Model comparisons",len(result["cases"]),result["seconds"])
