"""Independent-model and fixed-work match lanes of the shared queue."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import statistics
import tempfile
import time
import sys

from bench import Pool, Run, system, WIDTHS, cpu, CELLS
from development import dispatch, setup
from lab import DATA, DOC, GIB, atomic, queue, guard
from controller import digest
from match_report import read


class One:
    """Exactly one worker from the outer pool. Never starts another process."""
    def __init__(self,pool,index):
        self.workers = [pool.workers[index]]
        self.lock = pool.lock
        self.width = 1
        self.peak = 0
        self.executor = pool.executor

    def one(self,job):
        return self.workers[0].run(job)

    def sample_memory(self):
        pass


def independent(tmp,pool,trial):
    def lane(i):
        slot = One(pool,i)
        versions = []
        for task in range(i,20,pool.width):
            n,d = CELLS[task%10]
            run = Run(slot,tmp/str(task),"replicate-"+str(task),32,False,18)
            for _ in range(2):
                run.step(n,d)
            versions.append((task,run.version,run.rows))
        return versions
    start = cpu(pool)
    with ThreadPoolExecutor(pool.width) as sched:
        rows = [v for lane_rows in sched.map(lane,range(pool.width)) for v in lane_rows]
    pool.sample_memory()
    return dict(work=1280,unit="roots",cpu=cpu(pool)-start,peak=pool.peak,version=digest(sorted(rows)))


def matches(tmp,width,trial):
    common = setup([],None,["U","S"],[])
    jobs = [dict(common,n=4,bb=50,pool="legacy_medium",table=False,count=2,
                 split=f"bench-{i}",batch=i,ms=-1) for i in range(16)]
    dispatch(tmp,jobs,width,chunk=2)
    result = [{k:v for k,v in r.items() if k!="us"} for _,r in read(tmp)]
    return dict(work=256,unit="hands",version=digest(result))


def measure(name):
    report = {}
    baseline = None
    root = DATA/"bench"/name
    root.mkdir(exist_ok=True)
    for width in WIDTHS:
        trials = []
        def repeat(pool):
            for trial in range(4 if width==1 else 6):
                guard()
                out = root/f"{width}-{trial}.json"
                if out.exists():
                    row = json.loads(out.read_text())
                else:
                    with tempfile.TemporaryDirectory(dir=root) as tmp:
                        before = system()
                        start = time.monotonic()
                        if name=="models":
                            row = independent(Path(tmp),pool,trial)
                        else:
                            row = matches(Path(tmp),width,trial)
                        elapsed = time.monotonic()-start
                        row.update(seconds=elapsed,rate=row["work"]/elapsed,before=before,after=system())
                        atomic(out,row)
                if row["before"]["swap"]!=row["after"]["swap"] or row.get("peak",0)>48*GIB:
                    raise MemoryError("Resource pressure")
                if trial:
                    trials.append(row)
                print(name,width,trial,round(row["rate"],2),flush=True)
        if name=="models":
            with Pool(width) as pool:
                repeat(pool)
        else:
            repeat(None)
        baseline = baseline or trials[0]["version"]
        if any(r["version"]!=baseline for r in trials):
            raise RuntimeError("Parallel workload mismatch")
        report[width] = dict(version=baseline,rate=statistics.median(r["rate"] for r in trials),
                             unit=trials[0]["unit"],iterations=len(trials))
        atomic(DOC/f"bench-{name}.json",report)


def compare_long():
    a,b = [[json.loads(x) for x in (DATA/f"bench/long-{w}/cost.jsonl").read_text().splitlines()]
           for w in (12,16)]
    common = min(len(a),len(b))
    if not common or any(x["version"]!=y["version"] for x,y in zip(a,b)):
        raise ValueError("Mismatch on long common prefix")
    summary = dict(batches=common,roots=a[common-1]["roots"],version=a[common-1]["version"],
                   by_width={})
    for width,rows in [(12,a),(16,b)]:
        window = 1
        marks = []
        for i,row in enumerate(rows):
            if row["total_rows"]>=window*1000000:
                group = rows[max(0,(i//10-5)*10):((i//10)+1)*10]
                marks.append(dict(rows=row["total_rows"],rate=len(group)*128/sum(r["seconds"] for r in group),
                                  merge=sum(r["merge"] for r in group)/sum(r["seconds"] for r in group)))
                window *= 4
        summary["by_width"][width] = marks
    atomic(DOC/"bench-common.json",summary)


if __name__=="__main__":
    with queue():
        compare_long()
        for lane in sys.argv[1:]:
            if lane not in ["models","matches"]:
                raise ValueError(lane)
            measure(lane)
