"""Dispatch a batch, then reuse worker zero as its sole writer."""
from concurrent.futures import ThreadPoolExecutor
import contextlib
import hashlib
import json
import os
from pathlib import Path
import resource
import select
import subprocess
import time
import index_io
from lab import DATA, ROOT, GIB, CUTOFF, atomic, guard, sha


def digest(obj):
    return hashlib.sha256(json.dumps(obj,sort_keys=True,allow_nan=False,
                                     separators=(",",":")).encode()).hexdigest()


def runtime(buffered=False):
    folder = DATA/("buffered" if buffered else "training")
    lock = json.loads((folder/"manifest.json").read_text())
    for f, fingerprint in [(folder/"Godot",lock["binary"]),(folder/"Godot.pck",lock["pack"])]:
        if sha(f)!=fingerprint:
            raise ValueError("Runtime mismatch")
    for f, fingerprint in lock["files"].items():
        if sha(ROOT/f)!=fingerprint:
            raise ValueError("Training source drift: "+f)
    if buffered:
        from build import ADAPTER, adapted_store
        if (lock["files"]!=runtime()["files"] or (folder/"store.gd").read_text()!=adapted_store()
            or lock["backend"]!=dict(adapter=sha(ROOT/ADAPTER),store=sha(folder/"store.gd"),
                                     io=sha(ROOT/"tools/master/v5/index_io.py"))):
            raise ValueError("Changed index implementation")
    return lock


class Worker:
    def __init__(self, cmd):
        self.process = subprocess.Popen(cmd, stdin=subprocess.PIPE,stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,cwd=ROOT,bufsize=0)
        self.buffer = bytearray()
        try:
            if self.read(30) != b"READY":
                raise RuntimeError("Worker startup")
        except BaseException:
            self.close()
            raise

    def read(self, timeout):
        p = self.process
        stop = min(time.monotonic()+timeout,time.monotonic()+CUTOFF-time.time())
        while True:
            if b"\n" not in self.buffer:
                left = stop-time.monotonic()
                if left<=0 or not select.select([p.stdout],[],[],min(left,10))[0]:
                    if left<=10:
                        raise TimeoutError("Godot worker")
                    guard()
                    continue
                raw = os.read(p.stdout.fileno(),65536)
                if not raw:
                    raise RuntimeError("Worker exited: "+str(p.poll()))
                self.buffer += raw
                continue
            line,self.buffer = self.buffer.split(b"\n",1)
            if b"ERROR:" in line:
                raise RuntimeError(line)
            if line.startswith(b"M5 "):
                return line[3:]

    def run(self, job):
        data = memoryview((json.dumps(job,separators=(",",":"))+"\n").encode())
        if len(data)>768:
            request = Path(job["folder"])/f"request-{self.process.pid}.tmp"
            request.write_bytes(data)
            data = memoryview(f"@{request}\n".encode())
        while data:
            data = data[os.write(self.process.stdin.fileno(),data):]
        r = json.loads(self.read(900))
        if "error" in r:
            raise ValueError(r["error"])
        return r

    def close(self):
        p = self.process
        if p.poll() is None:
            with contextlib.suppress(BrokenPipeError):
                p.stdin.write(b"stop\n")
            try:
                p.wait(timeout=2)
            except subprocess.TimeoutExpired:
                p.kill()
                p.wait()
        p.stdin.close()
        p.stdout.close()


class Pool:
    def __init__(self, width, editor=False, buffered=None):
        if not 1<=width<=16:
            raise ValueError("Invalid width")
        if buffered is None:
            buffered = os.environ.get("M5_IO")=="buffered"
        buffered = buffered and not editor
        self.lock = runtime(buffered)
        self.cmd = [DATA/("buffered/Godot" if buffered else "training/Godot"),"--headless"]
        if editor:
            self.cmd = ["/Applications/Godot_mono.app/Contents/MacOS/Godot","--headless",
                        "--path",ROOT,"-s","tools/master/v5/worker.gd"]
        self.width = width
        self.workers = []
        self.peak = 0

    def __enter__(self):
        self.executor = ThreadPoolExecutor(self.width)
        try:
            for _ in range(self.width):
                self.workers.append(Worker(self.cmd))
        except BaseException:
            self.__exit__()
            raise
        return self

    def __exit__(self,*args):
        self.executor.shutdown()
        for w in self.workers:
            w.close()

    def resize(self, width):
        # Only at a quiescent barrier. Never exceed the global process budget.
        if width==self.width:
            return
        if not 1<=width<=16:
            raise ValueError("Invalid width")
        self.executor.shutdown()
        while len(self.workers)>width:
            self.workers.pop().close()
        while len(self.workers)<width:
            self.workers.append(Worker(self.cmd))
        self.width = width
        self.peak = 0
        self.executor = ThreadPoolExecutor(width)

    def sample_memory(self):
        ids = ",".join(str(w.process.pid) for w in self.workers)
        raw = subprocess.check_output(["ps","-o","rss=","-p",ids])
        self.peak = max(self.peak,sum(map(int,raw.split()))*1024)
        if self.peak > 48*GIB:
            raise MemoryError("Soft worker limit")

    def one(self, job):
        return self.workers[0].run(job)


class Run:
    def __init__(self, pool, folder, model, batch=128, path=False, bits=29, audit=False):
        self.pool = pool
        self.buffered = "backend" in pool.lock
        self.folder = Path(folder).resolve()
        self.folder.mkdir(parents=True,exist_ok=True)
        self.spec = dict(model=model,batch=batch,path=path,bits=bits,audit=audit,
                         code=digest(pool.lock["files"]),binary=pool.lock["binary"])
        config = self.folder/"config.json"
        if not config.exists():
            atomic(config,self.spec)
        if json.loads(config.read_text())!=self.spec:
            raise ValueError("Changed model")
        self.reset()
        self.recover()

    def reset(self):
        self.version = digest(self.spec)
        self.length = self.batch = self.rows = self.roots = 0
        self.deals = {}
        self.cursor = {}

    def accept(self, batch):
        meta = batch["result"]
        self.version = digest(batch)
        self.batch += 1
        self.length = meta["length"]
        self.rows += meta["new"]
        key = (batch["n"],batch["bb"])
        self.cursor[key] = batch["end"]
        self.roots += batch["end"]-batch["begin"]
        buckets = self.deals.setdefault(key,{})
        for k,(sent,acted) in meta["deals"].items():
            pair = buckets.setdefault(k,[0,0])
            pair[0] += sent
            pair[1] += acted

    def recover(self):
        # Only sealed, consecutive journal entries count. Rebuild disposable
        # caches from the journal after an interruption, including mid-merge.
        with (self.folder/"index").open("wb") as f:
            f.truncate(16<<self.spec["bits"])
        (self.folder/"rows").write_bytes(b"")
        if self.buffered:
            index_io.reset(self.folder)
        for p in sorted(self.folder.glob("*.commit")):
            guard()
            item = json.loads(p.read_text())
            b = item["batch"]
            if b!=self.batch or item["version"]!=self.version or p.stem!=f"{b:07}":
                raise ValueError("Discontinuous journal")
            packet = p.with_suffix(".bin")
            before = item["result"]
            job = dict(item,op="recover",length=self.length,folder=str(self.folder),
                       parts=[[str(packet),before["sha"]]])
            del job["result"]
            actual = self.pool.one(job)
            if actual!={k:v for k,v in before.items() if k not in ("sha","bytes")}:
                raise ValueError("Recovery mismatch at "+str(b))
            if self.buffered:
                index_io.flush(self.folder)
            self.accept(item)

    def base(self, n, bb, count, **proposal):
        start = self.cursor.get((n,bb),0)
        return dict(n=n,bb=bb,begin=start,end=start+count,batch=self.batch,
                    version=self.version,model=self.spec["model"],path=self.spec["path"],
                    audit=self.spec["audit"],**proposal)

    def parts(self, item):
        # Short chunks let slow, high-branching traversals finish independently.
        ids = list(range(item["begin"],item["end"]))
        width = self.pool.width
        block = max(1,min(8,len(ids)//(4*width)))
        todo = iter(enumerate(ids[i:i+block] for i in range(0,len(ids),block)))
        def work(w):
            result = []
            for k, group in todo:
                path = str(self.folder/f"job-{k}.part")
                job = dict(item,op="sample",folder=str(self.folder),length=self.length,
                           ids=group,output=path)
                r = w.run(job)
                result.append([path,r["sha"]])
            return result
        futures = [self.pool.executor.submit(work,w) for w in self.pool.workers]
        return [pair for f in futures for pair in f.result()]

    def merge(self, item, parts):
        output = self.folder/f"{self.batch:07}.bin"
        tmp = output.with_suffix(".tmp")
        result = self.pool.one(dict(item,op="merge",parts=parts,folder=str(self.folder),
                                    length=self.length,output=str(tmp)))
        if "sha" not in result or sha(tmp)!=result["sha"] or tmp.stat().st_size!=result["bytes"]:
            raise ValueError("Invalid journal output")
        with tmp.open("rb") as f:
            os.fsync(f.fileno())
        tmp.replace(output)
        if self.buffered:
            index_io.flush(self.folder)
        sealed = dict(item,result=result)
        atomic(output.with_suffix(".commit"),sealed)
        self.accept(sealed)
        return result

    def step(self, n, bb, count=None, **proposal):
        guard(extra=2*self.length)
        before = time.monotonic()
        item = self.base(n,bb,count or self.spec["batch"],**proposal)
        parts = self.parts(item)
        sampled = time.monotonic()
        result = self.merge(item,parts)
        end = time.monotonic()
        self.pool.sample_memory()
        elapsed = end-before
        metrics = dict(steps=self.batch,n=n,bb=bb,roots=self.roots,total_rows=self.rows,
            length=self.length,seconds=elapsed,merge=end-sampled,workers=self.pool.width,
            rate=(item["end"]-item["begin"])/elapsed,peak=self.pool.peak,
            version=self.version,wall=time.time(),io=self.pool.lock["pack"],**{k:v for k,v in result.items()
            if k in ("leaves","visits","ess","new","bytes","nodes")})
        with (self.folder/"cost.jsonl").open("a") as f:
            print(json.dumps(metrics),file=f)
        return metrics

    def grid(self,n,bb):
        return self.pool.one(dict(op="grid",folder=str(self.folder),length=self.length,
            n=n,bb=bb,deals=self.deals.get((n,bb),{})))
