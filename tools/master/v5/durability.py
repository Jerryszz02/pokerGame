"""Independent, incremental journal backups. Only sealed IDs are restorable."""
import json
import os
from pathlib import Path
import shutil
from lab import DATA, atomic, guard, sha


def sync_folder(folder):
    fd = os.open(folder,os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def durable_copy(source, dest):
    tmp = dest.with_suffix(dest.suffix+".tmp")
    with source.open("rb") as src,tmp.open("wb") as out:
        shutil.copyfileobj(src,out)
        out.flush()
        os.fsync(out.fileno())
    if sha(source)!=sha(tmp):
        raise ValueError("Backup checksum mismatch")
    tmp.replace(dest)


def backup(run):
    """Two rolling tips point into an append-only mirror outside the run."""
    root = DATA/"backup"/run.folder.name
    root.mkdir(parents=True,exist_ok=True)
    head = root/"current.json"
    info = json.loads(head.read_text()) if head.exists() else {"batches":0}
    # Restore milestone and proposal files as well as the model itself.
    for source in [*run.folder.glob("at-*.json"),*(run.folder/"audit").glob("*/*.json")]:
        dest = root/source.relative_to(run.folder)
        if not dest.exists():
            dest.parent.mkdir(parents=True,exist_ok=True)
            durable_copy(source,dest)
    if info["batches"]>run.batch:
        raise ValueError("A newer backup exists")
    if info["batches"]==run.batch:
        if info.get("version")!=run.version:
            raise ValueError("Backup has diverged")
        return
    if info["batches"]==0:
        durable_copy(run.folder/"config.json",root/"config.json")
    for i in range(info["batches"],run.batch):
        for ext in (".bin",".commit"):
            src = run.folder/f"{i:07}{ext}"
            dst = root/src.name
            if dst.exists():
                if sha(dst)!=sha(src):
                    raise ValueError("Immutable journal conflict")
            else:
                durable_copy(src,dst)
    if head.exists():
        atomic(root/"previous.json",info)
    atomic(head,dict(version=run.version,batches=run.batch,roots=run.roots))
    sync_folder(root)


def restore(mirror, dest, previous=False):
    """Never overwrite a suspect run. Rebuild its cache with Run afterward."""
    from controller import digest
    tip = json.loads((mirror/("previous.json" if previous else "current.json")).read_text())
    dest.mkdir(parents=True,exist_ok=False)
    durable_copy(mirror/"config.json",dest/"config.json")
    version = digest(json.loads((dest/"config.json").read_text()))
    for i in range(tip["batches"]):
        guard()
        marker = mirror/f"{i:07}.commit"
        data = marker.with_suffix(".bin")
        record = json.loads(marker.read_text())
        if record["version"]!=version or record["batch"]!=i or sha(data)!=record["result"]["sha"]:
            raise ValueError("Invalid mirror")
        version = digest(record)
        durable_copy(data,dest/data.name)
        durable_copy(marker,dest/marker.name)
    if version!=tip["version"]:
        raise ValueError("Invalid backup tip")
    for source in [*mirror.glob("at-*.json"),*(mirror/"audit").glob("*/*.json")]:
        target = int(source.stem.split("-")[-1]) if source.name.startswith("at-") else int(source.parent.name)
        if target*10<=tip["roots"]:
            output = dest/source.relative_to(mirror)
            output.parent.mkdir(parents=True,exist_ok=True)
            durable_copy(source,output)
    sync_folder(dest)
