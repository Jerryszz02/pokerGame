"""Combine verified shards, preserving one point per independent deal."""
import json
from pathlib import Path
import sys
from batch import digest


def combine(folder, dest):
    with dest.open("x") as f:
        seen = set()
        for shard in sorted(folder.glob("*.jsonl")):
            if digest(shard) != shard.with_suffix(".sha").read_text():
                raise ValueError("Changed bank")
            for line in shard.open():
                row = json.loads(line)
                if row.get("skip"):
                    continue
                if row["tag"] in seen:
                    raise ValueError("Duplicate deal")
                seen.add(row["tag"])
                f.write(line)
    print(len(seen), digest(dest))


if __name__ == "__main__":
    combine(Path(sys.argv[1]), Path(sys.argv[2]))
