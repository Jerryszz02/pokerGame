"""Export verified prefixes independently of the resumable training state."""
from collections import defaultdict
import json
import os
from pathlib import Path
import subprocess
import time
from controller import digest, runtime
from lab import DATA, END, ROOT, queue, guard, sha, atomic

GODOT = os.getenv("GODOT","/Applications/Godot_mono.app/Contents/MacOS/Godot")


def launch(entry, job, log, deadline=END):
    guard(deadline)
    cmd = [GODOT,"--headless","--path",ROOT,"-s",entry,"--",job]
    with log.open("wb") as f:
        p = subprocess.run(cmd,stdout=f,stderr=subprocess.STDOUT,timeout=deadline-time.time())
    text = log.read_text()
    if p.returncode or "ERROR:" in text or "PASS " not in text:
        raise RuntimeError(text[-1800:])


def freeze(folder, target, output, window=10_000, prefix=None):
    lock = runtime()
    spec = json.loads((folder/"config.json").read_text())
    if spec["code"]!=digest(lock["files"]):
        raise ValueError("Changed training code")
    milestone = prefix or json.loads((folder/f"at-{target}.json").read_text())
    version = digest(spec)
    parts = defaultdict(list)
    for b in range(milestone["batches"]):
        path = folder/f"{b:07}.commit"
        row = json.loads(path.read_text())
        if row["version"]!=version or b!=row["batch"]:
            raise ValueError("Discontinuous journal")
        parts[f'{row["n"]}-{row["bb"]}'].append(
            [str(path.with_suffix(".bin")),row["result"]["sha"],version,row["end"],b])
        version = digest(row)
    if version!=milestone["version"] or len(parts)!=10 or any(
            v[-1][3]!=(prefix["counts"][k] if prefix else target) for k,v in parts.items()):
        raise ValueError("Incomplete checkpoint")
    work = output.parent/("building-"+output.name)
    (work/"audit").mkdir(exist_ok=True,parents=True)
    job = work/"audit/export.json"
    atomic(job,dict(rows=str(folder/"rows"),output=str(work),model=spec["model"],version=version,
                    length=milestone["size"],parts=parts,window=window))
    launch("tools/master/v5/export.gd",job,work/"audit/export.log")
    info = json.loads((work/"play.json").read_text())
    for key,h in info["files"].items():
        if not h or sha(work/f"{key}.bin")!=h:
            raise ValueError("Bad output table")
    evidence = output.parent/("evidence-"+output.name)
    (work/"audit").rename(evidence)
    work.rename(output)
    atomic(evidence/"freeze.json",dict(manifest=sha(output/"play.json"),version=version,target=target))
    print(output,sha(output/"play.json"),flush=True)


if __name__ == "__main__":
    import sys
    with queue():
        for arg in sys.argv[1:]:
            name,target = arg.split("/")
            freeze(DATA/"models"/name,int(target),DATA/"play"/f"{name}-{target}")
