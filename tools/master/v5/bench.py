"""Fixed deal streams, end-to-end committed throughput, no clock in the model."""
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
import time
from controller import Run, Pool
from lab import DATA, DOC, queue, guard, atomic, GIB

CELLS = [(n,d) for n in range(2,7) for d in (50,100)]
LOG = DATA/"bench"
WIDTHS = (1,8,10,12,16)


def system():
    start = time.monotonic()
    swap = subprocess.check_output(["sysctl","-n","vm.swapusage"],text=True).strip()
    thermal = subprocess.check_output(["pmset","-g","therm"],text=True).strip()
    return dict(swap=swap,thermal=thermal,load=os.getloadavg(),response=time.monotonic()-start)


def cpu(pool):
    ids = ",".join(str(w.process.pid) for w in pool.workers)
    times = subprocess.check_output(["ps","-o","time=","-p",ids],text=True).split()
    if len(times)!=pool.width:
        raise ValueError("Lost worker")
    return sum(sum(60**i*float(x) for i,x in enumerate(s.split(":")[::-1])) for s in times)


def session(run, rounds=1, seconds=0):
    start_state = system()
    before = cpu(run.pool)
    start = time.monotonic()
    rows = []
    count = 0
    while count<rounds or time.monotonic()-start<seconds:
        for n,d in CELLS:
            rows.append(run.step(n,d))
        count += 1
        if seconds:
            print("stability",run.pool.width,count,run.roots,round(time.monotonic()-start),flush=True)
    wall = time.monotonic()-start
    after = cpu(run.pool)
    batch = run.spec["batch"]
    return dict(before=start_state,after=system(),cpu=after-before,seconds=wall,
        width=run.pool.width,rate=batch*len(rows)/wall,peak=run.pool.peak,
        merge=sum(x["merge"] for x in rows)/wall,version=run.version,rows=rows,
        storage=run.length,model_rows=run.rows,roots=run.roots)


def snapshot(source,folder):
    if source:
        for p in source.iterdir():
            if p.suffix in (".bin",".commit",".json"):
                os.link(p,folder/p.name)


def measure(name,path=False,batch=128,large=False):
    directory = LOG/name
    directory.mkdir(parents=True,exist_ok=True)
    source = None
    if large:
        source = directory/"start"
        with Pool(8) as pool:
            run = Run(pool,source,"bench",batch,path,23)
            for i in range(run.batch,100):
                run.step(*CELLS[i%10])
            print("growth",run.rows,run.length,flush=True)
    speeds = {}
    baseline = None
    for width in WIDTHS:
        guard()
        scores = []
        if width==16 and (not speeds or max(x["peak"] for x in speeds.values())*2>=48*GIB):
            break
        with Pool(width) as pool:
            for trial in range(0,4 if width==1 else 6):
                out = directory/f"{width}-{trial}.json"
                if out.exists():
                    result = json.loads(out.read_text())
                else:
                    with tempfile.TemporaryDirectory(dir=directory) as tmp:
                        snapshot(source,Path(tmp))
                        run = Run(pool,tmp,"bench",batch,path,23)
                        result = session(run)
                        atomic(out,result)
                if baseline is None:
                    baseline = result["version"]
                if result["version"]!=baseline:
                    raise ValueError("Changed committed state")
                print(name,width,trial,round(result["rate"],2),round(result["merge"],3),result["model_rows"],flush=True)
                if trial:
                    scores.append(result)
                if result["before"]["swap"]!=result["after"]["swap"]:
                    raise MemoryError("Swap changed, inspect before advancing")
        speeds[width] = dict(rate=statistics.median(x["rate"] for x in scores),
            peak=max(x["peak"] for x in scores),merge=statistics.median(x["merge"] for x in scores),
            cpu=statistics.median(x["cpu"] for x in scores),version=baseline,
            by_cell=[statistics.median(x["rows"][i]["rate"] for x in scores) for i in range(10)])
        atomic(DOC/f"bench-{name}.json",speeds)
    return speeds


def sustained(speeds):
    stable = {}
    for width in sorted(speeds,key=lambda k:-speeds[k]["rate"])[:2]:
        with Pool(width) as pool:
            run = Run(pool,LOG/f"long-{width}","sustained",128,False,26)
            out = LOG/f"stable-{width}.json"
            if not out.exists():
                result = session(run,1,1200)
                atomic(out,result)
            else:
                result = json.loads(out.read_text())
            rows = result["rows"]
            window = max(10,len(rows)//50*10)
            ratio = sum(r["seconds"] for r in rows[:window])/sum(r["seconds"] for r in rows[-window:])
            stable[width] = {k:v for k,v in result.items() if k!="rows"}
            stable[width]["ratio"] = ratio
            atomic(DOC/"bench-sustained.json",stable)
    eligible = [w for w,r in stable.items() if r["ratio"]>=0.90 and
                r["before"]["swap"]==r["after"]["swap"]]
    best = max(stable[w]["rate"] for w in eligible)
    return min(w for w in eligible if stable[w]["rate"]>=0.95*best)


if __name__=="__main__":
    with queue():
        small = measure("external")
        big = measure("external-grown",large=True)
        path = measure("path",True)
        wide = measure("path-grown",True,large=True)
        choice = sustained(big)
        print("Selected",choice)
