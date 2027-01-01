"""Storage-only replication of Godot's ordered, already addressed bytes."""
import mmap
import os

# Limit each process to 192 MiB and the shared tail to 96 MiB plus one batch.
LIMIT = 1<<22


def reset(folder):
    (folder/"index.changes").write_bytes(os.urandom(8))


def flush(folder, force=False):
    log = folder/"index.changes"
    size = log.stat().st_size-8
    if size<0 or size%24:
        raise ValueError("Torn index tail")
    if not force and size<24*LIMIT:
        return
    # Delta slot, token and pointer are emitted by the sole Godot writer.
    # Copy each opaque 16-byte record verbatim, in order, between batches.
    import struct
    with (folder/"index").open("r+b") as f, mmap.mmap(f.fileno(),0) as image, log.open("rb") as src:
        src.seek(8)
        while block:=src.read(24*65536):
            for slot,value in struct.iter_unpack("<Q16s",block):
                image[16*slot:16*slot+16] = value
        image.flush()
    reset(folder)
