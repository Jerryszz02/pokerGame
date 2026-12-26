"""Fresh solver ablations on the checkpoint selected by study.py."""
import argparse
from pathlib import Path
from study import screen, st


def run(root):
    chosen = st.read(root / "selection.json")
    seed, factor = chosen["seed"], chosen["factor"]
    variants = [("table", 13), ("guard", 13), ("pricing", 13), ("passive", 13),
                ("local_only", 13), ("local", 13), ("local", 33), ("both", 13), ("local", 65)]
    for mode, samples in variants:
        screen(root, mode, seed, factor, samples, -1, "solver")
    for mode in ("local", "guard", "local_only"):
        screen(root, mode, seed, factor, 33, -1, "review")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    run(parser.parse_args().root.resolve())
