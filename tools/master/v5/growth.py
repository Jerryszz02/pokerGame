"""Remeasure a larger table on isolated APFS clones, using one queue."""
from copy import copy, deepcopy
import json
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

from bench import CELLS, WIDTHS, LOG, session
from lab import DOC, guard, atomic


def trial(run, dest, label):
    probe = copy(run)
    probe.folder = dest
    probe.cursor = dict(run.cursor)
    probe.deals = deepcopy(run.deals)
    probe.spec = dict(run.spec,model="growth-"+label)
    for name in (["index","rows","index.changes"] if run.buffered else ["index","rows"]):
        subprocess.run(["cp","-c",run.folder/name,dest/name],check=True)
    return session(probe)


def remeasure(run, mark):
    folder = LOG/"growth"/str(mark)
    folder.mkdir(exist_ok=True,parents=True)
    report = {}
    expected = None
    start = time.monotonic()
    for width in WIDTHS:
        run.pool.resize(width)
        stats = []
        for i in range(4 if width==1 else 6):
            guard(extra=2*run.length)
            path = folder/f"{width}-{i}.json"
            if not path.exists():
                with tempfile.TemporaryDirectory(dir=folder) as tmp:
                    r = trial(run,Path(tmp),str(mark))
                    atomic(path,dict(r,base=run.version))
            r = json.loads(path.read_text())
            expected = expected or r["version"]
            if r["base"]!=run.version or r["version"]!=expected:
                raise ValueError("Mismatch in live table comparison")
            if r["before"]["swap"]!=r["after"]["swap"]:
                raise MemoryError("Swap changed")
            if i:
                stats.append(r)
        report[width] = {key:statistics.median(t[key] for t in stats)
                         for key in ("rate","cpu","peak","merge","seconds")}
        print("growth",mark,width,report[width],flush=True)
    best = max(x["rate"] for x in report.values())
    selected = min(k for k,v in report.items() if v["rate"]>=best*.95)
    run.pool.resize(selected)
    atomic(DOC/f"growth-{mark}.json",dict(base=run.version,rows=run.rows,
        seconds=time.monotonic()-start,version=expected,results=report,width=selected))
    return selected
