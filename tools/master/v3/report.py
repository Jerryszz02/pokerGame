"""Descriptive development intervals. No blind-test inference or early promotion."""
import collections
import json
import math
from pathlib import Path
import statistics as st
import sys
from batch import digest


def read(folder):
    manifest = json.loads((folder / "manifest.json").read_text())
    rows = []
    seconds = 0
    for p in sorted(folder.glob("*.jsonl")):
        if digest(p) != p.with_suffix(".sha").read_text():
            raise ValueError("Changed checkpoint")
        rows.extend(json.loads(line) for line in p.open())
        seconds += float(p.with_suffix(".seconds").read_text())
    if len(rows) != sum(job["count"] for job in manifest["spec"]["jobs"]):
        raise ValueError("Incomplete batch")
    for row in rows:
        if "reference" in row:
            row["actions"] = {k:int(v) for k,v in row["actions"].items()}
            for ref in row["reference"]:
                ref["best"] = int(ref["best"])
    return rows, round(seconds, 3)


def interval(values):
    if not values:
        return None
    m = st.mean(values)
    radius = 1.96 * st.stdev(values) / math.sqrt(len(values)) if len(values)>1 else None
    return [round(x,3) for x in ([m,m-radius,m+radius] if radius is not None else [m])]


def policy_value(row, ref, arm):
    mix = row.get("mixtures",{}).get(arm,[[row["actions"][arm],1]])
    if any(int(j) != j or not 0 <= j < len(ref["values"]) or not 0 <= p <= 1 for j,p in mix):
        raise ValueError("Invalid action index or probability")
    if abs(sum(p for _,p in mix)-1)>1e-7:
        raise ValueError("Invalid action distribution")
    return sum(ref["values"][int(j)]*p for j,p in mix)


def loss(group):
    out = {"n":len(group)}
    if not group:
        return out
    for arm in group[0]["actions"]:
        scores = collections.defaultdict(list)
        errors = collections.defaultdict(list)
        costly = []
        for row in group:
            idx = row["actions"][arm]
            move = row["moves"][idx]["action_type"]
            losses = []
            for ref in row["reference"]:
                v = ref["values"]
                regret = v[ref["best"]] - policy_value(row, ref, arm)
                scores[str(ref["bias"])].append(regret)
                losses.append(regret)
            avg = st.mean(losses)
            scores["pooled"].append(avg)
            realized = st.mean(r["values"][r["best"]]-r["values"][idx] for r in row["reference"])
            if realized > 0:
                best = collections.Counter(r["best"] for r in row["reference"]).most_common(1)[0][0]
                if best == idx:
                    continue
                optimal = row["moves"][best]["action_type"]
                category = {"all_in":"shove","raise":"size","fold":"fold"}.get(move,"call")
                if move in ("call","check") and optimal in ("raise","all_in"):
                    category = "missed_raise"
                errors[category].append(realized)
                costly.append((round(realized,2),row["tag"],move,optimal))
        out[arm] = {k:interval(vals) for k,vals in scores.items()}
        out[arm].update(realized_errors={k:[len(v),round(sum(v),2)] for k,v in errors.items()},
                        worst=sorted(costly,reverse=True)[:3])
        for other in group[0]["actions"]:
            if arm == other:
                continue
            out[arm]["vs_"+other] = interval([st.mean(
                policy_value(row,r,arm) - policy_value(row,r,other)
                for r in row["reference"]) for row in group])
    return out


def arena(rows):
    out = {"groups":len(rows)}
    for arm in rows[0]["scores"]:
        us = sorted(t for r in rows for t in r["us"][arm])
        out[arm] = {"score":interval([r["scores"][arm] for r in rows]),
                    "fallback":sum(r["fallback"][arm] for r in rows),"n":len(us),
                    "ms":[round(us[math.ceil(q*len(us))-1]/1000,3) for q in (.5,.95,.99,1)]}
        for b in rows[0]["scores"]:
            if b != arm:
                out[arm]["vs_"+b] = interval([r["scores"][arm]-r["scores"][b] for r in rows])
    return out


def report(folder):
    rows, seconds = read(folder)
    out = {"seconds":seconds,"rows":len(rows)}
    if "reference" in rows[0]:
        for name, keep in {"natural":lambda x:not x["stress"],"stress":lambda x:x["stress"],
                           "high":lambda x:x["high"],"new":lambda x:x["new_risk"]}.items():
            out[name] = loss([x for x in rows if keep(x)])
    elif "same" in rows[0]:
        out["differences"] = sum(not r["same"] for r in rows)
    else:
        out["all"] = arena(rows)
        for split in sorted(set(r["stream"].split("/")[0] for r in rows)):
            out[split] = arena([r for r in rows if r["stream"].split("/")[0]==split])
    return out


if __name__ == "__main__":
    print(json.dumps(report(Path(sys.argv[1])),indent=2,sort_keys=True))
