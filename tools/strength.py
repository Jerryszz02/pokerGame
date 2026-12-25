#!/usr/bin/env python3
"""Run local paired PokerRound comparisons. All poker decisions run in Godot."""
import argparse
import concurrent.futures
import hashlib
import itertools
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
STYLES = ("Balanced", "LooseAggressive", "TightAggressive", "CallingStation", "Rock", "random")
LEGACY = ("legacy_simple", "legacy_medium", "legacy_hard", "legacy_hell")
CANDIDATES = ("medium", "hard", "hell", "master")
POLICIES = LEGACY + CANDIDATES + ("weak", "caller", "pressure")


def dump(path, value):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(value, indent=2, ensure_ascii=False), encoding="utf8")
    tmp.replace(path)


def read(path):
    return json.loads(path.read_text(encoding="utf8"))


def options():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    p.add_argument("--out", type=Path, required=True, help="dedicated local directory")
    p.add_argument("--hero", choices=POLICIES, default="legacy_medium")
    p.add_argument("--control", choices=POLICIES, default="legacy_simple")
    p.add_argument("--pool", action="append", help="repeat per opponent pool; comma-separated rotating roster")
    p.add_argument("--seats", default="2", help="comma-separated table sizes")
    p.add_argument("--bb", type=int, help="big blind in chips, small blind defaults to half")
    p.add_argument("--sb", type=int)
    p.add_argument("--stacks", default="100", help="comma-separated initial depths in BB")
    p.add_argument("--styles", default="Balanced", help="comma-separated opponent styles")
    p.add_argument("--hero-style", choices=STYLES, default="Balanced")
    p.add_argument("--groups", type=int, default=5, help="independent deals per cell before rotation")
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--workers", type=int, choices=(1, 2), default=1)
    p.add_argument("--samples", type=int, default=64)
    p.add_argument("--depth", type=int, default=4)
    p.add_argument("--time-ms", type=int, default=-1)
    p.add_argument("--no-counts", action="store_true")
    p.add_argument("--mode", choices=("reset", "match", "night"), default="reset")
    return p.parse_args()


def plan(a):
    seats = list(map(int, a.seats.split(",")))
    stacks = list(map(int, a.stacks.split(",")))
    pools = [x.split(",") for x in (a.pool or ["legacy_simple"])]
    styles = a.styles.split(",")
    bb = a.bb if a.bb is not None else 10
    sb = a.sb if a.sb is not None else bb // 2
    if a.mode == "night":
        seats, stacks, pools, styles, sb, bb = [4], [50], [["legacy_hard"]], ["random"], 10, 20
    if not (0 < sb < bb and min(stacks) >= 2 and all(2 <= n <= 6 for n in seats)
            and all(s in STYLES for s in styles) and a.groups >= 1 and a.time_ms >= -1
            and a.depth >= 0 and a.samples >= 0):
        raise ValueError("Invalid table, group count, style or budget")
    versions = {}
    for name in sorted({a.hero, a.control, *itertools.chain.from_iterable(pools)}):
        if name not in POLICIES:
            raise ValueError(f"Unknown strategy {name}")
        versions[name] = "c8ab037" if name in LEGACY else "fixture-v1"
        if name in CANDIDATES:
            path = ROOT / "scripts" / "ai" / name / "strategy.gd"
            if not path.is_file():
                raise ValueError(f"Missing candidate {path.relative_to(ROOT)}")
            versions[name] = hashlib.sha256(path.read_bytes()).hexdigest()[:16]
    config = dict(arms=[a.hero, a.control], versions=versions, samples=a.samples, depth=a.depth,
                  time_ms=a.time_ms, counts=not a.no_counts, mode=a.mode, hero_style=a.hero_style)
    jobs = []
    for n, depth, pool, style, i in itertools.product(seats, stacks, pools, styles, range(a.groups)):
        cell = f"{n}p-{depth}bb-{','.join(pool)}-{style}"
        stream = f"dev/{a.seed}/{cell}/{i}"
        def seed(key):
            return str(int(hashlib.sha256(f"{key}/{stream}".encode()).hexdigest()[:15], 16))
        jobs.append(dict(id=f"g{len(jobs):07}", cell=cell, seats=n, sb=sb, bb=bb, stack=bb * depth,
                         pool=pool, style=style, stream=stream, deal=seed("deal"), style_seed=seed("style")))
    if len(set(j["stream"] for j in jobs)) != len(jobs):
        raise ValueError("Duplicate matrix cell")
    return config, jobs


def run_worker(a, config, jobs, index):
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp)
        batch = home / "batch.json"
        dump(batch, dict(config=config, jobs=jobs))
        cmd = [a.godot, "--headless", "--path", str(ROOT), "-s", "tests/strength/worker.gd",
               "--", str(batch), str(a.out.resolve())]
        result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                env=dict(os.environ, HOME=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp))
        (a.out / f"worker-{index}.log").write_text(result.stdout, encoding="utf8")
        if result.returncode or "ERROR:" in result.stdout or "PASS strength worker" not in result.stdout:
            raise ValueError(result.stdout[-2000:])


def main():
    a = options()
    config, jobs = plan(a)
    a.out.mkdir(exist_ok=True, parents=True)
    if any(a.out.iterdir()):
        raise ValueError("Use a new output directory")
    dump(a.out / "manifest.json", dict(config=config, jobs=jobs, workers=a.workers))
    with concurrent.futures.ThreadPoolExecutor(a.workers) as executor:
        tasks = [executor.submit(run_worker, a, config, jobs[i::a.workers], i)
                 for i in range(min(a.workers, len(jobs)))]
        for task in tasks:
            task.result()
    for index, name in enumerate(config["arms"]):
        total = 0
        hands = 0
        for job in jobs:
            result = read(a.out / (job["id"] + ".json"))
            if result["error"] or result["job"] != job or len(result["arms"][index]) != job["seats"]:
                raise ValueError(f"Invalid {job['id']}")
            for match in result["arms"][index]:
                for hand in match["hands"]:
                    total += (hand["end"][0] - hand["start"][0]) / job["bb"]
                    hands += 1
        print(f"{name}: {hands} hands, {100 * total/hands:+.2f} BB/100 (raw, development only)")
    print("PASS strength", len(jobs), "paired groups")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError) as error:
        sys.exit(str(error))
