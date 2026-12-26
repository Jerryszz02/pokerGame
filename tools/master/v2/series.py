"""Local independent training shards. No matches or wall-clock tests here."""
import argparse
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import time

ROOT = Path(__file__).resolve().parents[3]
SEEDS = (1539287, 5820953, 8376911)
LEVELS = (1, 4, 16, 64)
SHARDS = [(n, d) for n in range(2, 7) for d in (10, 50, 100, 200)]


def target(n, d):
    if (n, d) in ((2, 100), (4, 50)):
        return 3072
    return 1536 if d in (50, 100) else 768


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def train(task):
    seed, n, d, factor = task
    shard = f"{n}p-{d}bb"
    directory = args.out / str(seed)
    out = directory / str(factor)
    out.mkdir(parents=True, exist_ok=True)
    dest = out / (shard + ".json")
    count = factor * target(n, d)
    saved = out / (shard + ".checkpoint")
    if dest.exists() and saved.exists():
        data = json.loads(dest.read_text())
        if data["iterations"] != count or sha(out / (shard + ".bin")) != data["sha256"]:
            raise ValueError("Changed export " + str(dest))
        return
    cmd = [args.godot, "--headless", "--path", str(ROOT), "-s", "tools/master/v2/train.gd",
           "--", str(directory), str(out), str(n), str(d), str(seed + n * 1000 + d), str(count)]
    start = time.monotonic()
    while True:
        result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        with (out / (shard + ".log")).open("a") as log:
            log.write(result.stdout)
        if result.returncode == 3 and "saved " in result.stdout:
            continue
        if result.returncode or "ERROR:" in result.stdout or "PASS export" not in result.stdout:
            raise ValueError(result.stdout[-1500:])
        break
    data = json.loads(dest.read_text())
    src = directory / (shard + "." + str(data["slot"]))
    # Keep the exact state at all four levels even after rotating saves.
    tmp = saved.with_suffix(".partial")
    shutil.copyfile(src, tmp)
    if sha(src) != sha(tmp):
        raise ValueError("Incomplete milestone " + str(tmp))
    tmp.replace(saved)
    print(seed, factor, shard, count, data["updates"], round(time.monotonic()-start, 2), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    parser.add_argument("--workers", type=int, choices=range(1, 7), default=2)
    parser.add_argument("--through", type=int, choices=LEVELS, default=64)
    args = parser.parse_args()
    args.out = args.out.resolve()
    args.out.mkdir(parents=True, exist_ok=True)
    files = [*Path(__file__).parent.glob("*.gd"), ROOT / "scripts/ai/master_v2/state.gd",
             ROOT / "scripts/ai/master_v2/library.gd", Path(__file__)]
    for folder in ("scripts/game", "scripts/ai/master", "scripts/ai/solver"):
        files.extend((ROOT / folder).glob("*.gd"))
    files.extend(ROOT / p for p in ("tools/master/trainer.gd", "tools/master/pack.gd",
                                    "scripts/ai/starting_hand_table.gd"))
    versions = {str(p.relative_to(ROOT)): sha(p) for p in files}
    versions["engine"] = subprocess.check_output([args.godot, "--version"], text=True).strip()
    versions["archive"] = "e97362d01f5024182056d8ece76819795b58850d"
    lock = args.out / "versions.json"
    if lock.exists() and json.loads(lock.read_text()) != versions:
        raise ValueError("Changed training code or engine")
    lock.write_text(json.dumps(versions, indent=2, sort_keys=True))
    with concurrent.futures.ThreadPoolExecutor(args.workers) as pool:
        for factor in LEVELS:
            tasks = [(s, n, d, factor) for n, d in SHARDS for s in SEEDS]
            list(pool.map(train, sorted(tasks, key=lambda t: -target(t[1], t[2])*t[1])))
            print("COMPLETE", factor, flush=True)
            if factor == args.through:
                break
