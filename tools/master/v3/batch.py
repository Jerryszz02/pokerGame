"""Run a bounded development manifest. Completed shards survive interruption."""
import argparse
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time

ROOT = Path(__file__).resolve().parents[3]
ENGINE = os.getenv("G", "/Applications/Godot_mono.app/Contents/MacOS/Godot")


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(folder, spec, deadline, chunk):
    folder.mkdir(parents=True, exist_ok=True)
    entry = spec.get("entry", "run")
    timed = any(j.get("ms", -1) >= 0 for j in spec["jobs"])
    manifest = folder / "manifest.json"
    sources = [*ROOT.glob("scripts/**/*.gd"), ROOT / "tests/strength/table.gd",
               *ROOT.glob("tools/master/v3/*.gd"), *ROOT.glob("tests/fixtures/master_v2/*")]
    inputs = set()
    for j in spec["jobs"]:
        inputs.update(Path(p) for p in j.get("snapshots", []))
        if j.get("pool") == "master":
            sources.extend(ROOT.glob("tests/fixtures/master/*"))
        for key in ("reference", "bank"):
            if j.get(key):
                inputs.add(Path(j[key]))
        for arm in j.get("arms", {}).values():
            if arm.get("table"):
                inputs.add(Path(arm["table"]))
    lock = dict(inputs={str(p):digest(p) for p in inputs},spec=spec, chunk=chunk, sources={str(p.relative_to(ROOT)): digest(p) for p in sources})
    runtime = os.getenv("M3_LAB")
    if runtime:
        binary = Path(runtime).resolve() / "Godot"
        build = json.loads((binary.parent / "lab.json").read_text())
        if timed and build["fixed_only"]:
            raise ValueError("Timed runs require the original evaluator")
        if digest(binary)!=build["binary"] or digest(binary.with_suffix(".pck"))!=build["pack"]:
            raise ValueError("Changed lab runtime")
        lock["sources"] = build["sources"]
        lock["runtime"] = {k:v for k,v in build.items() if k!="sources"}
    if manifest.exists() and json.loads(manifest.read_text()) != lock:
        raise ValueError("Changed code or jobs. Use a new output directory")
    manifest.write_text(json.dumps(lock, sort_keys=True))
    tasks = []
    for k, j in enumerate(spec["jobs"]):
        for i in range(0, j["count"], chunk):
            job = dict(j, begin=i, end=min(j["count"], i+chunk))
            tasks.append((folder / f"{k:03}-{i:06}.jsonl", job))

    def work(task):
        path, job = task
        stamp = path.with_suffix(".sha")
        if path.exists() and stamp.exists() and path.with_suffix(".seconds").exists():
            if digest(path) != stamp.read_text():
                raise ValueError(f"Corrupt checkpoint {path}")
            return
        left = deadline - time.time()
        if left <= 0:
            raise TimeoutError("Deadline reached")
        temp = path.with_suffix(".tmp")
        cmd = [ENGINE, "--headless", "--path", str(ROOT), "-s", f"tools/master/v3/{entry}.gd",
               "--", json.dumps(job), str(temp)]
        env = None
        if runtime:
            cmd = [str(binary), "--headless", "--", json.dumps(job), str(temp)]
            env = dict(os.environ,M3_ENTRY=f"tools/master/v3/{entry}.gd")
        start = time.monotonic()
        proc = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, timeout=min(left, 900))
        if proc.returncode or "ERROR:" in proc.stdout or "PASS " not in proc.stdout:
            raise RuntimeError(proc.stdout[-2000:])
        rows = [json.loads(x) for x in temp.read_text().splitlines()]
        if len(rows) != job["end"] - job["begin"]:
            raise ValueError("Incomplete shard")
        temp.replace(path)
        stamp.write_text(digest(path))
        path.with_suffix(".seconds").write_text(str(time.monotonic() - start))

    # Never keep running the rest of a failed experiment.
    pool = concurrent.futures.ThreadPoolExecutor(1 if timed else 2)
    try:
        for i, _ in enumerate(pool.map(work, tasks)):
            if (i+1) % 10 == 0 or i+1 == len(tasks):
                print(f"{folder.name} {i+1}/{len(tasks)}", flush=True)
    finally:
        pool.shutdown(wait=True, cancel_futures=True)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder", type=Path)
    p.add_argument("spec", type=json.loads)
    p.add_argument("--deadline", type=float, required=True, help="Unix time")
    p.add_argument("--chunk", type=int, default=16)
    a = p.parse_args()
    run(a.folder.resolve(), a.spec, a.deadline, a.chunk)
