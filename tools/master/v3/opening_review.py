"""Explain the frozen development scores by the first public decision that differed."""
import argparse
from collections import Counter
import json
from pathlib import Path
from statistics import mean

from batch import digest
from impact import account, kind
from report import interval, policy_value, read
from review_matches import PLAN, verify_schedule
from synthesis import load

FAMILIES = {"original": ("legacy_medium", "legacy_hard"), "archive": ("medium", "master")}
POOLS = {pool for family in FAMILIES.values() for pool in family}


def branch(prefix, action):
    # Mirror the existing pinned preflop boundary in strategy.gd. One BB is 20 chips.
    if action[1] != "preflop":
        return "postflop"
    if action[4] >= 6 * 20 or action[4] >= action[6]:
        return "search"
    return "facing_raise" if any(event[8] for event in prefix) else "unraised"


def partitions(prefix, chosen, reference, remaining):
    stage = branch(prefix, chosen)
    change = "other"
    response = "other"
    if stage == "facing_raise" and kind(chosen) == "fold":
        change = kind(reference) + ">fold"
        if change == "raise>fold":
            # Only for attribution, after the hand. Never feed the reply into the policy.
            replies = [e for e in remaining if e[1] == "preflop"]
            if not replies:
                raise ValueError("Missing response to the reraise")
            if any(e[8] for e in replies):
                response = "raised_again"
            elif any(e[3] for e in replies):
                response = "called"
            else:
                response = "all_folded"
    return {"branch":stage, "facing":change, "response":response}


def explain(rows, controls):
    result = {}
    counts = Counter()
    if len({row["stream"] for row in rows}) != len(rows):
        raise ValueError("Repeated paired rotation")
    for row in rows:
        label, seats, bb, pool, _, _ = row["stream"].split("/")
        if row["table"] or pool not in POOLS:
            raise ValueError("Expected single-seat development opponents")
        counts[label, seats, bb, pool] += 1
    if not counts or len(set(counts.values())) != 1 or any(
            (label, seats, bb, pool) not in counts for label, seats, bb, _ in counts
            for pool in POOLS):
        raise ValueError("Need all four pools with equal rotation counts")
    for family, pools in FAMILIES.items():
        sample = [r for r in rows if r["stream"].split("/")[3] in pools]
        stats = result[family] = {}
        for rival in controls:
            parts = account(sample, "candidate", rival, partition=partitions)
            detail = parts["breakdown"]
            # All groups include zero contributions from rotations with no divergence.
            keys = [k for k in detail if k == "all" or k.startswith("branch/") or
                    (rival == "master_v2" and k.startswith(("facing/", "response/"))
                     and not k.endswith("/other"))]
            parts["breakdown"] = {k:dict(hands=detail[k]["hands"], mean=detail[k]["mean"],
                                         ci95=detail[k]["ci95"]) for k in keys}
            stats[rival] = parts
    return result


def reference_effects(rows, points):
    """Use only the public prefix, recorded choices and previously measured payoffs."""
    by_tag = {p["tag"]:p for p in points}
    if len(by_tag) != len(points) or len(rows) != len(points) or {r["tag"] for r in rows} != set(by_tag):
        raise ValueError("Incomplete opening bank")
    samples = {"all":[], "raise>fold":[], "call>fold":[]}
    for row in rows:
        if row["stress"] or row["street"] != "preflop" or "mixed" not in row["mixtures"]:
            continue
        point = by_tag[row["tag"]]
        if not any(a[0] in ("raise", "all_in") for a in point["line"][:point["index"]]):
            continue
        a, b = (row["actions"][k] for k in ("mixed", "master_v2"))
        change = row["moves"][b]["action_type"] + ">" + row["moves"][a]["action_type"]
        refs = sorted(row["reference"], key=lambda r:r["bias"])
        if [r["bias"] for r in refs] != [-.09, 0, .09]:
            raise ValueError("Need the three original response assumptions")
        delta = [r["values"][a] - r["values"][b] for r in refs]
        mixed = [policy_value(row,r,"mixed") - policy_value(row,r,"master_v2") for r in refs]
        samples["all"].append((delta, mixed))
        if change in samples:
            samples[change].append((delta, mixed))
    stats = {}
    for name, group in samples.items():
        record = stats[name] = {"points":len(group)}
        for which, label in enumerate(("sampled_actions", "action_probabilities")):
            # The three fixed models share a source hand. Average within hand first.
            data = [pair[which] for pair in group]
            record[label] = {k:interval([x[i] for x in data]) for i,k in
                             enumerate(("tight", "neutral", "loose"))}
            record[label]["average"] = interval([mean(x) for x in data])
    return stats


def review(root):
    plan = json.loads(PLAN.read_text())
    out = {"scope":"exploratory development attribution", "sources":{}}
    controls = ["hard", "master_v2"]
    for name in ("single", "equal"):
        folder = root / ("final-review-" + name)
        verify_schedule(folder, plan, name)
        rows, out["sources"][name] = load(folder)
        out[name] = explain(rows, controls if name == "single" else ["hard"])
        if name == "single":
            out["default"] = explain([r for r in rows if r["stream"].split("/")[1:3] == ["4","50"]], controls)
    folder = root / "final-recheck-paired_trace"
    recorded = PLAN.parent.parent / "review" / "recheck-plan.json"
    jobs = json.loads(recorded.read_text())["specs"]["paired_trace"]
    lock = json.loads((folder / "manifest.json").read_text())
    if lock["spec"] != {"entry":"paired_trace", "jobs":jobs} or any(
            lock["runtime"].get(k) != v for k,v in plan["lab"].items()):
        raise ValueError("Recheck needs the original schedule and timed runtime")
    rows, out["sources"]["recheck"] = load(folder)
    subset = [r for r in rows if r["stream"].startswith("dev-recheck-single/4/50/")]
    out["recheck"] = explain(subset, controls)
    bank = root / "meas15"
    lock = json.loads((bank / "manifest.json").read_text())
    job, = lock["spec"]["jobs"]
    points_path = root / "verify" / "points.jsonl"
    if job["arms"]["mixed"] != {"options":{"post":"mixed"}} or job["count"] != 3191 or (
            digest(points_path) != lock["inputs"][job["bank"]]):
        raise ValueError("Unexpected locked mixed decision bank")
    points = [json.loads(line) for line in points_path.open()]
    out["sources"]["bank"] = digest(bank / "manifest.json")
    out["reference"] = reference_effects(read(bank)[0], points)
    return out


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.write_text(json.dumps(review(args.root), indent=2) + "\n")
