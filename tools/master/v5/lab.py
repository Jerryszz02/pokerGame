"""Local offline research queue. Only the controller owns a writable model."""
from contextlib import contextmanager
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import time

ROOT = Path(__file__).resolve().parents[3]
DATA = Path(os.getenv("M5_DATA", ROOT.parent / "m5-run")).resolve()
DOC = ROOT / "docs/ai/master-v5"
START = 1798622883
CUTOFF = START + 132 * 3600
END = START + 168 * 3600
GIB = 1024**3


def sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def atomic(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with tmp.open("w") as f:
        json.dump(content, f, allow_nan=False, sort_keys=True, indent=2)
        f.write("\n")
        f.flush()
        os.fsync(f.fileno())
    tmp.replace(path)


@contextmanager
def queue():
    DATA.mkdir(parents=True, exist_ok=True)
    lock = Path.home() / ".cache/pokergame/m4.queue.lock"
    lock.parent.mkdir(parents=True, exist_ok=True)
    with lock.open("a") as f:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def guard(deadline=CUTOFF, extra=0):
    if time.time() >= deadline or shutil.disk_usage(DATA).free < 100 * GIB + extra:
        raise RuntimeError("Time or storage reserve reached")
    if subprocess.check_output(["sysctl","-n","kern.memorystatus_vm_pressure_level"]).strip() != b"1":
        raise RuntimeError("Memory pressure")
