"""Calibrate a 512-deal unit, then train sequentially without timed play."""
import argparse
import json
from pathlib import Path
import resource
import subprocess
import time
from batch import ENGINE, ROOT, digest

SEEDS = (310771, 810037, 431681)


def train(root, job, deadline):
    stem = root / ("kuhn" if job["toy"] else "holdem")
    stem.mkdir(exist_ok=True, parents=True)
    stem /= ("external-" if job["external"] else "path-") + str(job["seed"])
    job.update(stem=str(stem))
    out = stem.with_suffix(".jsonl")
    cmd = [ENGINE,"--headless","--path",str(ROOT),"-s","tools/master/v3/train.gd",
           "--",json.dumps(job),str(out)]
    if not out.with_suffix(".done").exists():
        start = resource.getrusage(resource.RUSAGE_CHILDREN).ru_utime
        proc = subprocess.run(cmd,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,
                              timeout=min(900,deadline-time.time()))
        if proc.returncode or "PASS training" not in proc.stdout or "ERROR:" in proc.stdout:
            raise RuntimeError(proc.stdout[-1600:])
        cpu = resource.getrusage(resource.RUSAGE_CHILDREN).ru_utime-start
        out.with_suffix(".done").write_text(json.dumps({"cpu":cpu,"digest":digest(out)}))
    stamp = json.loads(out.with_suffix(".done").read_text())
    rows = [json.loads(line) for line in out.read_text().splitlines()]
    if stamp["digest"] != digest(out) or len(rows) != len(job["levels"]):
        raise ValueError("Invalid training record")
    for r in rows:
        if not job["toy"] and digest(Path(str(stem)+f"-{int(r['level'])}.bin")) != r["sha256"]:
            raise ValueError("Invalid weights")
    print(stem.name, rows[-1]["iterations"], round(stamp["cpu"],2), flush=True)
    return rows


def study(root, deadline, centered=False):
    root.mkdir(parents=True, exist_ok=True)
    files = [*ROOT.glob("scripts/**/*.gd"), *ROOT.glob("tools/master/v3/*.gd"),
             ROOT/"tests/solver/kuhn.gd", Path(__file__)]
    versions = {str(p.relative_to(ROOT)):digest(p) for p in files}
    versions["centered"] = centered
    manifest = root / "manifest.json"
    if manifest.exists() and json.loads(manifest.read_text()) != versions:
        raise ValueError("Training sources changed")
    manifest.write_text(json.dumps(versions,sort_keys=True))
    # Preserve the initial measured unit across experiments.
    unit = 515124 if centered else train(root,dict(seed=551709,external=False,toy=False,levels=[1],unit_us=0),deadline)[0]["us"]
    result = {"unit_us":unit, "centered":centered}
    for toy in (True,False):
        name = "kuhn" if toy else "holdem"
        result[name] = []
        for seed in SEEDS:
            for external in (False,True):
                result[name].extend(train(root,dict(seed=seed,external=external,toy=toy,
                                        levels=[1,4,16],unit_us=unit,centered=centered),deadline))
        (root/"curves.json").write_text(json.dumps(result,indent=2)+"\n")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("--deadline",type=float,required=True)
    p.add_argument("--centered",action="store_true")
    args = p.parse_args()
    study(args.root.resolve(),args.deadline,args.centered)
