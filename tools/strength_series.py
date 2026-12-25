"""Paired multi-batch statistics and frozen cross-checkout development comparisons."""
import argparse
from collections import Counter, defaultdict
from math import ceil
from pathlib import Path
from statistics import NormalDist, mean, variance

from strength import check, digest, dump, fixed_trace, read
from strength_report import require, score


def alpha(round_number):
    require(round_number >= 1, "Round numbers start at one")
    return .05 / (round_number * (round_number + 1) * 8)


def sample_size(cells, round_number, precision):
    """Per cell per independent batch, for two equally sized batches."""
    require(precision > 0 and cells and min(map(len, cells.values())) >= 2, "Need pilot replication")
    v = sum(variance(xs) for xs in cells.values()) / len(cells) ** 2
    z = NormalDist().inv_cdf(1 - alpha(round_number))
    return max(30, ceil(v * (z / precision) ** 2 / 2))


def estimate(cells, round_number, seed=711123):
    """One sample = all rotations for one paired deal. Never pool individual hands."""
    import numpy as np
    tail = alpha(round_number)
    draws = max(100000, ceil(500 / tail))
    rng = np.random.default_rng(seed)
    total = np.zeros(draws)
    variance_terms = []
    sections = {}
    batches = defaultdict(list)
    require(len(cells) == 2 and set(cells[0]) == set(cells[1]) and cells[0], "Both batches required")
    sizes = {len(x) for matrix in cells for x in matrix.values()}
    require(len(sizes) == 1 and min(sizes) >= 30, "Unbalanced or undersized batches")
    for batch, matrix in enumerate(cells):
        for cell, values in sorted(matrix.items()):
            data = np.asarray(values, dtype=float)
            require(np.isfinite(data).all(), "Non-finite score")
            n = len(data)
            variance_terms.append(float(data.var(ddof=1)) / n)
            samples = np.empty(draws)
            step = max(1, 1000000 // n)
            for i in range(0, draws, step):
                rows = min(step, draws - i)
                samples[i:i+rows] = data[rng.integers(n, size=(rows, n))].mean(axis=1)
            total += samples
            batches[batch].append(float(data.mean()))
            for label in ("HU" if cell.startswith("2p-") else "multi", cell.split("-")[-1]):
                if label not in sections:
                    sections[label] = [np.zeros(draws), []]
                sections[label][0] += samples
                sections[label][1].append(float(data.mean()))
    def interval(samples):
        return np.quantile(samples, [.025, .975], method="inverted_cdf").tolist()
    batch_means = list(map(mean, batches.values()))
    count = 2 * len(cells[0])
    result = {}
    for label, (acc, points) in sections.items():
        result[label] = dict(mean=mean(points), ci95=interval(acc / len(points)))
        if label.startswith("s") and len(points) < count:
            result[label]["without"] = (sum(batch_means) * len(cells[0]) - sum(points)) / (count - len(points))
    total /= count
    # Guard small strata against the downward variance bias of resampling n
    # observations from an empirical distribution of size n. Never raise the bound.
    lower = float(np.quantile(total, tail, method="inverted_cdf"))
    if sum(variance_terms):
        df = sum(variance_terms)**2 / sum(v*v / (n-1) for v in variance_terms)
        critical = np.quantile(rng.standard_t(df, size=max(1000000, draws)), 1-tail)
        guard = mean(batch_means) - float(critical) * sum(variance_terms)**.5 / count
        lower = min(lower, guard)
    return dict(mean=mean(batch_means), lower=lower,
                ci95=interval(total), alpha=tail, draws=draws, batches=batch_means,
                sections=result, nondegenerate=bool(total.std() > 0))


def passes(result, table):
    sections = result["sections"]
    if not result["nondegenerate"] or min(result["batches"]) <= 0:
        return False
    if table:
        styles = [v for k, v in sections.items() if k.startswith("s")]
        return (len(styles) == 3 and sum(x["mean"] > 0 for x in styles) >= 2
                and result["mean"] >= 10 and result["lower"] > 0)
    pools = [v for k, v in sections.items() if k.startswith("s")]
    return (len(pools) == 4 and all(v["without"] > 0 for v in pools)
            and all(sections[k]["mean"] > 0 for k in ("HU", "multi"))
            and result["mean"] >= 20 and result["lower"] > 10)


def load_manifest(folder):
    manifest = read(folder / "manifest.json")
    require(digest(manifest) == (folder / "manifest.sha256").read_text(), "Changed plan")
    return manifest


def verified(folder, manifest):
    complete = read(folder / "state.json")["complete"]
    require(len(complete) == len(manifest["jobs"]), "Incomplete run")
    for job in manifest["jobs"]:
        group = check(folder / (job["id"] + ".json"), job, manifest["config"])
        require(digest(group) == complete[job["id"]], "Unverified group")
        yield group


def compare(new, old, round_number):
    """Same-arm version delta across isolated checkouts. Require unchanged fixed controls."""
    a, b = map(load_manifest, (new, old))
    require(a["split"] == b["split"] == "dev" and a["jobs"] == b["jobs"]
            and a["engine"] == b["engine"] and a["rules"] == b["rules"], "Different deals or engines")
    left, right = (m["config"].copy() for m in (a, b))
    arm, control = left["arms"]
    for config in (left, right):
        config["versions"] = {k: v for k, v in config["versions"].items() if k != arm}
    require(arm != control and left == right and all(arm not in j["pool"] for j in a["jobs"]),
            "Use the same independent control, roster and budgets")
    cells = defaultdict(list)
    for x, y in zip(verified(new, a), verified(old, b)):
        if not left["timed"]:
            require(fixed_trace(x["arms"][1]) == fixed_trace(y["arms"][1]), "Control drift")
        job = x["job"]
        values = [score(g["arms"][0], job["bb"], left["mode"]) for g in (x, y)]
        cells[job["cell"]].append((values[0] - values[1]) * (-1 if left["table"] else 1))
    return dict(sources=[a["source"], b["source"]], mean=mean(map(mean, cells.values())),
                cells={k: mean(v) for k, v in cells.items()}, groups=sum(map(len, cells.values())),
                projected=sample_size(cells, round_number, 5 if left["table"] else 10)
                if min(map(len, cells.values())) >= 2 else None)


class Timing:
    def __init__(self):
        self.times = defaultdict(list)
        self.reasons = defaultdict(Counter)

    def add(self, game):
        for hand in game["hands"]:
            for row in hand["actions"]:
                info = row["diagnostics"]
                policy = info["strategy_id"]
                if info["time_ms"] < 0:
                    continue
                self.times[policy].append(row["duration_us"] / 1000)
                reasons = self.reasons[policy]
                reasons["timeout"] += info["stop_reason"] == "time_budget"
                reasons["over"] += row["duration_us"] > 1000 * info["time_ms"]
                reasons[info["fallback_strategy"] or "direct"] += 1
                if "source" in row:
                    reasons["source/" + row["source"]] += 1

    def results(self, budgets):
        out = {}
        for policy, ms in budgets.items():
            t = sorted(self.times[policy])
            n = len(t)
            reasons = self.reasons[policy]
            p95, p99 = (t[ceil(n * q) - 1] if n else None for q in (.95, .99))
            out[policy] = dict(n=n, p95=p95, p99=p99, counts=dict(reasons),
                               passed=n >= 2000 and p95 <= ms and p99 <= 1.1 * ms
                               and reasons["check_fold"] <= .005 * n)
        return out


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("new", type=Path)
    p.add_argument("old", type=Path)
    p.add_argument("--round", type=int, default=1)
    p.add_argument("--out", type=Path, required=True)
    args = p.parse_args()
    dump(args.out, compare(args.new, args.old, args.round))
