"""Exercise the complete restart, inventory, export and load path on test data."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
from unittest.mock import patch

from controller import Pool, Run
from train import phase, CELLS
from freeze import freeze, GODOT
from lab import queue, sha, DATA, DOC, ROOT, atomic
from durability import restore


def exercise(work):
    with patch("durability.DATA",work), Pool(8) as pool:
        run = Run(pool,work/"original","dry-run",32,False,21)
        phase(run,"pilot",[32,64,96])
        before = run.version
        grid = run.grid(6,100)
        if len(grid["core"])!=3380 or len(grid["deals"])!=1014:
            raise ValueError("Incomplete grid")
        mirror = work/"backup/original"
        restore(mirror,work/"restored")
        restore(mirror,work/"previous",True)
        recovered = Run(pool,work/"restored","dry-run",32,False,21)
        if recovered.version!=before or sha(recovered.folder/"rows")!=sha(run.folder/"rows"):
            raise ValueError("Changed restart")
        older = Run(pool,work/"previous","dry-run",32,False,21)
        phase(older,"pilot",[32,64,96])
        if older.version!=before:
            raise ValueError("Older restart mismatch")
        for cell in CELLS:
            run.step(*cell,32,bias=True,routes=run.grid(*cell)["routes"])
        for cell in CELLS:
            recovered.step(*cell,32,bias=True,routes=recovered.grid(*cell)["routes"])
        if run.version!=recovered.version:
            raise ValueError("Changed proposal resume")
    freeze(run.folder,96,work/"play",32)
    freeze(recovered.folder,96,work/"replay",32)
    fingerprint = sha(work/"play/play.json")
    if sha(work/"replay/play.json")!=fingerprint:
        raise ValueError("Export mismatch")
    args = [GODOT,"--headless","--path",ROOT,"-s","tests/master_v5/search.gd",
            "--",work/"play",fingerprint]
    good = subprocess.run(args,capture_output=True,timeout=240)
    if good.returncode or b"ERROR:" in good.stdout+good.stderr or b"PASS search" not in good.stdout:
        raise RuntimeError((good.stdout+good.stderr)[-1800:])
    (work/"play/6-100.bin").write_bytes(b"corrupt")
    bad = subprocess.run(args,capture_output=True,timeout=60)
    if not bad.returncode:
        raise ValueError("Corrupt table accepted")
    atomic(DOC/"export-replay.json",dict(roots=960,after_supplement=run.roots,earlier=before,
            version=run.version,play=fingerprint,corrupt_rejected=True))
    print("PASS independent mirror, older restart, supplement and frozen replay",flush=True)


if __name__=="__main__":
    with queue(), tempfile.TemporaryDirectory(dir=DATA) as tmp:
        exercise(Path(tmp))
