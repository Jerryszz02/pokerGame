"""Development-only schedule. No tournament result can influence the proposal."""
import argparse
from collections import Counter
import json
from pathlib import Path
import shutil
import sys
import time
from bench import CELLS, system
from controller import Run, Pool, digest
from durability import backup
from growth import remeasure
from lab import DATA, DOC, END, CUTOFF, GIB, atomic, guard, queue, sha

NATURAL = (20_000,50_000,100_000,180_000,190_000,200_000)
TARGETS = NATURAL + tuple(range(210_000,400_001,10_000))
MODELS = {"A":"A-765143","B":"B-215839","C":"C-589711"}
REG = dict(models=MODELS,natural=NATURAL,supplement=TARGETS[len(NATURAL):],
           cells=CELLS,minimum_deal=100,core=[64,16,32,0.1],priority=40,
           exploration=0.10,natural_floor=0.25,prefix_bias=0.5,
           first_prefix_bias=210_000,deadline=CUTOFF,end=END)
BASE = DATA/"models"


def pinned(path, value):
    if path.exists():
        if json.loads(path.read_text())!=json.loads(json.dumps(value)):
            raise ValueError("Changed registration "+str(path))
    else:
        atomic(path,value)


def checkpoint(run, name, target, complete):
    info = dict(name=name,target=target,complete=complete,roots=run.roots,
        version=run.version,batches=run.batch,size=run.length,rows=run.rows,
        counts={f"{n}-{bb}":run.cursor.get((n,bb),0) for n,bb in CELLS})
    if complete:
        pinned(run.folder/f"at-{target}.json",info)
    atomic(run.folder/"progress.json",dict(info,wall=time.time()))
    return info


def tv(a,b):
    return sum(abs(x-y) for x,y in zip(a,b))/2


def audit(run,name,target):
    folder = run.folder/"audit"/str(target)
    summaries = {}
    for n,bb in CELLS:
        cell = f"{n}-{bb}"
        path = folder/f"{cell}.json"
        if not path.exists():
            data = run.grid(n,bb)
            if sum(v[0] for v in data["deals"].values())!=target:
                raise ValueError("Root count mismatch")
            data.update(seed=name,version=run.version,roots=target,cell=cell)
            prior = folder.parent/str(target-10000)/path.name
            if prior.exists():
                prev = json.loads(prior.read_text())["core"]
                data["stability"] = {
                    k:tv(r[3],prev[k][3]) if prev[k][3] and r[2] and r[2][1]>prev[k][2][1] else None
                    for k,r in data["core"].items()}
            pinned(path,data)
        else:
            data = json.loads(path.read_text())
            if data["version"]!=run.version:
                raise ValueError("Mixed checkpoint in audit")
        worst = sorted(data["core"],key=lambda k:(data["core"][k][1][:4],k))[:20]
        changes = data.get("stability",{}).values()
        summaries[cell] = dict(counts=data["counts"],deficits=data["need"],worst=worst,
            deals_under_100=sum(v[0]<100 for v in data["deals"].values()),
            never_action=sum(v[1]==0 for v in data["deals"].values()),
            raw_unvisited=sum(not r[2] for r in data["core"].values()),
            zero_positive=sum(bool(r[2]) and r[1][0]==0 for r in data["core"].values()),
            no_fresh=sum(x is None for x in changes),
            stable=sum(x is not None and x<=.10 for x in changes),sha=sha(path))
    total = sum(s["counts"]["qualified"] for s in summaries.values())
    info = dict(model=name,target=target,version=run.version,qualified=total,
                deals_under_100=sum(s["deals_under_100"] for s in summaries.values()),
                deficits=[sum(s["deficits"][i] for s in summaries.values()) for i in range(3)],
                cells=summaries)
    pinned(folder/"summary.json",info)
    print("audit",name,target,total,info["deals_under_100"],info["deficits"],flush=True)
    return info


def proposals(run,begin):
    if begin<200000:
        return {}
    previous = run.folder/"audit"/str(begin)
    result = {}
    for n,bb in CELLS:
        data = json.loads((previous/f"{n}-{bb}.json").read_text())
        if data["routes"]:
            result[n,bb] = dict(routes=data["routes"],bias=begin>=210000)
    return result


def progress(run,name,target,start,last):
    info = checkpoint(run,name,target,False)
    rate = (run.roots-last)/(time.monotonic()-start)
    print(time.strftime("%FT%T"),name,run.roots,list(info["counts"].values()),
          round(rate,2),"roots/s",run.rows,"rows",round(run.length/GIB,2),"GiB",flush=True)
    return time.monotonic(),run.roots


def check_gap(run,target):
    # Two consecutive windows of <1% improvement trigger a separate diagnosis.
    if target<220000:
        return
    folder = run.folder/"audit"
    a,b,c = [json.loads((folder/str(x)/"summary.json").read_text())
             for x in [target-20000,target-10000,target]]
    def stuck(x,y):
        return (16900-y["qualified"])>=0.99*(16900-x["qualified"])
    if stuck(a,b) and stuck(b,c):
        diagnosis = {}
        for cell in c["cells"]:
            info = json.loads((folder/str(target)/f"{cell}.json").read_text())
            flags = Counter()
            for k,(_,s,row,p) in info["core"].items():
                if not row:
                    flags["never_visited"]+=1
                elif not s[0]:
                    flags["zero_joint_mass"]+=1
                if s[0]<64:
                    flags["count"]+=1
                if s[1]<16:
                    flags["batches"]+=1
                if min(s[2:4])<32:
                    flags["ess"]+=1
                if max(s[4:])>.1:
                    flags["concentrated"]+=1
                if "m" not in k.split("/")[4]:
                    raise ValueError("Missing min raise")
            diagnosis[cell] = dict(flags)
        atomic(folder/str(target)/"stagnation.json",diagnosis)
        print("stagnation audit",target,diagnosis,flush=True)


def phase(run,name,targets):
    start,last = time.monotonic(),run.roots
    saved = time.monotonic()
    previous = 0
    # The sustained comparison covers 1M, 4M and 16M rows. Use separate
    # random streams at each further fourfold increase on the primary run.
    marks = [m for m in (64000000,256000000) if name=="A"
             and not (DOC/f"growth-{m}.json").exists()]
    for target in targets:
        if min([run.cursor.get(c,0) for c in CELLS])>=target and (run.folder/f"at-{target}.json").exists():
            if target>=180000 and not (run.folder/"audit"/str(target)/"summary.json").exists():
                audit(run,name,target)
            previous = target
            continue
        schedule = proposals(run,previous)
        while any(run.cursor.get(c,0)<target for c in CELLS):
            # Minimum committed prefix first, with deterministic tie breaking.
            cell = min(CELLS,key=lambda c:run.cursor.get(c,0))
            remain = target-run.cursor.get(cell,0)
            run.step(*cell,min(remain,run.spec["batch"]),**schedule.get(cell,{}))
            if marks and run.rows>=marks[0]:
                backup(run)
                remeasure(run,marks.pop(0))
                start,last = time.monotonic(),run.roots
                saved = start
            if time.monotonic()-saved>=720:
                backup(run)
                saved = time.monotonic()
            if time.monotonic()-start>=60:
                start,last = progress(run,name,target,start,last)
        if any(run.cursor[c]!=target for c in CELLS):
            raise ValueError("Missed boundary")
        backup(run)
        saved = time.monotonic()
        checkpoint(run,name,target,True)
        print("sealed",name,target,run.version,flush=True)
        if target>=180000:
            audit(run,name,target)
            check_gap(run,target)
        backup(run)
        previous = target


def train(names,width,batch,maximum):
    pinned(DOC/"schedule.json",dict(REG,batch=batch))
    for name in names:
        attempts = 0
        while time.time()<CUTOFF:
            try:
                guard()
                with Pool(width) as pool:
                    run = Run(pool,BASE/name,MODELS[name],batch)
                    phase(run,name,[t for t in TARGETS if t<=maximum])
                    width = pool.width
                break
            except (RuntimeError,TimeoutError,MemoryError,BrokenPipeError) as exc:
                print("paused",name,str(exc),flush=True)
                if attempts>=2 or time.time()>=CUTOFF or "storage" in str(exc):
                    raise
                attempts += 1
                width = max(1,width//2)
                time.sleep(10)


if __name__=="__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--width",type=int,required=True)
    ap.add_argument("--batch",type=int,choices=(32,128,512),default=128)
    ap.add_argument("--models",nargs="+",choices=MODELS,default=list(MODELS))
    ap.add_argument("--maximum",type=int,choices=TARGETS,default=400000)
    args = ap.parse_args()
    with queue():
        train(args.models,args.width,args.batch,args.maximum)
