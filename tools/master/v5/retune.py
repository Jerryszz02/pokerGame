"""Test the alternate index from a verified, fixed checkpoint clone."""
import json
import os
from pathlib import Path
import statistics
import tempfile
from copy import copy
import subprocess
import time
from bench import LOG, WIDTHS, CELLS, session, Pool, Run
from lab import DATA, DOC, atomic, sha, queue, guard
from controller import digest
from train import BASE, MODELS
import index_io


def prefix(p,folder):
    # This input must be the byte-verified snapshot, not a later live cursor.
    evidence = json.loads((DOC/"index-validation.json").read_text())
    src = BASE/"A"
    lock = json.loads((src/"at-20000.json").read_text())
    if evidence["prefix"]!=lock["version"]:
        raise ValueError("Expected fixed checkpoint")
    r = Run(p,folder,"storage-study",128)
    for name in ["rows","index"]:
        subprocess.run(["cp","-c",src/name,folder/name],check=True)
    if (folder/"rows").stat().st_size!=lock["size"]:
        raise ValueError("Base snapshot no longer at this prefix")
    r.rows = lock["rows"]
    r.length = lock["size"]
    r.version = digest([r.spec,evidence["prefix"]])
    return r


def tune():
    root = LOG/"buffered"
    root.mkdir(exist_ok=True)
    results = {}
    version = None
    for width in WIDTHS:
        with Pool(width,buffered=True) as pool:
            rows = []
            for i in range(4 if width==1 else 6):
                guard()
                out = root/f"{width}-{i}.json"
                if not out.exists():
                    with tempfile.TemporaryDirectory(dir=root) as tmp:
                        trial = prefix(pool,Path(tmp))
                        result = session(trial)
                        atomic(out,result)
                r = json.loads(out.read_text())
                version = version or r["version"]
                if version!=r["version"] or r["after"]["swap"]!=r["before"]["swap"]:
                    raise ValueError("Version mismatch or swap")
                if i:
                    rows.append(r)
                print("comparison",width,i,round(r["rate"],2),flush=True)
            results[width] = {k:statistics.median(r[k] for r in rows) for k in
                              ("rate","merge","cpu","peak","seconds")}
    stable = {}
    records = []
    for width in sorted(results,key=lambda w:-results[w]["rate"])[:2]:
        out = root/f"sustained-{width}.json"
        if not out.exists():
            with Pool(width,buffered=True) as pool, tempfile.TemporaryDirectory(dir=root) as tmp:
                run = prefix(pool,Path(tmp))
                atomic(out,session(run,seconds=1200))
        result = json.loads(out.read_text())
        rows = result.pop("rows")
        if result["before"]["swap"]!=result["after"]["swap"] or result["seconds"]<1200:
            raise ValueError("Incomplete stability test")
        window = max(10,len(rows)//50*10)
        result["ratio"] = sum(r["seconds"] for r in rows[:window])/sum(r["seconds"] for r in rows[-window:])
        stable[width] = result
        records.append(rows)
    if any(x["version"]!=y["version"] for x,y in zip(*records)):
        raise ValueError("Different buffered ledger")
    usable = [w for w,v in stable.items() if v["ratio"]>=.9]
    choice = None
    if usable:
        best = max(stable[w]["rate"] for w in usable)
        choice = min(w for w in usable if stable[w]["rate"]>=.95*best)
    atomic(DOC/"buffered-throughput.json",dict(medians=results,stable=stable,choice=choice,
           version=version,common=min(map(len,records))))
    print("Selected",choice,flush=True)


if __name__=="__main__":
    with queue():
        tune()
