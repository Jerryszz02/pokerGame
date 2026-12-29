#!/usr/bin/env python3
"""Run local paired PokerRound comparisons. All poker decisions run in Godot."""
import argparse
import concurrent.futures
import hashlib
import itertools
import json
import os
import platform
import time
from pathlib import Path
import subprocess
import sys
import tempfile

from strength_report import analyze, audit, markdown, require

ROOT = Path(__file__).resolve().parents[1]
STYLES = ("Balanced", "LooseAggressive", "TightAggressive", "CallingStation", "Rock", "random", "default")
LEGACY = ("legacy_simple", "legacy_medium", "legacy_hard", "legacy_hell")
CANDIDATES = ("medium", "hard", "hell", "master", "master_v2")
POLICIES = LEGACY + CANDIDATES + ("weak", "caller", "pressure")


def dump(path, value):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(value, indent=2, ensure_ascii=False), encoding="utf8")
    tmp.replace(path)


def read(path):
    return json.loads(path.read_text(encoding="utf8"))


def options(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    p.add_argument("--out", type=Path, required=True, help="dedicated local directory")
    p.add_argument("--hero", choices=POLICIES, default="legacy_medium")
    p.add_argument("--control", choices=POLICIES, default="legacy_simple")
    p.add_argument("--pool", action="append", help="repeat per opponent pool; comma-separated rotating roster")
    p.add_argument("--seats", help="comma-separated table sizes")
    p.add_argument("--bb", type=int, help="big blind in chips, small blind defaults to half")
    p.add_argument("--sb", type=int)
    p.add_argument("--stacks", help="comma-separated initial depths in BB")
    p.add_argument("--styles", help="comma-separated opponent styles")
    p.add_argument("--hero-style", choices=STYLES, default="Balanced")
    p.add_argument("--groups", type=int, default=5, help="independent deals per cell before rotation")
    p.add_argument("--seed", type=int)
    p.add_argument("--split", choices=("dev", "blind"), default="dev")
    p.add_argument("--batch", help="fresh cohort label, required for a blind lock")
    p.add_argument("--family", type=int, choices=(1, 4), default=1)
    p.add_argument("--precision", type=float, default=10, help="planning target for CI half-width")
    p.add_argument("--hours", type=float, default=8, help="wall budget checked at group boundaries")
    p.add_argument("--estimate-from", type=Path, help="compatible dev pilot directory")
    p.add_argument("--lock-only", action="store_true", help="write manifest without playing")
    p.add_argument("--resume", action="store_true", help="run the immutable manifest in --out")
    p.add_argument("--replay", help="rerun one group in a temporary directory and compare")
    p.add_argument("--workers", type=int, choices=(1, 2), default=1)
    p.add_argument("--samples", type=int, default=64)
    p.add_argument("--budget", action="append", default=[], metavar="ID=SAMPLES,DEPTH",
                   help="override per candidate, e.g. medium=200,1")
    p.add_argument("--depth", type=int, default=4)
    p.add_argument("--time-ms", type=int, default=-1)
    p.add_argument("--no-counts", action="store_true")
    p.add_argument("--mode", choices=("reset", "match", "night"), default="reset")
    p.add_argument("--matrix", choices=("custom", "individual", "table", "stress", "duel"), default="custom")
    p.add_argument("--clock", action="append", default=[], metavar="ID=MS")
    p.add_argument("--no-reuse", action="store_true", help="recompute identical fixed-work opponent prefixes")
    p.add_argument("--swap-table", action="store_true", help="fixed pool player faces all copies of each arm")
    return p.parse_args(argv)


def plan(a):
    seats = list(map(int, (a.seats or "2").split(",")))
    stacks = list(map(int, (a.stacks or "100").split(",")))
    pools = [x.split(",") for x in (a.pool or ["legacy_simple"])]
    styles = (a.styles or "Balanced").split(",")
    bb = a.bb if a.bb is not None else 10
    sb = a.sb if a.sb is not None else bb // 2
    table = a.swap_table or a.matrix == "table"
    if a.matrix != "custom":
        require(a.mode != "night" and not any(x is not None for x in
                (a.seats, a.stacks, a.pool, a.styles, a.sb, a.bb)) and not a.swap_table, "Matrix fixes the scenario")
        sb, bb = 10, 20
        seats, stacks = [2, 4, 6], [50, 100]
        if a.matrix == "individual":
            pools = [["legacy_medium"], ["legacy_hard"], ["caller"]]
            profiles = [(pools[0], "Balanced"), (pools[1], "TightAggressive"),
                        (pools[1], "LooseAggressive"), (pools[2], "CallingStation")]
        elif table:
            seats, stacks, pools = [4], [50], [["legacy_medium"]]
            profiles = [(pools[0], s) for s in ("Rock", "Balanced", "CallingStation")]
        elif a.matrix == "stress":
            seats, stacks = [3, 5], [10, 200, 1000]
            pools = [["legacy_simple"], ["legacy_hard"], ["pressure"], ["caller", "pressure", "legacy_medium"]]
            profiles = [(pool, "Rock" if i == 1 else "Balanced") for i, pool in enumerate(pools)]
            # Deepest supported game is 10,000 chips at 5/10.
        else:
            seats, pools = [2], [[a.control]]
            profiles = [(pools[0], "Balanced")]
    if a.mode == "night":
        require(not table, "Night fixes the roster")
        require(not any(x is not None for x in (a.seats, a.stacks, a.pool, a.styles, a.sb, a.bb)),
                "Night rules fix seats, blinds, stacks and opponents")
        seats, stacks, pools, styles, sb, bb = [4], [50], [["legacy_hard"]], ["random"], 10, 20
    if not (0 < a.hours <= 8 and 0 < a.precision < 1e9 and 0 < sb < bb
            and max(stacks) * bb < 2**40 and min(stacks) >= 2 and all(2 <= n <= 6 for n in seats)
            and all(s in STYLES for s in styles) and a.groups >= 1 and a.time_ms >= -1
            and a.depth >= 0 and a.samples >= 0):
        raise ValueError("Invalid table, group count, style or budget")
    if a.matrix == "custom":
        profiles = list(itertools.product(pools, styles))
    require(not table or all(len(p) == 1 for p in pools), "One fixed test player per pool")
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
    if "master" in versions:
        tables = ROOT / "tests/fixtures/master"
        require(any(tables.glob("*.bin")), "Missing candidate tables tests/fixtures/master/*.bin")
    budgets = {}
    for override in a.budget:
        name, values = override.split("=")
        samples, depth = map(int, values.split(","))
        require(name in versions and name in CANDIDATES and name not in budgets
                and min(samples, depth) >= 0, "Invalid candidate budget")
        budgets[name] = [samples, depth]
    clocks = {}
    for override in a.clock:
        name, ms = override.split("=")
        require(name in versions and name not in clocks and int(ms) >= -1, "Invalid clock")
        clocks[name] = int(ms)
    timed = any(clocks.get(name, a.time_ms) >= 0 for name in versions)
    require(not timed or a.workers == 1, "Real-time runs require one worker")
    config = dict(matrix=a.matrix, table=table, clocks=clocks, timed=timed, reuse=not a.no_reuse,
                  budgets=budgets, arms=[a.hero, a.control], versions=versions, samples=a.samples, depth=a.depth,
                  time_ms=a.time_ms, counts=not a.no_counts, mode=a.mode, hero_style=a.hero_style)
    if a.split == "blind":
        require(a.lock_only and a.batch and a.seed is not None, "Blind runs require --lock-only --batch NAME --seed N")
    prefix = a.split + ("/" + a.batch if a.batch else "")
    jobs = []
    require(len({(tuple(p), s) for p, s in profiles}) == len(profiles), "Duplicate scenario")
    for n, depth, (slot, (pool, style)), i in itertools.product(seats, stacks, enumerate(profiles), range(a.groups)):
        small, big = (5, 10) if a.matrix == "stress" and depth == 1000 else (sb, bb)
        cell = f"{n}p-{depth}bb-s{slot}"
        # Keep policy identities and the number of groups out of all random streams.
        stream = f"{prefix}/{a.seed if a.seed is not None else 1}/{a.matrix}/{cell}/{i}"
        def seed(key):
            return str(int(hashlib.sha256(f"{key}/{stream}".encode()).hexdigest()[:15], 16))
        jobs.append(dict(id=f"g{len(jobs):07}", cell=cell, seats=n, sb=small, bb=big, stack=big * depth,
                         pool=pool, style="default" if table else style, focal_style=style if table else a.hero_style,
                         stream=stream, deal=seed("deal"), style_seed=seed("style")))
    if len(set(j["stream"] for j in jobs)) != len(jobs):
        raise ValueError("Duplicate matrix cell")
    return config, jobs


def reuse_control(folder, manifest):
    """Reuse an already validated higher arm as the next pair's lower arm."""
    old = read(folder / "manifest.json")
    require(digest(old) == (folder / "manifest.sha256").read_text(), "Control manifest drift")
    now, prev = manifest["config"], old["config"]
    require(all(old[k] == manifest[k] for k in ("source", "engine", "rules", "batch", "split"))
            and not (now["timed"] or prev["timed"]), "Incompatible control build")
    policy = now["arms"][1]
    require(prev["arms"][0] == policy and all(prev[k] == now[k] for k in
            ("matrix", "table", "mode", "hero_style", "counts", "depth", "samples")),
            "Incompatible control setup")
    for name in {policy, *itertools.chain.from_iterable(j["pool"] for j in manifest["jobs"])}:
        require(prev["versions"][name] == now["versions"][name] and
                prev["budgets"].get(name) == now["budgets"].get(name), "Different control effort or version")
    require(len(old["jobs"]) == len(manifest["jobs"]) and old["jobs"] == manifest["jobs"],
            "Incompatible control streams")
    return folder, prev, read(folder / "state.json")["complete"]


def run_worker(a, config, jobs, index, limit_ms):
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp)
        batch = home / "batch.json"
        reuse = getattr(a, "control_source", None)
        request = config
        if reuse:
            request = dict(config, arms=config["arms"][:1])
        dump(batch, dict(config=request, jobs=jobs, limit_ms=limit_ms))
        cmd = [a.godot, "--headless", "--path", str(ROOT), "-s", "tests/strength/worker.gd",
               "--", str(batch), str(a.out.resolve())]
        result = subprocess.run(cmd, timeout=max(1, limit_ms / 1000), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                env=dict(os.environ, HOME=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp))
        (a.out / f"worker-{index}.log").write_text(result.stdout, encoding="utf8")
        if result.returncode or "ERROR:" in result.stdout or "PASS strength worker" not in result.stdout:
            raise ValueError(("ERROR: " if "ERROR:" in result.stdout else "") + result.stdout[-2000:])

        if reuse:
            folder, previous, complete = reuse
            for job in jobs:
                name = job["id"] + ".json"
                other = check(folder / name, job, previous)
                require(complete[job["id"]] == digest(other), "Changed control trace")
                path = a.out / name
                group = read(path)
                group["arms"].append(other["arms"][0])
                group["control_sha256"] = complete[job["id"]]
                dump(path, group)


def fingerprint():
    digest = hashlib.sha256()
    for folder in ("scripts", "tests/strength", "tests/fixtures/master", "tests/fixtures/master_v2"):
        for path in sorted((ROOT / folder).rglob("*")):
            if path.is_file() and path.suffix != ".uid":
                digest.update(path.relative_to(ROOT).as_posix().encode() + b"\0")
                digest.update(hashlib.sha256(path.read_bytes()).digest())
    for path in sorted((ROOT / "tools").glob("strength*.py")) + [ROOT / "project.godot"]:
        digest.update(path.read_bytes())
    return digest.hexdigest()


def build_manifest(a, config, jobs):
    git = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True)
    return dict(config=config, jobs=jobs, workers=a.workers, split=a.split, batch=a.batch,
                family=a.family, precision=a.precision, bootstrap_seed=711123, hours=a.hours,
                weights="equal cells", revision=git.stdout.strip() or "archive",
                rules="c8ab037", source=fingerprint(), engine=engine_version(a),
                machine=[platform.system(), platform.release(), platform.machine(), os.cpu_count()],
                streams="SHA256 first 60 bits: deal/style by stream, sample/action by stream/hand/position/turn")


def engine_version(a):
    return subprocess.check_output([a.godot, "--version"], text=True).strip()


def forecast(a, manifest):
    jobs = manifest["jobs"]
    print(f"{len(jobs)} groups, {sum(j['seats'] for j in jobs)} rotations per arm, "
          f"{manifest['hours']:g} h cap", flush=True)
    if a.estimate_from:
        pilot = read(a.estimate_from / "manifest.json")
        require(pilot["config"] == manifest["config"] and pilot["split"] == "dev"
                and pilot["source"] == manifest["source"] and pilot["engine"] == manifest["engine"]
                and pilot["jobs"][0]["bb"] == jobs[0]["bb"] and pilot["jobs"][0]["sb"] == jobs[0]["sb"]
                and {j["cell"] for j in jobs} == {j["cell"] for j in pilot["jobs"]},
                "Pilot must use the same arms, rules, budget and matrix")
        projected = (read(a.estimate_from / "summary.json")["seconds"] * len(jobs)
                     / len(pilot["jobs"]) / manifest["workers"])
        print(f"Pilot projection {projected:.1f}s at ideal parallelism, excluding I/O", flush=True)
    else:
        print("Cost unknown. Time a dev pilot and supply --estimate-from before scaling up.", flush=True)


def check(path, job, config):
    group = read(path)
    audit(group, config, job)
    return group


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()


def fixed_trace(value):
    if isinstance(value, list):
        return [fixed_trace(x) for x in value]
    if isinstance(value, dict):
        return {k: fixed_trace(v) for k, v in value.items() if k not in ("elapsed_us", "duration_us", "reused", "control_sha256")}
    return value


def replay(a, manifest):
    job = next((j for j in manifest["jobs"] if j["id"] == a.replay), None)
    require(job is not None, "Unknown group")
    config = manifest["config"]
    require(not config["timed"], "Exact replay requires fixed work")
    name = job["id"] + ".json"
    expected = check(a.out / name, job, config)
    with tempfile.TemporaryDirectory() as tmp:
        target = argparse.Namespace(out=Path(tmp), godot=a.godot)
        run_worker(target, config, [job], 0, 28800000)
        actual = check(target.out / name, job, config)
        require(fixed_trace(expected) == fixed_trace(actual), "Replay disagreement")
    print("PASS replay", job["id"])


def run(a, manifest):
    config = manifest["config"]
    index = a.out / "state.json"
    state = read(index) if index.exists() else dict(elapsed=0, complete={}, attempt=0)
    remaining = manifest["hours"] * 3600  # Each invocation is a bounded slice.
    start = time.monotonic()
    needs = []
    state["attempt"] += 1
    rejected = a.out / f"failed-{state['attempt']}"
    for j in manifest["jobs"]:
        key = j["id"]
        path = a.out / (key + ".json")
        if path.exists():
            try:
                data = check(path, j, config)
                require(state["complete"].get(key) == digest(data), "unverified group")
                continue
            except (ValueError, KeyError, IndexError, TypeError):
                rejected.mkdir(exist_ok=True)
                path.rename(rejected / path.name)
        state["complete"].pop(key, None)
        needs.append(j)
    if not needs:
        return
    require(remaining > 0, "Expired budget. No partial ranking.")
    print(f"Running {len(needs)} pending groups", flush=True)
    for name in ("summary.json", "report.md"):
        path = a.out / name
        if path.exists():
            rejected.mkdir(exist_ok=True)
            path.rename(rejected / name)
    workers = manifest["workers"]
    errors = []
    try:
        with concurrent.futures.ThreadPoolExecutor(workers) as executor:
            # Keep completed shards recoverable even if a later worker is interrupted.
            size = min(12, (len(needs) + workers - 1) // workers)
            chunks = enumerate(needs[i:i+size] for i in range(0, len(needs), size))
            pending = {}
            while True:
                left = remaining - (time.monotonic() - start)
                while not errors and left > 0 and len(pending) < workers:
                    chunk = next(chunks, None)
                    if chunk is None:
                        break
                    i, shard = chunk
                    task = executor.submit(run_worker, a, config, shard, i, int(left * 1000))
                    pending[task] = (shard, i)
                if not pending:
                    break
                task = next(concurrent.futures.as_completed(pending))
                shard, i = pending.pop(task)
                try:
                    task.result()
                except (OSError, ValueError, subprocess.TimeoutExpired) as error:
                    rejected.mkdir(exist_ok=True)
                    log = a.out / f"worker-{i}.log"
                    if log.exists():
                        log.rename(rejected / log.name)
                    errors.append(str(error))
                    if "ERROR:" in str(error):
                        continue
                for j in shard:
                    try:
                        data = check(a.out / (j["id"] + ".json"), j, config)
                        state["complete"][j["id"]] = digest(data)
                    except (ValueError, OSError, KeyError, IndexError, TypeError) as error:
                        errors.append(f"{j['id']}: {error}")
                dump(index, dict(state, elapsed=state["elapsed"] + time.monotonic() - start))
    finally:
        state["elapsed"] += time.monotonic() - start
        dump(index, state)
    require(all(j["id"] in state["complete"] for j in needs) and not errors,
            "Incomplete batch or expired budget. No partial ranking. Resume the same manifest. " + "\n".join(errors[:3]))


def main():
    a = options()
    path = a.out / "manifest.json"
    if a.resume or a.replay:
        require(not a.lock_only, "Cannot lock and resume together")
        manifest = read(path)
        require(digest(manifest) == (a.out / "manifest.sha256").read_text(), "Changed manifest")
        require(manifest["source"] == fingerprint() and manifest["engine"] == engine_version(a),
                "Source or engine changed. Use the frozen checkout.")
        if a.replay:
            require(manifest["split"] == "dev", "Blind data are sealed")
            replay(a, manifest)
            return
    else:
        config, jobs = plan(a)
        manifest = build_manifest(a, config, jobs)
        a.out.mkdir(exist_ok=True, parents=True)
        require(not any(a.out.iterdir()), "Use a new output directory or --resume")
        with path.open("x", encoding="utf8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=2)
        (a.out / "manifest.sha256").write_text(digest(manifest))
    forecast(a, manifest)
    if a.lock_only:
        return
    run(a, manifest)
    require(manifest["source"] == fingerprint(), "Sources changed during the run")
    if manifest["split"] == "blind":
        print("Sealed. Use the full series for disclosure.")
        return
    groups = (check(a.out / (j["id"] + ".json"), j, manifest["config"]) for j in manifest["jobs"])
    result = analyze(manifest, groups)
    report = markdown(manifest, result)
    dump(a.out / "summary.json", result)
    (a.out / "report.md").write_text(report, encoding="utf8")
    print("\n".join(report.splitlines()[:3]))
    print("PASS strength", len(manifest["jobs"]), "paired groups", a.out / "report.md")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
