"""Independent pilot, equal-root batching and stratification comparisons."""
import argparse
from collections import Counter
import json
from pathlib import Path
import statistics
import time
from controller import Pool, Run
from lab import DATA, DOC, CUTOFF, atomic, sha, queue
from train import CELLS, checkpoint, pinned
from freeze import launch, freeze

WORK = DATA/"pilot"


def census(p):
    run = Run(p,WORK/"frequency","frequency-144037",128,True,22,True)
    for i in range(run.batch,400):
        run.step(*CELLS[i%10])
    refs = []
    for file in sorted(run.folder.glob("*.commit")):
        row = json.loads(file.read_text())
        refs.append([str(file.with_suffix(".bin")),row["result"]["sha"],row["version"]])
    job = WORK/"frequency.json"
    atomic(job,dict(parts=refs,output=str(WORK/"inventory.json")))
    path = WORK/"inventory.json"
    launch("tools/master/v5/pilot.gd",job,WORK/"inventory.log",CUTOFF)
    items = json.loads(path.read_text())
    report = {}
    for n,bb in CELLS:
        for street in range(4):
            key = f"{n}-{bb}-{street}"
            x = items.get(key,dict(queries=0,unique=0,frequency=0,frequent=[],costly=[]))
            report[key] = {k:len(v) if isinstance(v,list) else v for k,v in x.items()}
    pinned(DOC/"pilot.json",dict(seed=run.spec["model"],roots=run.roots,
        digest=sha(path),examples=sha(path.with_suffix(".json.samples")),cells=report))
    print("pilot",run.roots,len(items),flush=True)


def compare(pool):
    # Identical initial decks, action streams and 512 deals per cell.
    results = {}
    for size in (1,32,128,512):
        run = Run(pool,WORK/f"batch-{size}","batch-study-21583",size,False,22)
        for i in range(run.batch,5120//size):
            run.step(*CELLS[i%10])
        checkpoint(run,"batch",512,True)
        metrics = [json.loads(line) for line in (run.folder/"cost.jsonl").read_text().splitlines()]
        results[size] = dict(seconds=sum(x["seconds"] for x in metrics),
           rows=run.rows,leaves=sum(x["leaves"] for x in metrics),version=run.version,
           ess=[sum(x["ess"][j] for x in metrics) for j in range(2)])
        print("batch",size,results[size],flush=True)
        report = WORK/f"play-{size}"
        if not report.exists():
            freeze(run.folder,512,report,128)
        atomic(DOC/"batches.json",results)


def supplements(p):
    # Aligned prefixes. With 169*n roots a complete equal-strata block
    # contains exactly one of every position and starting-hand class.
    reports = {}
    for mode in ("natural","stratified","holding","biased"):
        run = Run(p,WORK/mode,"sampling-study-80279",1024,False,23)
        summary = {}
        for n,bb in CELLS:
            count = 169*n
            first = run.grid(n,bb)
            allocation = {str(i):[k,1/count] for i,k in enumerate(sorted(first["deals"]))}
            if run.cursor.get((n,bb),0)==0:
                run.step(n,bb,count,**(dict(quotas=allocation) if mode=="stratified" else {}))
            if run.cursor[n,bb]==count:
                proposal = {}
                if mode in ("holding","biased"):
                    proposal = dict(routes=run.grid(n,bb)["routes"],bias=mode=="biased")
                if mode=="stratified":
                    proposal = dict(quotas={str(int(k)+count):v for k,v in allocation.items()})
                run.step(n,bb,count,**proposal)
            data = run.grid(n,bb)
            if mode=="stratified" and any(v[0]!=2 for v in data["deals"].values()):
                raise ValueError("Incomplete strata")
            covered = [v[1] for v in data["core"].values() if v[1][0]>0]
            summary[f"{n}-{bb}"] = dict(deficits=data["need"],nonzero=len(covered),
                ess=[sum(x[k] for x in covered) for k in [2,3]],
                largest=[max((x[k] for x in covered),default=None) for k in [4,5]])
        reports[mode] = summary
        atomic(DOC/"sampling.json",reports)
        print("proposal",mode,run.roots,flush=True)


if __name__=="__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--width",type=int,required=True)
    ap.add_argument("experiments",nargs="+",choices=("census","compare","supplements"))
    args = ap.parse_args()
    with queue():
        for name in args.experiments:
            with Pool(args.width if name!="compare" else 1) as pool:
                globals()[name](pool)
