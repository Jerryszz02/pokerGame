"""Operator ledger for phase 5 only. Freeze both batches before any challenge scores."""
import argparse
import os
from pathlib import Path
import secrets
import sys
import time

from series import ROOT, sha
sys.path.insert(0, str(ROOT / "tools"))
import strength as st
from strength_report import require
from strength_round import WORK
from strength_series import alpha

M2 = "master_v2"
CORE = [M2, "hard"]
ROSTER = CORE + list(st.LEGACY) + ["medium", "hell", "master"]
WORKLOAD = {k: list(map(int, v.split(","))) for k, v in WORK.items()}
FIXTURES = ROOT / "tests/fixtures/master_v2"


def design(pilot):
    for matrix in ("individual", "table"):
        yield matrix, matrix, 2 if pilot else 30, ROSTER, {}, "reset"
    if pilot:
        return
    for name, n, clocks in [("actual", 6, [1200, 600]), ("equal", 3, [900, 900])]:
        for matrix in ("individual", "table"):
            yield name + "-" + matrix, matrix, n, CORE, dict(zip(CORE, clocks)), "reset"
    for old in ROSTER[1:]:
        yield "duel-" + old, "duel", 4, [M2, old], {}, "reset"
    yield "stress", "stress", 2, CORE, {}, "reset"
    yield "match", "custom", 2, CORE, {}, "match"
    yield "night", "custom", 2, CORE, {}, "night"


def matrix_plan(args, trial, batch, seed):
    name, matrix, groups, arms, clocks, mode = trial
    split = "dev" if args.pilot else "blind"
    label = f"master-v2/{split}/{name}/{batch}"
    flags = ["--hero", M2, "--out", ".", "--matrix", matrix, "--seed", str(seed),
             "--split", split, "--lock-only", "--batch", label, "--groups", str(groups),
             "--mode", mode]
    if mode == "match":
        flags += ["--seats", "4", "--stacks", "50", "--bb", "20", "--pool", "legacy_medium"]
    config = None
    for old in arms[1:]:
        part, deals = st.plan(st.options(flags + ["--control", old]))
        if config is None:
            config, jobs = part, deals
        require(jobs == deals, "Mismatched deals")
        config["versions"].update(part["versions"])
    budgets = dict(WORKLOAD, master_v2=[args.samples, 4])
    config.update(arms=arms, timed=bool(clocks), reuse=not clocks, clocks=clocks,
                  budgets={k: budgets[k] for k in arms if k in budgets})
    return dict(config=config, jobs=jobs, name=f"{name}-{batch}", batch=batch,
                workers=1 if clocks else 2, hours=4)


def freeze(args):
    pilot = args.pilot
    require(args.samples > 0, "Invalid workload")
    root = args.root
    require(not root.exists(), "Use a fresh ledger")
    tables = {p.name: sha(p) for p in FIXTURES.glob("*.bin")}
    require(len(tables) == 20, "Need all 20 tables")
    evidence = None
    if not pilot:
        require(args.evidence is not None, "Pilot required")
        evidence = st.read(args.evidence)
        require(evidence["pilot"] and evidence["source"] == st.fingerprint()
                and evidence["samples"] == args.samples, "Pilot mismatch")
    seeds = [3076951] if pilot else secrets.SystemRandom().sample(range(1 << 52), 2)
    parts = [matrix_plan(args, trial, batch, seed) for trial in design(pilot)
             for batch, seed in enumerate(seeds)]
    streams = [j["stream"] for p in parts for j in p["jobs"]]
    deals = [j["deal"] for p in parts for j in p["jobs"]]
    require(len(set(streams)) == len(set(deals)) == len(deals), "Duplicate streams")
    spec = dict(pilot=pilot, samples=args.samples, source=st.fingerprint(), controller=sha(Path(__file__)),
                engine=st.engine_version(args), parts=parts, seeds=seeds, tables=tables,
                work=WORKLOAD, alpha=alpha(1), archive="e97362d01f5024182056d8ece76819795b58850d",
                weights="equal batch, equal scenario, whole rotation per observation",
                stopping="all registered deals or invalid; no interim scoring or extension",
                primary="fixed M2 minus C4 individual, negative fixed-player difference at table",
                reversal="one new cohort of 3 groups per cell if the aggregate fixed 95% CI is below zero",
                evidence=evidence)
    root.mkdir(mode=0o700, parents=True)
    st.dump(root / "lock.json", spec)
    (root / "lock.sha256").write_text(st.digest(spec))
    print("Registered", len(parts), "parts", len(deals), "groups", st.digest(spec), flush=True)


def locked(args):
    spec = st.read(args.root / "lock.json")
    require(st.digest(spec) == (args.root / "lock.sha256").read_text()
            and spec["engine"] == st.engine_version(args) and spec["controller"] == sha(Path(__file__))
            and spec["source"] == st.fingerprint(), "Changed lock, engine or implementation")
    return spec


def execute(args):
    spec = locked(args)
    for part in sorted(spec["parts"], key=lambda p: p["config"]["timed"]):
        folder = args.root / part["name"]
        folder.mkdir(exist_ok=True)
        worker = argparse.Namespace(godot=args.godot, out=folder)
        while True:
            start = time.monotonic()
            try:
                st.run(worker, part)
                break
            except ValueError as error:
                if time.monotonic() - start < 4*3600 - 1 or "ERROR:" in str(error):
                    raise
        state = st.read(folder / "state.json")
        require(len(state["complete"]) == len(part["jobs"]), "Partial part")
        print("Sealed", part["name"], len(state["complete"]), flush=True)
    locked(args)
    seals = {p["name"]: sha(args.root / p["name"] / "state.json") for p in spec["parts"]}
    st.dump(args.root / "sealed.json", seals)


def verified(root, part, seals):
    folder = root / part["name"]
    require(seals[part["name"]] == sha(folder / "state.json"), "Changed state")
    state = st.read(folder / "state.json")
    for job in part["jobs"]:
        data = st.check(folder / (job["id"] + ".json"), job, part["config"])
        require(st.digest(data) == state["complete"][job["id"]], "Changed result")
        yield data


def repeat(args):
    """A separately locked, non-pooled confirmation only after initial disclosure."""
    spec = locked(args)
    results = st.read(args.root / "results.json")
    require(not spec["pilot"] and results["lock"] == st.digest(spec), "Need final disclosure")
    root = args.root / "reverse"
    if not root.exists():
        args.pilot = False
        args.samples = spec["samples"]
        seed = secrets.randbits(52)
        parts = []
        for kind in ("individual", "table"):
            reverse = [old for old in ROSTER[1:] if results["estimates"][kind+"/"+old]["ci95"][1] < 0]
            if reverse:
                parts.append(matrix_plan(args, ("reverse-"+kind, kind, 3, [M2]+reverse, {}, "reset"), 0, seed))
        root.mkdir(mode=0o700)
        review = dict(spec, parts=parts, seeds=[seed], parent=results["lock"])
        st.dump(root / "lock.json", review)
        (root / "lock.sha256").write_text(st.digest(review))
    args.root = root
    execute(args)


def replay(args):
    spec = locked(args)
    seals = st.read(args.root / "sealed.json")
    name, group = args.replay
    part = next(p for p in spec["parts"] if p["name"] == name)
    folder = args.root / name
    require(sha(folder / "state.json") == seals[name] and
            st.read(folder / "state.json")["complete"][group] == st.digest(st.read(folder / (group + ".json"))),
            "Unverified replay source")
    st.replay(argparse.Namespace(godot=args.godot, out=folder, replay=group), part)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root", type=Path)
    p.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    p.add_argument("--freeze", action="store_true")
    p.add_argument("--pilot", action="store_true")
    p.add_argument("--samples", type=int, default=13)
    p.add_argument("--evidence", type=Path)
    p.add_argument("--repeat", action="store_true")
    p.add_argument("--replay", nargs=2, metavar=("PART", "GROUP"))
    args = p.parse_args()
    if args.repeat:
        repeat(args)
    elif args.replay:
        replay(args)
    elif args.freeze:
        freeze(args)
    else:
        execute(args)
