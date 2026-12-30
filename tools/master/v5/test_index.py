"""Verify a disposable cache backend against live immutable training evidence."""
import argparse
import json
import os
import tempfile
import time
from pathlib import Path

from lab import DATA, DOC, sha, queue, atomic
from bench import session, WIDTHS
from controller import Pool, Run, digest
from train import BASE, MODELS, CELLS, pinned
import index_io
import growth


def verify(model):
    src = BASE/model
    files = sorted(src.glob("*.commit"))
    logs = [json.loads(line) for line in (src/"cost.jsonl").read_text().splitlines()]
    if len(logs)!=len(files):
        raise ValueError("Incomplete timing log")
    print("prefix",len(files),logs[-1]["roots"],flush=True)
    started = time.monotonic()
    with tempfile.TemporaryDirectory(dir=DATA) as tmp:
        dest = Path(tmp)
        for file in [src/"config.json",*files,*(p.with_suffix(".bin") for p in files)]:
            os.link(file,dest/file.name)
        with Pool(1,buffered=True) as pool:
            run = Run(pool,dest,MODELS[model],128)
        index_io.flush(dest,True)
        if run.version!=logs[-1]["version"] or run.roots!=logs[-1]["roots"]:
            raise ValueError("Different cumulative ledger")
        fingerprints = {}
        for name in ("rows","index"):
            fingerprints[name] = sha(dest/name)
            if fingerprints[name]!=sha(src/name):
                raise ValueError("Different "+name)
        replay = time.monotonic()-started
        print("verified",run.roots,run.rows,replay,flush=True)
        # A full byte hash on the old index is meaningful only when the
        # interrupted run stopped at a complete barrier. Never adopt its
        # uncommitted data. Use changed, disjoint deals for the next test.
        comparison = []
        for width,buf in [(1,False),(1,True),(16,True)]:
            with Pool(width,buffered=buf) as pool, tempfile.TemporaryDirectory(dir=DATA) as work:
                run.buffered = buf
                run.pool = pool
                r = growth.trial(run,Path(work),"compatibility")
                if buf:
                    index_io.flush(Path(work),True)
                # Every slot, including ones overwritten within a single
                # batch, must agree after compaction.
                state = dict(version=r["version"],index=sha(Path(work)/"index"),rows=sha(Path(work)/"rows"))
                if comparison and comparison[0]["state"]!=state:
                    raise ValueError("Changed live probes")
                comparison.append(dict(buffered=buf,width=width,rate=r["rate"],state=state))
                print("probe",width,buf,r["rate"],flush=True)
        atomic(DOC/"index-validation.json",dict(prefix=run.version,roots=run.roots,batches=run.batch,
               bytes=fingerprints,seconds=replay,comparison=comparison,adapter=pool.lock["backend"],
               pack=pool.lock["pack"]))


if __name__=="__main__":
    with queue():
        verify("A")
