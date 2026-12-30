"""Independent development measurements for sampling and batch studies."""
from collections import Counter
import json
import os
from statistics import mean
from pathlib import Path

from bench import CELLS
from controller import Pool, Run
from lab import DATA, DOC, sha, atomic, queue
from freeze import freeze
from train import pinned
from development import dispatch
from match_report import read, paired
from pilot import WORK

SIZES = (1,32,128,512)
PROPOSALS = ("natural","stratified","holding","biased")


def costs(src):
    return [json.loads(line) for line in (src/"cost.jsonl").read_text().splitlines()]


def prefix(src, rows, tag):
    last = rows[-1]
    counts = Counter()
    prev = 0
    for r in rows:
        counts[f'{r["n"]}-{r["bb"]}'] += r["roots"]-prev
        prev = r["roots"]
    result = dict(batches=last["steps"],counts=counts,size=last["length"],version=last["version"],
                  roots=last["roots"])
    out = WORK/("play-"+tag)
    if not out.exists():
        freeze(src,tag,out,128,prefix=result)
    return result


def prepare():
    # Use the complete 512-arm wall time. If a faster arm ends before
    # that point, extend an independent journal copy to the same deadline.
    report = {}
    large = costs(WORK/"batch-512")
    wall = large[-1]["wall"]-large[0]["wall"]+large[0]["seconds"]
    for size in SIZES:
        src = WORK/f"batch-{size}"
        rows = costs(src)
        start = rows[0]["wall"]-rows[0]["seconds"]
        budget = rows[-1]["wall"]-start
        report[str(size)] = dict(roots=rows[-1]["roots"],elapsed=budget)
        if budget<wall:
            dest = WORK/f"extend-{size}"
            dest.mkdir(exist_ok=True)
            for path in src.iterdir():
                if path.suffix in (".bin",".commit",".json") and not (dest/path.name).exists():
                    os.link(path,dest/path.name)
            extra = []
            with Pool(1) as pool:
                run = Run(pool,dest,"batch-study-21583",size,False,22)
                day = dest/"cost.jsonl"
                if day.exists():
                    extra = costs(dest)
                def spent():
                    return extra[-1]["wall"]-extra[0]["wall"]+extra[0]["seconds"] if extra else 0.0
                while budget+spent()<wall:
                    extra.append(run.step(*CELLS[run.batch%10]))
                rows.extend(r for r in extra if budget+(r["wall"]-extra[0]["wall"]+extra[0]["seconds"])<=wall)
            src = dest
        else:
            rows = [r for r in rows if r["wall"]-start<=wall+1e-6]
        report["wall"+str(size)] = prefix(src,rows,"wall"+str(size))
    for mode in PROPOSALS:
        src = WORK/mode
        rows = costs(src)
        report[mode] = prefix(src,rows,mode)
        report[mode]["seconds"] = rows[-1]["wall"]-rows[0]["wall"]+rows[0]["seconds"]
    pinned(DOC/"pilot-prefixes.json",dict(wall=wall,arms=report))
    return report


def compare(tags):
    books = {}
    variants = {"U":{"mode":"U"}}
    for tag in tags:
        path = WORK/("play-"+tag)
        books[tag] = dict(folder=str(path),sha=sha(path/"play.json"))
        variants[tag] = dict(mode="T",book=tag)
    jobs = [dict(books=books,arms=list(variants),variants=variants,split=f"pilot-test-{b}",
        n=n,bb=d,pool="U",batch=b,count=30,ms=-1,table=False) for n,d in CELLS for b in (0,1)]
    # The same uniformly legal responder is used even when the focal seat
    # changes its proposal. This pilot has zero promotion weight.
    folder = WORK/"paired"
    dispatch(folder,jobs,12)
    data = list(read(folder))
    result = {}
    for tag in tags:
        groups = {}
        for j,r in data:
            key = (j["batch"],j["n"],j["bb"])
            groups.setdefault(key,[]).append(r["scores"][tag]-r["scores"]["U"])
        result[tag] = dict(paired(groups),sources=dict(sum(
            (Counter(r["sources"][tag]) for _,r in data),Counter())))
    atomic(DOC/"pilot-quality.json",result)


if __name__=="__main__":
    with queue():
        compare(prepare())
