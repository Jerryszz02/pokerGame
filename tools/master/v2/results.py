"""Read only sealed cohorts. Pair full rotations and keep hand-level diagnostics separate."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import os
from statistics import mean

from challenge import CORE, M2, locked, require, st, verified
from study import interval
from strength_report import score
from strength_series import Timing, estimate, sample_size


def analyze(args):
    spec = locked(args)
    root = args.root
    seals = st.read(root / "sealed.json")
    require(set(seals) == {part["name"] for part in spec["parts"]}, "Incomplete lock")
    cells = defaultdict(lambda: defaultdict(list))
    raw = defaultdict(lambda: defaultdict(list))
    costs = Counter()
    times = defaultdict(Timing)
    events = defaultdict(Counter)
    examples = {}
    sessions = defaultdict(Counter)
    groups = Counter()
    for part in spec["parts"]:
        name = part["name"]
        kind, batch = name.rsplit("-", 1)
        cfg = part["config"]
        for group in verified(root, part, seals):
            job = group["job"]
            bb = job["bb"]
            groups[kind] += 1
            costs[kind] += group["duration_us"] / 1e6
            values = []
            for policy, arm in zip(cfg["arms"], group["arms"]):
                value = score(arm, bb, cfg["mode"])
                raw[kind, policy][job["cell"]].append(value)
                values.append(value)
                for game in arm:
                    if cfg["timed"]:
                        times[kind.split("-")[0]].add(game)
                    label = kind + "/" + policy
                    if cfg["mode"] != "reset":
                        session = sessions[label]
                        session["games"] += 1
                        session[game["outcome"]] += 1
                        session["hands"] += len(game["hands"])
                        if game["hands"][-1]["end"][0] == 0:
                            session["busts"] += 1
                            session["bust_hands"] += len(game["hands"])
                    for index, hand in enumerate(game["hands"]):
                        if cfg["mode"] != "reset" and index >= len(game["hands"])/2:
                            session["late_bb"] += (hand["end"][0] - hand["start"][0])/bb
                            session["late_hands"] += 1
                        raises = Counter()
                        for row in hand["actions"]:
                            raises[row["street"]] += int(row["increased_current_bet"])
                            if (row["actor"] == 0) == cfg["table"]:
                                continue
                            net = (hand["end"][row["actor"]] - hand["start"][row["actor"]])/bb
                            counts = events[label]
                            counts["decisions"] += 1
                            counts["reraise_spots"] += raises[row["street"]] - int(row["increased_current_bet"]) >= 2
                            counts["unexpected"] += row.get("off_tree", False)
                            counts[row.get("solver", "base")] += 1
                            counts["pending"] += row.get("pending_search", False)
                            counts["source/" + row.get("source", "unspecified")] += 1
                            counts["fallback/" + (row["diagnostics"]["fallback_strategy"] or "none")] += 1
                            if not row["all_in"]:
                                continue
                            how = "shove" if row["increased_current_bet"] else "call_off"
                            counts[how] += 1
                            counts[how + "_net_bb"] += net
                            counts[how + "_loss_bb"] += min(0, net)
                            key = label + "/" + how
                            if net < examples.get(key, {}).get("net", 0):
                                examples[key] = dict(net=net, part=name, group=job["id"],
                                    rotation=game["rotation"], hand=index+1, seat=row["actor"],
                                    street=row["street"], action=row["action"], paid=row["paid"],
                                    pot=row["pot_before"], board=row["board_before"],
                                    source=row.get("source"), solver=row.get("solver"))
            for old, value in zip(cfg["arms"][1:], values[1:]):
                diff = (values[0] - value) * (-1 if cfg["table"] else 1)
                cells[kind, old, int(batch)][job["cell"]].append(diff)
    results = {}
    for kind, old, batch in cells:
        if batch != 0:
            continue
        data = cells[kind, old, 0]
        key = kind + "/" + old
        main = kind in ("individual", "table")
        if main and not spec["pilot"]:
            pair = [data, cells[kind, old, 1]]
            r = estimate(pair, 1)
            merged = {k: pair[0][k] + pair[1][k] for k in data}
            r["half_width95"] = (r["ci95"][1]-r["ci95"][0])/2
            r["cells"] = {k: mean(v) for k, v in merged.items()}
        else:
            merged = data if len(spec["seeds"]) == 1 else {k: v + cells[kind, old, 1][k] for k, v in data.items()}
            # Keep batches distinct even in the exploratory bootstrap.
            strata = {f"{b}/{k}": v for (a, p, b), mm in cells.items()
                      if a == kind and p == old for k, v in mm.items()}
            point, lo, hi = interval(strata)
            r = dict(mean=point, ci95=[lo, hi], cells={k: mean(v) for k, v in merged.items()})
        if main and old == "hard":
            r["projected_groups"] = sample_size(merged, 1, 5 if kind == "table" else 10)
            r["projected_all_arm_hours"] = r["projected_groups"] * len(merged) * 2 * costs[kind]/groups[kind]/3600
        results[key] = r
    return dict(pilot=spec["pilot"], samples=spec["samples"], source=spec["source"],
                lock=st.digest(spec), estimates=results, groups=groups, seconds=costs,
                scores={kind+"/"+policy: mean(map(mean, mm.values())) for (kind, policy), mm in raw.items()},
                events=events, worst=examples, sessions=sessions,
                timing={k: t.results(dict(zip(CORE, [1200, 600] if k == "actual" else [900, 900])))
                        for k, t in times.items()})


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root", type=Path)
    p.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    args = p.parse_args()
    result = analyze(args)
    st.dump(args.root / "results.json", result)
    print("PASS sealed analysis", result["groups"], result["seconds"])
