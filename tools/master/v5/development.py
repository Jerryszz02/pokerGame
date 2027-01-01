"""Only disclosed development sources. Freeze the full design before dispatch."""
import argparse
import hashlib
import json
import os
from pathlib import Path
from itertools import islice
import shutil
import statistics as st
import subprocess
import time
from concurrent.futures import FIRST_COMPLETED, ThreadPoolExecutor, wait

from lab import DATA, ROOT, DOC, END, guard, queue, sha, atomic
from controller import digest
from train import CELLS, pinned
from freeze import GODOT
from build import ENGINE

M4 = "f5e5711d0f185f0906ec25331d07159ca81fdf19"
LAB = DATA/"opponents"
SOURCES = ["legacy_medium","legacy_hard","medium","master"]
STYLES = ["Rock","Balanced","CallingStation","LooseAggressive","TightAggressive"]
EVAL = DATA/"dev"


def pack(folder):
    folder.mkdir(parents=True,exist_ok=True)
    if sha(DATA/"old/Godot")!=ENGINE:
        raise ValueError("Wrong template")
    if not (folder/"Godot").exists():
        shutil.copy2(DATA/"old/Godot",folder/"Godot")
    if sha(folder/"Godot")!=ENGINE:
        raise ValueError("Wrong executable")
    if subprocess.check_output(["git","rev-parse","strategy-archive-m4^{commit}"],text=True).strip()!=M4:
        raise ValueError("M4 archive moved")
    for name in ("strategy","search","blueprint"):
        path = folder/f"{name}.gd"
        path.write_bytes(subprocess.check_output(["git","show",f"{M4}:scripts/ai/master_v4/{name}.gd"]))
    files = {str(f.relative_to(ROOT)):sha(f) for d in ("scripts","tests/fixtures/master",
        "tests/fixtures/master_v2","tools/master/v3","tools/master/v5","tests/strength",
        "assets/art/generated/collections","tests/solver") for f in (ROOT/d).rglob("*")
        if f.suffix in (".gd",".bin",".json",".csv",".txt")}
    cmd = [GODOT,"--headless","--path",ROOT,"-s","tools/master/v5/evalpack.gd","--",folder]
    r = subprocess.run(cmd,capture_output=True,timeout=60)
    if r.returncode or b"ERROR:" in r.stdout+r.stderr or b"PASS match pack" not in r.stdout:
        raise RuntimeError(r.stdout+r.stderr)
    atomic(folder/"lab.json",dict(binary=ENGINE,pack=sha(folder/"Godot.pck"),m4=M4,files=files))


def verify(folder):
    lock = json.loads((folder/"lab.json").read_text())
    if lock["binary"]!=sha(folder/"Godot") or lock["pack"]!=sha(folder/"Godot.pck"):
        raise ValueError("Changed engine or code")
    return lock


def book(name, target):
    folder = DATA/"play"/f"{name}-{target}"
    lock = json.loads((folder.parent/("evidence-"+folder.name)/"freeze.json").read_text())
    if sha(folder/"play.json")!=lock["manifest"]:
        raise ValueError("Changed model")
    return dict(folder=str(folder),sha=lock["manifest"])


def setup(names,target,variants,controls,cap=8):
    books = {}
    choices = {}
    for mode in variants:
        if mode in ("S","U"):
            choices[mode] = dict(mode=mode)
            continue
        for name in names:
            key = name+"-early" if mode=="early" else name
            if key not in books:
                books[key] = book(name,20000 if mode=="early" else target)
            choice = dict(mode=mode,book=key)
            if mode in ("local_alt","swap_reply"):
                other = names[(names.index(name)+1)%len(names)]
                if other==name:
                    raise ValueError("Independent sensitivity model needed")
                books[other] = book(other,target)
                choice["other"] = other
            choices[name+"-"+mode] = choice
    return dict(variants=choices,arms=controls+list(choices),books=books,cap=cap)


def design(label, common, groups, ms=-1, table=False):
    if not label.startswith("dev-") or (groups%5 and groups!=12) or groups<=0:
        raise ValueError("Development rotation plan")
    jobs = []
    for batch in range(2):
        for n,bb in ([(4,50)] if table else CELLS):
            for pool in (SOURCES[:2] if table else SOURCES):
                for style in (STYLES[:3] if table else [None]):
                    j = dict(common,split=f"{label}-{batch}",batch=batch,pool=pool,n=n,bb=bb,
                             ms=ms,table=table,count=groups)
                    if style:
                        j["style"] = style
                    jobs.append(j)
    return jobs


def verify_match(rows, job):
    expected = set(job["arms"])
    for i,r in enumerate(rows,job["begin"]):
        n = job["n"]
        style = job.get("style",STYLES[i%5])
        parts = ["m5-dev-"+job["split"],n,job["bb"],job["pool"],style,i]
        if r["stream"]!="/".join(map(str,parts)) or job["table"]!=r["table"]:
            raise ValueError("Rotation drift")
        if any(set(r[k])!=expected for k in ("scores","fallback","us","trace","chips","sources")):
            raise ValueError("Missing arm")
        fingerprints = set()
        for arm in job["arms"]:
            chips = r["chips"][arm]
            traces = r["trace"][arm]
            fingerprints.add(tuple(t[0] for t in traces))
            if len(chips)!=n or len(traces)!=n or any(len(c)!=n or sum(c)!=0 for c in chips):
                raise ValueError("Incomplete rotation or chip imbalance")
            expected_score = (-1 if job["table"] else 1)*5*sum(c[0] for c in chips)/n
            if abs(expected_score-r["scores"][arm])>1e-8:
                raise ValueError("Score mismatch")
        if len(fingerprints)!=1:
            raise ValueError("Deal mismatch")


def dispatch(folder,jobs,width,entry="match",chunk=5,lab=LAB,deadline=END,order=None,limit=None):
    lock = verify(lab)
    if any(j.get("ms",-1)>=0 for j in jobs):
        width = 1
    if not 1<=width<=16 or not jobs:
        raise ValueError("Worker count or empty queue")
    folder.mkdir(exist_ok=True,parents=True)
    pinned(folder/"manifest.json",dict(jobs=jobs,entry=entry,chunk=chunk,pack=lock["pack"],
                                        binary=lock["binary"]))
    tasks = [(i,dict(j,begin=b,end=min(b+chunk,j["count"]))) for i,j in enumerate(jobs)
             for b in range(0,j["count"],chunk)]

    if order is not None:
        tasks.sort(key=order)
    if limit:
        tasks = tasks[:limit]

    def one(task):
        i,job = task
        out = folder/f"{i:04}-{job['begin']:07}.jsonl"
        done = out.with_suffix(".done")
        if done.exists() and out.exists() and json.loads(done.read_text())["sha"]==sha(out):
            return
        if time.time()>=deadline and entry=="risk":
            return False
        guard(deadline)
        req = out.with_suffix(".request")
        atomic(req,job)
        part = out.with_suffix(".part")
        cmd = [lab/"Godot","--headless","--",req,part]
        start = time.monotonic()
        with out.with_suffix(".log").open("wb") as f:
            try:
                proc = subprocess.run(cmd,env=dict(os.environ,M5_ENTRY=entry),stdout=f,
                    stderr=subprocess.STDOUT,timeout=min(14400 if entry=="risk" else 3600,deadline-time.time()))
            except subprocess.TimeoutExpired:
                if entry=="risk" and time.time()>=deadline:
                    # An unfinished point retains its request but has no seal.
                    return False
                raise
        elapsed = time.monotonic()-start
        logs = out.with_suffix(".log").read_text()
        if proc.returncode or "ERROR:" in logs or "PASS " not in logs:
            raise RuntimeError(str(out)+" "+logs[-1500:])
        rows = [json.loads(x) for x in part.read_text().splitlines()]
        if len(rows)!=job["end"]-job["begin"] or not all(rows):
            raise ValueError("Truncated shard")
        if entry=="match":
            verify_match(rows,job)
        part.replace(out)
        atomic(done,dict(sha=sha(out),seconds=elapsed,width=width))
        req.unlink()

    with ThreadPoolExecutor(width) as pool:
        # Bound outstanding requests even for the 129,996 pricing shards.
        it = iter(tasks)
        pending = {pool.submit(one,t) for t in islice(it,width)}
        completed = 0
        try:
            while pending:
                done,pending = wait(pending,return_when=FIRST_COMPLETED)
                for f in done:
                    if f.result() is False:
                        print("Pricing time reserve reached",flush=True)
                        return
                    completed += 1
                    if completed%50==1 or completed==len(tasks):
                        print(folder.name,completed,len(tasks),flush=True)
                    task = next(it,None)
                    if task is not None:
                        pending.add(pool.submit(one,task))
        finally:
            for f in pending:
                f.cancel()


def main(args):
    if args.kind=="pack":
        pack(LAB)
        return
    configs = {
        "debug": (12,["A","B","C"],["U","T","S","F","early"],["r9","m4"],-1,False),
        "effect": (60,["A","B","C"],["U","T","S","F","early"],["r9","m4"],-1,False),
        "locate": (30,["A","B","C"],["F","no_root","no_range","no_follow","swap_reply"],[],-1,False),
        "qualify": (30,["A"],["F","S","T"],["hard","r9"],1200,False),
        "equal": (30,["A","B","C"],["F","S","T"],["hard","r9","m4"],900,False),
        "table": (60,["A"],["F"],["hard","r9"],1200,True),
        "local": (30,["A","B","C"],["F","local","local_alt"],[],900,False),
    }
    groups,names,modes,controls,ms,table = configs[args.kind]
    common = setup(names,args.target,modes,controls)
    label = f"dev-{args.kind}-{args.target}-{args.phase}"
    jobs = design(label,common,groups,ms,table)
    dispatch(EVAL/label,jobs,args.width,chunk=min(5,groups))


if __name__=="__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("kind")
    ap.add_argument("--target",type=int,default=400000)
    ap.add_argument("--width",type=int,default=8)
    ap.add_argument("--phase",choices=["screen","confirm"],default="screen")
    with queue():
        main(ap.parse_args())
