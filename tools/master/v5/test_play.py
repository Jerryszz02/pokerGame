"""Verify load, deal reproducibility, and the isolated command-line player."""
import json
import subprocess
from lab import DATA, DOC, queue, atomic, sha, guard, END
from development import book
from controller import digest
from train import CELLS


def verify():
    app = DATA/"player"
    manifest = json.loads((app/"manifest.json").read_text())
    if sha(app/"Godot")!=manifest["binary"] or sha(app/"Godot.pck")!=manifest["pack"]:
        raise ValueError("Different player")
    reports = {}
    for target in (20000,400000):
        for seed in "ABC":
            spec = book(seed,target)
            folder = DATA/"play"/f"{seed}-{target}"
            view = json.loads((folder/"play.json").read_text())
            if view["version"]!=json.loads((DATA/"models"/seed/f"at-{target}.json").read_text())["version"]:
                raise ValueError("Different training prefix")
            results = {}
            for n,d in (CELLS if target==400000 else [(4,50)]):
                args = [app/"Godot","--headless","--",folder,spec["sha"],str(n),str(d),"F","test"]
                pair = []
                for attempt in range(2):
                    guard(END)
                    r = subprocess.run(args,timeout=30,capture_output=True,text=True)
                    if r.returncode or "ERROR:" in r.stdout+r.stderr or "PASS " not in r.stdout:
                        raise RuntimeError(r.stderr+r.stdout)
                    result = json.loads(r.stdout.split("PASS ")[1])
                    if len(result["net"])!=n or sum(result["net"]) or not result["actions"]:
                        raise ValueError("Invalid offline game")
                    pair.append(digest(result))
                if pair[0]!=pair[1]:
                    raise ValueError("Changed actions")
                results[f"{n}-{d}"] = pair[0]
            reports[folder.name] = dict(sha=spec["sha"],version=view["version"],counts=view["counts"],deals=results)
            print("OK",folder.name,len(results),flush=True)
    atomic(DOC/"offline.json",dict(models=reports,runtime=manifest["binary"],pack=manifest["pack"]))


if __name__=="__main__":
    with queue():
        verify()
