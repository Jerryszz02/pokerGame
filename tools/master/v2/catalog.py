"""Keep compact, independently checkable training manifests and paired development contrasts."""
import argparse
from collections import Counter
import json
from pathlib import Path

from series import LEVELS, SEEDS, SHARDS, sha
from study import interval, st


def collect(root):
    manifest = []
    for factor in LEVELS:
        for seed in SEEDS:
            for n, d in SHARDS:
                stem = root / "train" / str(seed) / str(factor) / f"{n}p-{d}bb"
                info = st.read(stem.with_suffix(".json"))
                info.pop("examples")
                info.update(level=factor, stream=seed, checkpoint=sha(stem.with_suffix(".checkpoint")))
                if info["sha256"] != sha(stem.with_suffix(".bin")):
                    raise ValueError("Unexpected runtime file")
                manifest.append(info)
    return manifest


def actions(folder):
    manifest = st.read(folder / "manifest.json")
    counts = Counter()
    worst = None
    for job in manifest["jobs"]:
        group = st.check(folder / (job["id"] + ".json"), job, manifest["config"])
        for game in group["arms"][0]:
            hand = game["hands"][0]
            net = (hand["end"][0] - hand["start"][0]) / job["bb"]
            for row in hand["actions"]:
                if row["actor"] or not row["all_in"]:
                    continue
                move = "shove" if row["increased_current_bet"] else "call_off"
                counts[move] += 1
                counts[move + "_bb"] += net
                if worst is None or net < worst["net"]:
                    worst = dict(net=net, move=move, group=job["id"], rotation=game["rotation"],
                                 street=row["street"], paid=row["paid"], pot=row["pot_before"])
    return dict(counts=counts, worst=worst)


def ablation(root):
    result = {}
    for path in sorted((root / "dev").glob("*/metrics.json")):
        folder = path.parent
        manifest = st.read(folder / "manifest.json")
        m = st.read(path)
        result[folder.name] = {**m, **actions(folder), "source": manifest["source"],
                               "deals": st.digest(manifest["jobs"])}
    for label, r in result.items():
        cohort = label.split("-")[0]
        baseline = next(row for k, row in result.items() if k.startswith(dict(
            review="review-prior-", solver="solver-guard-", screen="screen-prior-", confirm="confirm-both-")[cohort]))
        if r["deals"] != baseline["deals"]:
            raise ValueError("Unpaired development groups")
        size = 2 if cohort == "confirm" else 3
        delta = [x-y for x, y in zip(r["scores"], baseline["scores"], strict=True)]
        r["vs_baseline"] = interval({i: delta[i:i+size] for i in range(0, len(delta), size)})
    for r in result.values():
        del r["scores"]
    return result


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root", type=Path)
    p.add_argument("out", type=Path)
    args = p.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    catalog = collect(args.root)
    (args.out / "shards.jsonl").write_text("".join(json.dumps(m, sort_keys=True) + "\n" for m in catalog))
    st.dump(args.out / "development.json", ablation(args.root))
    audits = {}
    for seed in SEEDS:
        for factor in LEVELS:
            log = (args.root / "audit" / f"{seed}-{factor}.log").read_text()
            if "ERROR:" in log or "PASS replay " not in log:
                raise ValueError("Failed library audit")
            audits[f"{seed}-{factor}"] = json.loads(log.split("PASS replay ")[1])
    st.dump(args.out / "quantization.json", audits)
