"""Replay only the three previously disclosed M3 development grids."""
from concurrent.futures import ThreadPoolExecutor
import json
import os
import subprocess
import sys
import time
from lab import DATA, ROOT, DOC, guard, queue, sha, atomic

sys.path.insert(0, str(ROOT / "tools/master/v3"))
from replay_grid import differences
from review_matches import PLAN, verify_schedule
from series import verify_groups
from synthesis import load

OLD = DATA / "old"
PACK = OLD / "Godot.pck"


def run(item):
    mode, i, spec = item
    dest = OLD / f"{mode}-{i}.jsonl"
    marker = dest.with_suffix(".done")
    if not marker.exists() or not dest.exists() or sha(dest) != marker.read_text():
        guard()
        cmd = [OLD / "Godot","--headless","--",
               json.dumps(dict(spec, begin=0, end=5)),dest]
        p = subprocess.run(cmd, env=dict(os.environ, M3_ENTRY="tools/master/v3/paired_trace.gd"),
                           capture_output=True, timeout=900)
        if p.returncode or b"ERROR:" in p.stderr+p.stdout or b"PASS paired trace" not in p.stdout:
            raise RuntimeError((p.stdout+p.stderr)[-1800:])
        marker.write_text(sha(dest))
    return [json.loads(x) for x in dest.read_text().splitlines()]


def main():
    plan = json.loads(PLAN.read_text())
    if sha(PACK) != plan["lab"]["pack"] or sha(OLD/"Godot") != plan["lab"]["binary"]:
        raise ValueError("Unpinned historical runtime")
    report = {"runtime":plan["lab"], "grids":{}}
    with ThreadPoolExecutor(8) as pool:
        for mode in ("single", "table", "equal"):
            started = time.monotonic()
            original = OLD / "M3-10c59fb/evidence" / ("final-review-"+mode)
            design = verify_schedule(original, plan, mode)
            timed, source = load(original)
            if source != json.loads((DOC.parent/f"master-v3/review/{mode}.json").read_text())["source"]:
                raise ValueError("Historical evidence mismatch")
            fixed = [dict(j,ms=-1,count=5,controls=j["controls"]+["r2"]) for j in design]
            rows = []
            for i, group in enumerate(pool.map(run, [(mode,i,j) for i,j in enumerate(fixed)])):
                rows.extend(group)
                if i%10 == 0:
                    print(mode,len(rows),flush=True)
            verify_groups(rows, fixed)
            changes = differences(timed, rows)
            report["grids"][mode] = dict(groups=len(rows), seconds=time.monotonic()-started,
                records=sum(len(r["trace"]["candidate"])*(len(r["scores"])-1) for r in rows),
                differences=changes, source=source)
            atomic(DATA/"replay.json",report)
            if changes:
                raise ValueError(changes[:5])
    if [sum(x[k] for x in report["grids"].values()) for k in ("groups","records")] != [860,8720]:
        raise ValueError("Incomplete control replay")
    atomic(DOC/"replay.json",report)


if __name__ == "__main__":
    with queue():
        main()
