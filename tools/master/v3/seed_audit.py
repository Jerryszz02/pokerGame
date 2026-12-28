"""Estimate within-point selection noise using previously completed development replays."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
from statistics import mean

from batch import digest, run
from report import read, interval


def align(points, rows, label):
    by_point = defaultdict(list)
    for i, sample in enumerate(rows):
        point = points[i % len(points)]
        tag = point["tag"]
        if sample["tag"] != f"{label}/{tag}/{i}" or sample["fallback"]:
            raise ValueError("Incomplete or unpaired replay")
        if bool(sample["worlds"]) == ("mixed" in point["mixtures"]):
            raise ValueError("Changed search eligibility")
        move = {"action_type":sample["action"], "amount":sample["amount"]}
        by_point[tag].append(point["moves"].index(move))
    return by_point


def regret(point, action):
    return [r["values"][r["best"]] - r["values"][action] for r in point["reference"]]


def describe(points, selected, repeats):
    stable, costly = [], []
    per_point, difference, flips, type_flips, original = [], [], [], [], []
    for p in points:
        actions = selected[p["tag"]]
        if len(actions) < repeats or len(p["reference"]) != 3:
            raise ValueError("Missing replay or reference")
        first = actions[:repeats]
        initial = p["actions"]["mixed"]
        losses = [regret(p, a) for a in actions]
        # Each source point has equal weight, even with unequal replicate counts.
        per_point.append(mean(map(mean, losses)))
        original.append(mean(regret(p, initial)))
        difference.append(original[-1]-per_point[-1])
        flips.append(mean(a != initial for a in actions))
        kind = p["moves"][initial]["action_type"]
        type_flips.append(mean(p["moves"][a]["action_type"] != kind for a in actions))
        if len(set(first)) == 1:
            stable.append(p["tag"])
            if min(losses[0]) >= 1:
                costly.append(p["tag"])
    return dict(points=len(points), same_choice=len(stable), stable_costly=costly,
                independent_loss=interval(per_point), original_draw_loss=interval(original),
                original_minus_independent=interval(difference), changed_from_original=interval(flips),
                changed_action_type=interval(type_flips))


def audit(root):
    bank = root / "meas15"
    source = json.loads((bank / "manifest.json").read_text())
    if source["spec"]["jobs"][0]["arms"]["mixed"] != {"options":{"post":"mixed"}}:
        raise ValueError("Unexpected reference arm")
    points, _ = read(bank)
    bank_digest = source["inputs"][source["spec"]["jobs"][0]["bank"]]
    by_tag = {p["tag"]:p for p in points}
    if len(by_tag) != len(points) or len(points) != 3191:
        raise ValueError("Incomplete locked bank")
    output = {"scope":"development", "inputs":{"source":digest(bank / "manifest.json")}}
    fixed, timed = {}, defaultdict(list)
    for ms, count in [(-1,10000),(1200,3000),(900,3000)]:
        label = f"pinned-{ms}"
        path = root / "verify" / label
        lock = json.loads((path / "manifest.json").read_text())
        job, = lock["spec"]["jobs"]
        if (job["policy"] != "res://scripts/ai/master_v3/pinned.gd" or job["ms"] != ms or
                job["samples"] != 73 or job["count"] != count or lock["inputs"][job["bank"]] != bank_digest):
            raise ValueError("Incompatible replay or bank")
        output["inputs"][label] = digest(path / "manifest.json")
        choices = align(points, read(path)[0], label)
        if ms < 0:
            fixed = choices
        else:
            for tag, actions in choices.items():
                timed[tag].extend(actions)
    for label, group in {
        "natural":[p for p in points if not p["stress"]],
        "high":[p for p in points if p["high"]],
        "new":[p for p in points if "mixed" in p["new_risk"]],
    }.items():
        searched = [p for p in group if "mixed" not in p["mixtures"]]
        detail = output[label] = dict(n=len(group), openings=len(group)-len(searched))
        detail["fixed_search"] = describe(searched, fixed, 3)
        for street in ("preflop", "flop", "turn", "river"):
            subset = [p for p in searched if p["street"] == street]
            if subset:
                detail[street] = describe(subset, fixed, 3)
        if label == "natural":
            detail["timed_search"] = describe(searched, timed, 2)
    examples = []
    initial = json.loads((bank / "summary.json").read_text())
    for group in [initial["high"]["mixed"],initial["new"]["mixed"]["audit"]]:
        for _, tag, _, _ in group["worst"]:
            p = by_tag[tag]
            examples.append(dict(tag=tag, original=p["moves"][p["actions"]["mixed"]],
                                 fixed=[p["moves"][i] for i in fixed[tag]],
                                 fixed_loss=round(mean(mean(regret(p,i)) for i in fixed[tag]),3)))
    output["examples"] = examples
    return output


def repeat_cases(root, summary, deadline):
    """Pair two work limits on selected errors only. Never used for ranking."""
    tags = {item["tag"] for item in summary["examples"]}
    for section in ("high", "new"):
        tags.update(summary[section]["fixed_search"]["stable_costly"])
    rows = read(root / "meas15")[0]
    points = [p for p in rows if p["tag"] in tags]
    full = root / "verify/points.jsonl"
    source = json.loads((root / "verify/pinned--1/manifest.json").read_text())
    if digest(full) != source["inputs"][str(full.resolve())]:
        raise ValueError("Changed source points")
    selected = [line for line in full.read_text().splitlines() if json.loads(line)["tag"] in tags]
    if [json.loads(line)["tag"] for line in selected] != [p["tag"] for p in points] or len(points)!=len(tags):
        raise ValueError("Missing case or changed ordering")
    bank = root / "selected-cases.jsonl"
    content = "".join(line+"\n" for line in selected)
    if bank.exists() and bank.read_text() != content:
        raise ValueError("Changed diagnostic subset")
    bank.write_text(content)
    # Both work limits start from the same seed for each (point, repeat).
    label, repeats = "dev-case-repetition", 64
    count = repeats * len(tags)
    jobs = [dict(policy="res://scripts/ai/master_v3/pinned.gd", samples=n, ms=-1,
                 bank=str(bank.resolve()), split=label, count=count) for n in (73,289)]
    folder = root / "case-repetition"
    run(folder, dict(entry="validation", jobs=jobs), deadline, len(tags))
    records, seconds = read(folder)
    base = align(points, records[:count], label)
    extra = align(points, records[count:], label)
    cases = {}
    for p in points:
        tag = p["tag"]
        case = cases[tag] = dict(street=p["street"], original=p["moves"][p["actions"]["mixed"]])
        paired = []
        for key, actions in (("73",base[tag]), ("289",extra[tag])):
            losses = [regret(p,i) for i in actions]
            paired.append(list(map(mean,losses)))
            case[key] = dict(loss_bb=interval(paired[-1]), all_models_lose_one=sum(min(x)>=1 for x in losses),
                             actions=[dict(p["moves"][i],count=n) for i,n in Counter(actions).most_common()])
        case["extra_gain_bb"] = interval([x-y for x,y in zip(*paired)])
    return dict(scope="seed sensitivity on selected cases only", repetitions=repeats, seconds=seconds,
                manifest=digest(folder/"manifest.json"), bank=digest(bank), cases=cases)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--repeat-until", type=float, help="Optional fixed-work run with Unix deadline")
    args = parser.parse_args()
    result = audit(args.root)
    (args.root / "selection-noise.json").write_text(json.dumps(result, indent=2)+"\n")
    for name in ("natural", "high", "new"):
        grid = result[name]["fixed_search"]
        print(name, grid["points"], grid["same_choice"], len(grid["stable_costly"]), grid["independent_loss"])
    if args.repeat_until is not None:
        cases = repeat_cases(args.root.resolve(),result,args.repeat_until)
        (args.root / "case-repetition.json").write_text(json.dumps(cases,indent=2)+"\n")
