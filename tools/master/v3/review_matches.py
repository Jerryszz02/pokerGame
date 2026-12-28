"""Verify the pinned development schedules and summarize whole-match outcomes."""
import argparse
from collections import Counter, defaultdict
import json
from math import isfinite
from pathlib import Path

from batch import ROOT, digest
from precision import estimate
from report import read, interval
from series import design, STYLES

PLAN = ROOT / "docs/ai/master-v3/followup/development-review.json"
STYLES_FIVE = [*STYLES, "LooseAggressive", "TightAggressive"]


def verify_schedule(folder, plan, mode):
    lock = json.loads((folder / "manifest.json").read_text())
    build, candidate = plan["lab"], plan["candidate"]
    if any(lock.get("runtime", {}).get(k) != v for k, v in build.items()):
        raise ValueError("Development runtime mismatch")
    if lock["sources"].get(candidate["path"]) != candidate["sha256"]:
        raise ValueError("Changed replay implementation")
    arm = {k: candidate[k] for k in ("policy", "samples")}
    if mode == "endurance":
        expected = []
        settings = plan["endurance"]
        for label in settings["labels"]:
            kind = label.split("-")[-1]
            if kind in ("duel", "stress"):
                details = settings["direct" if kind == "duel" else kind]
                clock, depths, number = "reset", details["depths_bb"], details["groups_per_depth"]
            else:
                clock = "match" if kind == "free" else "night"
                depths, number = [settings["matches"]["depth_bb"]], settings["matches"]["groups_per_format"]
            for depth in depths:
                expected.append(dict(split=label, kind=kind, mode=clock, n=2 if kind == "duel" else 4,
                                     bb=depth, pool="legacy_medium", ms=1200, candidate=arm, count=number))
        entry = "endurance"
    else:
        grid = plan["grids"][mode]
        count = grid["groups_per_cell_per_batch"]
        controls = ["hard"] if mode == "equal" else ["hard", "master_v2"]
        expected = design("final-review-" + mode, {"candidate":arm}, controls, "grid",
                          0 if mode == "table" else count, count if mode == "table" else 0,
                          grid["clocks_ms"]["candidate"], plan["single_pools"])
        entry = "paired_trace"
    if lock["spec"] != dict(entry=entry, jobs=expected):
        raise ValueError("Changed development schedule")
    return expected


def summarize(rows, jobs, split):
    expected = {}
    for job in jobs:
        for i in range(job["count"]):
            duel = job["kind"] == "duel"
            style = "default" if duel else STYLES_FIVE[i % 5]
            parts = [job["split"], job["n"], job["bb"], "hard" if duel else job["pool"], style, i]
            expected["/".join(map(str, parts))] = job, i
    if len(rows) != len(expected) or len(expected) != sum(j["count"] for j in jobs):
        raise ValueError("Missing or repeated match groups")
    batches = [defaultdict(list), defaultdict(list)]
    cells = defaultdict(list)
    for row in rows:
        job, i = expected.pop(row["stream"], (None, None))
        if not job or row["kind"] != job["kind"]:
            raise ValueError("Unexpected match stream")
        kind, depth = job["kind"], job["bb"]
        arms = {"candidate"} if kind == "duel" else {"candidate", "hard"}
        for field in ("scores", "hands", "early", "us", "fallback"):
            if set(row[field]) != arms:
                raise ValueError("Missing match evidence")
        for arm in arms:
            value = row["scores"][arm]
            if not isfinite(value) or not 0 <= row["fallback"][arm] <= len(row["us"][arm]):
                raise ValueError("Invalid score or fallback count")
            if len(row["hands"][arm]) != job["n"] or len(row["early"][arm]) != job["n"]:
                raise ValueError("Incomplete seat rotation")
            if kind in ("free", "night") and value not in (0, .25, .5, .75, 1):
                raise ValueError("Invalid championship rate")
            for n, early in zip(row["hands"][arm], row["early"][arm]):
                if (n < 1 or (kind == "night" and n > 10) or (job["mode"] == "reset" and n != 1)
                        or early not in (0, 1) or (early and n >= 10)):
                    raise ValueError("Invalid match length")
        if kind == "duel":
            batches[int(i >= split)][f"2p-{depth}-duel"].append(row["scores"]["candidate"])
        cells[kind, depth].append(row)
    data = {"scope":"development", "direct":estimate(batches, 2), "cells":{}}
    for (kind, depth), group in sorted(cells.items()):
        delta = [r["scores"]["candidate"] - r["scores"].get("hard", 0) for r in group]
        item = data["cells"][f"{kind}/{depth}"] = dict(groups=len(group), paired=interval(delta))
        for arm in group[0]["scores"]:
            hands = [v for r in group for v in r["hands"][arm]]
            detail = item[arm] = dict(appearances=len(hands), hands=sum(hands),
                                      fallback=sum(r["fallback"][arm] for r in group))
            if kind in ("free", "night"):
                early = [v for r in group for v in r["early"][arm]]
                detail.update(wins=round(4 * sum(r["scores"][arm] for r in group)),
                              early=sum(early), by_hand=dict(sorted(Counter(n for n,e in zip(hands,early) if e).items())))
    return data


def review(root, plan):
    for grid in plan["grids"]:
        verify_schedule(root / ("final-review-" + grid), plan, grid)
    folder = root / "final-endurance"
    jobs = verify_schedule(folder, plan, "endurance")
    rows, seconds = read(folder)
    data = summarize(rows, jobs, plan["endurance"]["direct"]["split_before_group_index"])
    data.update(seconds=seconds, manifest=digest(folder / "manifest.json"))
    return data


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    args = parser.parse_args()
    result = review(args.root, json.loads(PLAN.read_text()))
    (args.root / "final-matches.json").write_text(json.dumps(result, indent=2) + "\n")
    print("Development duel", result["direct"]["mean"], result["direct"]["ci95"])
