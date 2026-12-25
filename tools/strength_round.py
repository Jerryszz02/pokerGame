"""Operator-only ledger. Freeze two batches before any work. Never print a partial score."""
import argparse
from collections import defaultdict
import os
from pathlib import Path
import secrets
import time

from strength import build_manifest, digest, dump, engine_version, fingerprint, options, plan, read, reuse_control, run
from strength_report import require, score
from strength_series import Timing, alpha, estimate, load_manifest, passes, verified

TIERS = ("legacy_simple", "medium", "hard", "hell", "master")
CLOCKS = dict(zip(TIERS[1:], (300, 600, 900, 1200)))
WORK = dict(zip(TIERS[1:], ("200,1", "32,4", "27,4", "27,4")))


def parts(spec):
    for kind in ("individual", "table", "equal", "match", "stress", "duel"):
        for batch in range(2):
            for high, low in zip(TIERS[1:], TIERS):
                n = spec["counts"][high][kind]
                for start in range(0, n, 30):
                    yield kind, batch, high, low, start, min(30, n - start)


def setup(spec, part, root):
    kind, batch, high, low, start, n = part
    path = root / f"{kind}-{batch}-{high}-{start}"
    matrix = {"equal": "individual", "match": "table"}.get(kind, kind)
    args = ["--out", str(path), "--hero", high, "--control", low, "--matrix", matrix,
            "--seed", str(spec["seeds"][batch]), "--groups", str(n), "--split", "blind",
            "--lock-only", "--batch", f"r{spec['round']}/{kind}/{batch}/{start}"]
    timed = kind in ("table", "equal", "match")
    if kind == "match":
        args.extend(["--mode", "match"])
    for policy in (high, low):
        if policy in WORK:
            args.extend(["--budget", f"{policy}={WORK[policy]}"])
        if timed:
            ms = CLOCKS.get(low, 300) if kind == "equal" else CLOCKS.get(policy, 300)
            args.extend(["--clock", f"{policy}={ms}"])
    if not timed:
        args.extend(["--workers", "2"])
    return options(args)


def freeze(ledger, settings):
    previous = sorted(ledger.glob("r*/lock.json"))
    if previous:
        require((previous[-1].parent / "revealed.json").exists(), "Finish pending round first")
    r = len(previous) + 1
    require(set(settings["heads"]) == set("PABCDE") and
            all(len(v) == 40 for v in settings["heads"].values()), "Need exact P, A-E heads")
    spec = dict(round=r, alpha=alpha(r), seeds=secrets.SystemRandom().sample(range(1 << 60), 2),
                source=fingerprint(), engine=engine_version(options(["--out", "."])),
                clocks=CLOCKS, work=WORK, settings=settings, counts=settings["counts"],
                stopping="all registered groups, then one disclosure", weights="equal batch, equal cells")
    require(settings["tables"] and settings["pilot"], "Record table digests and pilot evidence")
    for high in TIERS[1:]:
        counts = spec["counts"][high]
        for name in ("individual", "table", "equal", "match", "stress", "duel"):
            require(type(counts[name]) is int and counts[name] >= 30, "Need >=30 groups per cell and batch")
        for name in ("individual", "table"):
            require(counts[name] >= settings["pilot"][high][name], "Below precision projection")
    root = ledger / f"r{r:06}"
    for kind in ("individual", "table", "equal", "match", "stress", "duel"):
        for high, low in zip(TIERS[1:], TIERS):
            plan(setup(spec, (kind, 0, high, low, 0, 1), root))
    root.mkdir(mode=0o700)
    dump(root / "lock.json", spec)
    (root / "lock.sha256").write_text(digest(spec))
    print(root.name, digest(spec))


def locked(root):
    spec = read(root / "lock.json")
    require(digest(spec) == (root / "lock.sha256").read_text(), "Changed lock")
    require(spec["source"] == fingerprint() and spec["engine"] == engine_version(options(["--out", "."])),
            "Restore frozen sources and engine")
    return spec


def load_part(a, spec):
    manifest = load_manifest(a.out)
    config, jobs = plan(a)
    require(manifest["config"] == config and manifest["jobs"] == jobs
            and manifest["workers"] == a.workers and manifest["source"] == spec["source"]
            and manifest["engine"] == spec["engine"], "Shard differs from registration")
    return manifest


def execute(root, hours):
    require(0 < hours <= 8, "Invalid slice")
    end = time.monotonic() + hours * 3600
    spec = locked(root)
    require(not (root / "revealed.json").exists(), "Already disclosed")
    for part in parts(spec):
        a = setup(spec, part, root)
        if (a.out / "sealed").exists():
            continue
        if time.monotonic() >= end:
            return
        a.out.mkdir(exist_ok=True)
        if not (a.out / "manifest.sha256").exists():
            manifest = build_manifest(a, *plan(a))
            dump(a.out / "manifest.json", manifest)
            (a.out / "manifest.sha256").write_text(digest(manifest))
        manifest = load_part(a, spec)
        manifest["hours"] = max(.0001, (end - time.monotonic()) / 3600)
        kind, batch, high, low, start, _ = part
        prior = root / f"{kind}-{batch}-{low}-{start}"
        if kind in ("individual", "stress") and (prior / "sealed").exists():
            if len(load_manifest(prior)["jobs"]) == len(manifest["jobs"]):
                require((prior / "sealed").read_text() == digest(read(prior / "state.json")), "Control changed")
                a.control_source = reuse_control(prior, manifest)
        run(a, manifest)
        require(fingerprint() == spec["source"], "Checkout changed during play")
        (a.out / "sealed").write_text(digest(read(a.out / "state.json")))
        print(a.out.name, "sealed", flush=True)


def reveal(root):
    spec = locked(root)
    for part in parts(spec):
        folder = setup(spec, part, root).out
        require((folder / "sealed").exists() and (folder / "sealed").read_text() ==
                digest(read(folder / "state.json")), "No partial disclosure")
    timing = Timing()
    metrics = defaultdict(lambda: [defaultdict(list), defaultdict(list)])
    sessions = defaultdict(lambda: [0, 0, 0, 0, 0])
    for part in parts(spec):
        kind, batch, high, low, _, _ = part
        a = setup(spec, part, root)
        manifest = load_part(a, spec)
        for g in verified(a.out, manifest):
            job = g["job"]
            x, y = [score(arm, job["bb"], a.mode) for arm in g["arms"]]
            delta = {"table": y-x, "match": y-x, "duel": x}.get(kind, x-y)
            metrics[high, kind][batch][job["cell"]].append(delta)
            if kind == "table":
                # Count each tier once. The lower arm is repeated in the adjacent pair.
                for game in g["arms"][0]:
                    timing.add(game)
            if kind == "match":
                for i, arm in enumerate(g["arms"]):
                    for game in arm:
                        h = game["hands"]
                        row = sessions[f"{high}/{i}"]
                        row[0] += 1
                        row[1] += game["outcome"] == "win"
                        row[2] += len(h) if h[-1]["end"][0] == 0 else 0
                        row[3] += h[-1]["end"][0] == 0
                        row[4] += (h[-1]["end"][0] - h[len(h)//2]["start"][0]) / job["bb"]
    result = dict(round=spec["round"], timing=timing.results(CLOCKS), comparisons={}, matches=dict(sessions),
                  status="pending independent checks")
    for (high, kind), values in metrics.items():
        item = estimate(values, spec["round"])
        if kind in ("individual", "table"):
            item["primary_pass"] = passes(item, kind == "table")
        item["review"] = [k for k, v in item["sections"].items() if v["ci95"][1] < 0]
        if item["ci95"][1] < 0:
            item["review"].append("overall")
        result["comparisons"][high + "/" + kind] = item
    dump(root / "revealed.json", result)
    print("Complete. Review equal-time, reverse checks and independent safety evidence.")


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ledger", type=Path)
    parser.add_argument("operation", choices=("freeze", "run", "reveal"))
    parser.add_argument("--settings", type=Path)
    parser.add_argument("--hours", type=float, default=8)
    args = parser.parse_args()
    args.ledger.mkdir(exist_ok=True, parents=True)
    if args.operation == "freeze":
        freeze(args.ledger, read(args.settings))
    else:
        current = sorted(args.ledger.glob("r*/lock.json"))[-1].parent
        if args.operation == "run":
            execute(current, args.hours)
        else:
            reveal(current)
