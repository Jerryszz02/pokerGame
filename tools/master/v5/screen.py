"""Report predeclared promotion gates without picking the most profitable seed."""
import json
from match_report import REPORTS
from lab import DOC, DATA, atomic, sha, queue
from train import CELLS


def measure(section):
    return dict(mean=section["mean"],batches=[b["mean"] for b in section["batches"]],
                interval=section["interval"],groups=section["groups"])


def study(label,target):
    path = REPORTS/f"dev-{label}-{target}-screen.json"
    if not path.exists():
        return None
    raw = json.loads(path.read_text())
    rows = {}
    for key,value in raw["contrasts"].items():
        overall = value["overall"]
        summary = dict(measure(overall),by_seed={s:measure(x) for s,x in overall["seeds"].items()},
                       sources={k:measure(x) for k,x in overall["sources"].items()},
                       excluding={k:measure(x) for k,x in overall["excluding"].items()},
                       tables={k:measure(x) for k,x in value["by_table"].items()},
                       multi=measure(value["multi"]) if "multi" in value else None)
        if "fixed" in value:
            summary["fixed"] = {k:measure(x) for k,x in value["fixed"].items()}
        rows[key] = summary
    return dict(groups=raw["groups"],hands=raw["hands_per_arm"],source=raw["source"],
                report=sha(path),fallback={k:x["fallback"] for k,x in raw["actions"].items()},
                comparisons=rows)


def effects(raw,timed=False):
    if not raw:
        return None
    tests = {}
    for label in ("all","4-50"):
        for key,minimum in [("F-S",10),("F-T",5),("F-r9",0),("F-m4",0)]+([] if timed else [("T-U",0)]):
            stat = raw["contrasts"][key]
            row = stat["overall"] if label=="all" else stat["by_table"]["4-50"]
            x = measure(row)
            x["seeds_positive"] = sum(v["mean"]>0 for v in row["seeds"].values())
            x["pass"] = x["mean"]>0
            if key not in ("F-r9","F-m4"):
                x["pass"] &= min(x["batches"])>0
            if minimum:
                x["pass"] &= x["mean"]>=minimum and x["seeds_positive"]>=2
            tests[label+"/"+key] = x
    return tests


def qualify(raw,table=False):
    if not raw:
        return None
    rows = raw["contrasts"]
    gates = {}
    for key,threshold in [("F-r9",10 if table else 20),("F-hard",20 if table else 40)]:
        row = rows[key]["overall"]
        gates[key] = min(x["mean"] for x in row["batches"])>0 and row["mean"]>=threshold
    if not table:
        gates["multi"] = rows["F-r9"]["multi"]["mean"]>0
        for k,x in rows["F"]["overall"]["sources"].items():
            gates["profitable_"+k] = x["mean"]>0
    return gates


def report(target):
    evidence = {}
    full = {}
    for label in ("debug","effect","locate","qualify","equal","table","local"):
        result = study(label,target)
        if result is not None:
            evidence[label] = result
            full[label] = json.loads((REPORTS/f"dev-{label}-{target}-screen.json").read_text())
    return dict(evidence=evidence,effect=effects(full.get("effect")),equal=effects(full.get("equal"),True),
                single=qualify(full.get("qualify")),table=qualify(full.get("table"),True))


if __name__=="__main__":
    with queue():
        atomic(DOC/"screen.json",report(400000))
