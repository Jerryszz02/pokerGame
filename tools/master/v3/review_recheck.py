"""Check adverse development cells once on fresh rotations without pooling."""
from collections import defaultdict
import argparse
import json
import os
from pathlib import Path

from batch import run, digest
from report import interval, read
from review_matches import PLAN, STYLES_FIVE, verify_schedule
from series import verify_groups


def targets(reviews, matches):
    cells = {("table",key) for key in reviews["table"]["paired"]["hard"]["cells"]}
    cells.update(("single",key) for key in reviews["single"]["paired"]["hard"]["cells"]
                 if key.startswith("4/50/"))
    cells.add(("profile", "4/50/legacy_hard/Balanced"))
    cells.add(("equal", "6/50/legacy_medium/all"))
    for mode, data in reviews.items():
        for stats in data["paired"].values():
            cells.update((mode,key) for key,value in stats["cells"].items() if value[2] < 0)
    extra = {key for key,value in matches.items() if key.startswith("stress/") or value["paired"][2] < 0}
    return sorted(cells), sorted(extra)


def design(root, count):
    if count < 10 or count % 5:
        raise ValueError("Use complete public style cycles")
    plan = json.loads(PLAN.read_text())
    grids, reviews, manifest = {}, {}, {}
    clocks = defaultdict(list)
    for mode in (*plan["grids"], "endurance"):
        folder = root / ("final-endurance" if mode=="endurance" else "final-review-"+mode)
        jobs = verify_schedule(folder, plan, mode)
        grids[mode] = jobs
        if mode != "endurance":
            reviews[mode] = json.loads((folder / "review.json").read_text())
            manifest[mode] = reviews[mode]["source"]["manifest"]
        else:
            matches = json.loads((root / "final-matches.json").read_text())
            manifest[mode] = matches["manifest"]
        if manifest[mode] != digest(folder/"manifest.json"):
            raise ValueError("Mismatched development report")
        for i, job in enumerate(jobs):
            paths = list(folder.glob(f"{i:03}-*.seconds"))
            cost = sum(float(p.read_text()) for p in paths)/job["count"]
            if not cost > 0:
                raise ValueError("Missing cell duration")
            clocks[key(job,mode)].append(cost)
    cells, extra = targets(reviews,matches["cells"])
    specs = {"paired_trace":[], "endurance":[]}
    costs = []
    for mode, cell in cells:
        n,bb,pool,style = cell.split("/")
        source = "single" if mode=="profile" else mode
        prototype = grids[source][0]
        job = dict(split="dev-recheck-"+mode, n=int(n), bb=int(bb), pool=pool,
                   arms=prototype["arms"], controls=prototype["controls"], table=source=="table",
                   count=count, ms=prototype["ms"])
        if style!="all":
            job["style"] = style
        costs.append(max(clocks[key(job,source)]))
        specs["paired_trace"].append(job)
    for job in grids["endurance"]:
        if f"{job['kind']}/{job['bb']}" in extra:
            specs["endurance"].append(dict(job,split="dev-recheck-"+job["kind"],count=count))
            costs.append(max(clocks[key(job,"endurance")]))
    return dict(scope="development",original=manifest,groups_per_cell=count,
                estimated_seconds=round(sum(costs)*count,1),specs=specs)


def key(job,mode):
    return (mode,job["n"],job["bb"],job["pool"],job.get("kind",""),job.get("style") if mode=="table" else None)


def recheck(root, schedule, deadline):
    build = json.loads((Path(os.environ["M3_LAB"]) / "lab.json").read_text())
    if any(build[k]!=v for k,v in json.loads(PLAN.read_text())["lab"].items()):
        raise ValueError("Recheck requires the original timed runtime")
    path = root/"final-recheck-plan.json"
    if path.exists() and json.loads(path.read_text()) != schedule:
        raise ValueError("Do not resize a recheck after scheduling")
    path.write_text(json.dumps(schedule,indent=2)+"\n")
    report = {"scope":"independent development recheck", "seconds":0, "cells":{}}
    for entry,jobs in schedule["specs"].items():
        folder = root/("final-recheck-"+entry)
        run(folder,dict(entry=entry,jobs=jobs),deadline,1 if entry=="endurance" else 5)
        rows, elapsed = read(folder)
        if entry=="paired_trace":
            verify_groups(rows,jobs)
        report["seconds"] += elapsed
        by_stream = {r["stream"]:r for r in rows}
        for job in jobs:
            group = []
            duel = job.get("kind")=="duel"
            pool = "hard" if duel else job["pool"]
            for i in range(job["count"]):
                style = "default" if duel else job.get("style",STYLES_FIVE[i%5])
                stream = "/".join(map(str,(job["split"],job["n"],job["bb"],pool,style,i)))
                group.append(by_stream.pop(stream))
            rivals = job.get("controls",[] if duel else ["hard"])
            if any(set(r["scores"])!={"candidate",*rivals} for r in group):
                raise ValueError("Unexpected comparator in recheck")
            label = "/".join(map(str,(job["split"],job["n"],job["bb"],pool,job.get("style","all"))))
            summary = dict(groups=len(group),fallback={k:sum(r["fallback"][k] for r in group)
                                                       for k in group[0]["scores"]})
            for rival in rivals or ["zero"]:
                summary[rival] = interval([r["scores"]["candidate"]-r["scores"].get(rival,0) for r in group])
            report["cells"][label] = summary
        if by_stream:
            raise ValueError("Unexpected recheck stream")
    (root/"final-recheck.json").write_text(json.dumps(report,indent=2)+"\n")
    print("Rechecked",len(report["cells"]),"cells, seconds",report["seconds"])


def export_report(root, schedule, path):
    import numpy as np
    from synthesis import compare, load
    plan = root/"final-recheck-plan.json"
    if json.loads(plan.read_text()) != schedule:
        raise ValueError("Recheck does not match the recorded plan")
    data, _ = load(root/"final-recheck-paired_trace")
    report = json.loads((root/"final-recheck.json").read_text())
    report["recheck_plan_sha256"] = digest(plan)
    report["process_seconds"] = round(report.pop("seconds"),3)
    report["resamples"] = 20000
    report["aggregates"] = {}
    rng = np.random.default_rng(724522)
    for mode in ("single","table"):
        rows = [r for r in data if r["stream"].startswith(f"dev-recheck-{mode}/")]
        summary = report["aggregates"][mode] = {}
        for other in ("hard","master_v2"):
            stats = compare(rows,"candidate",other,rng,report["resamples"])
            summary[other] = {k:stats[k] for k in ("mean","ci95","pools","groups")}
    path.write_text(json.dumps(report,indent=2)+"\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--count",type=int,required=True)
    parser.add_argument("--deadline",type=float,help="Unix time. Omit to estimate cost only.")
    parser.add_argument("--report",type=Path,help="Export the completed paired recheck including estimates.")
    args = parser.parse_args()
    schedule = design(args.root, args.count)
    print("Estimated seconds",schedule["estimated_seconds"],flush=True)
    if args.deadline is not None:
        recheck(args.root,schedule,args.deadline)
    if args.report:
        export_report(args.root,schedule,args.report)
