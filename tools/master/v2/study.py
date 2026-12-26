"""Paired development screen for the frozen outcome-sampling series."""
from collections import Counter, defaultdict
from pathlib import Path
import argparse
import json
import os
import statistics
import sys
import time

import numpy as np

from series import ROOT, SEEDS, LEVELS, SHARDS, sha, target

sys.path.insert(0, str(ROOT / "tools"))
import strength as st
from strength_report import score, require

M2 = "master_v2"


def interval(cells):
    rng = np.random.default_rng(413566)
    samples = np.zeros(10000)
    for values in cells.values():
        samples += rng.choice(values, size=(len(samples), len(values))).mean(axis=1)
    return [statistics.mean(map(statistics.mean, cells.values())),
            *np.quantile(samples / len(cells), [.025, .975]).tolist()]


def summarize(folder, manifest):
    cells = defaultdict(list)
    hits = defaultdict(Counter)
    tails = []
    group_scores = []
    times = []
    fallback = Counter()
    n = 0
    for job in manifest["jobs"]:
        group = st.check(folder / (job["id"] + ".json"), job, manifest["config"])
        pair = [score(arm, job["bb"], "reset") for arm in group["arms"]]
        cells[job["cell"]].append(pair[0] - pair[1])
        group_scores.append(pair[0])
        for game in group["arms"][0]:
            h = game["hands"][0]
            n += 1
            net = (h["end"][0] - h["start"][0]) / job["bb"]
            tails.append((net, job["id"], game["rotation"]))
            for row in h["actions"]:
                if row["actor"] == 0:
                    hits[row["street"]][row.get("source", "absent")] += 1
                    times.append(row["duration_us"] / 1000)
                    fallback[row["diagnostics"]["fallback_strategy"] or "direct"] += 1
    return dict(diff=interval(cells), by_seats={str(k): interval({cell: v for cell, v in cells.items()
                if cell.startswith(str(k) + "p-")}) for k in (2, 4, 6)}, n=n, hits=hits,
                times_ms=np.quantile(times, [.5, .95, .99]).tolist(), fallback=fallback,
                worst=sorted(tails)[:3], scores=group_scores)


def screen(root, mode, seed, factor, work=5, clock=-1, cohort="screen"):
    directory = root / "train" / str(seed) / str(factor)
    folder = root / "dev" / f"{cohort}-{mode}-{seed}-{factor}-{work}-{clock}"
    folder.mkdir(exist_ok=True, parents=True)
    args = st.options(["--out", str(folder), "--hero", M2, "--control", "legacy_simple",
                       "--groups", "3", "--seats", "2,4,6", "--stacks", "50,100",
                       "--pool", "legacy_simple", "--pool", "pressure", "--pool", "caller",
                       "--seed", str(dict(screen=927474, review=253195, solver=783281)[cohort]),
                       "--workers", "2" if clock == -1 else "1",
                       "--budget", f"{M2}={work},4", "--clock", f"{M2}={clock}"])
    config, jobs = st.plan(args)
    tables = {} if mode in ("prior", "search", "local_only") else {
        p.name: sha(p) for p in sorted(directory.glob("*.bin"))}
    require(len(tables) == (0 if mode in ("prior", "search", "local_only") else 20), "Incomplete library")
    config["study"] = dict(directory=str(directory), mode=mode, tables=tables)
    manifest = st.build_manifest(args, config, jobs)
    manifest["variant"] = sha(ROOT / "tests/master_v2/variant.gd")
    path = folder / "manifest.json"
    if path.exists():
        old = st.read(path)
        require(all(manifest[k] == old[k] for k in ("source", "variant", "engine", "config", "jobs")),
                "Mixed study inputs")
    else:
        st.dump(path, manifest)
    st.run(args, manifest)
    result = summarize(folder, manifest)
    st.dump(folder / "metrics.json", result)
    print(folder.name, result["diff"], flush=True)
    return result


def training(directory, seed, factor):
    measures = Counter()
    for n, d in SHARDS:
        stem = directory / str(seed) / str(factor) / f"{n}p-{d}bb"
        m = st.read(stem.with_suffix(".json"))
        require(m["iterations"] == target(n, d)*factor and m["seed"] == seed+n*1000+d
                and m["sha256"] == sha(stem.with_suffix(".bin")), "Bad training shard")
        measures.update({k: m[k] for k in ("iterations", "updates", "effective", "increment",
                         "seconds", "primary", "pool", "bytes", "cold")})
        measures["checkpoint"] += stem.with_suffix(".checkpoint").stat().st_size
        measures["peak"] = max(measures["peak"], m["peak"])
        for source in ("natural", "supplement"):
            measures.update({source + "/" + k: v for k, v in m[source].items()})
    measures["updates_s"] = measures["increment"]/measures["seconds"]
    return measures


def curve(root):
    rows = []
    prior = screen(root, "prior", 0, 0)
    for factor in LEVELS:
        for seed in SEEDS:
            directory = root / "train" / str(seed) / str(factor)
            while len(list(directory.glob("*.checkpoint"))) != 20:
                if not args.follow:
                    raise ValueError("Incomplete series")
                time.sleep(15)
            r = screen(root, "table", seed, factor)
            groups = np.subtract(r["scores"], prior["scores"]).reshape(-1, 3)
            r["vs_prior"] = interval(dict(enumerate(groups)))
            rows.append(dict(seed=seed, factor=factor, result=r,
                             training=training(root / "train", seed, factor)))
            st.dump(root / "curve.json", rows)
    # Maximize the worst seed; break ties by the median, then lower cost.
    def rank(level):
        vals = sorted(r["result"]["diff"][0] for r in rows if r["factor"] == level)
        return (vals[0], vals[1], -level)
    best = max(LEVELS, key=rank)
    middle = sorted([r for r in rows if r["factor"] == best], key=lambda r: r["result"]["diff"][0])[1]
    seed = middle["seed"]
    st.dump(root / "selection.json", dict(seed=seed, factor=best))
    for mode, work, clock in [("prior", 5, -1), ("fixed", 5, -1), ("table", 5, -1),
                              ("search", 5, -1), ("both", 5, -1), ("both", 13, -1),
                              ("both", 5, 900), ("both", 13, 900)]:
        screen(root, mode, seed, best, work, clock, "review")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--follow", action="store_true")
    args = parser.parse_args()
    curve(args.root.resolve())
