"""Last independent development comparison on the phase 5 opponent mix."""
import argparse
from pathlib import Path
from study import M2, sha, st, summarize


def confirm(root, mode, samples):
    chosen = st.read(root / "selection.json")
    directory = root / "train" / str(chosen["seed"]) / str(chosen["factor"])
    folder = root / "dev" / f"confirm-{mode}-{samples}"
    folder.mkdir(exist_ok=True, parents=True)
    args = st.options(["--out", str(folder), "--hero", M2, "--control", "hard",
                       "--matrix", "individual", "--seed", "2150729", "--groups", "2",
                       "--budget", "hard=32,4", "--budget", f"{M2}={samples},4", "--workers", "2"])
    cfg, jobs = st.plan(args)
    cfg["study"] = dict(mode=mode, directory=str(directory),
                        tables={p.name: sha(p) for p in directory.glob("*.bin")})
    manifest = st.build_manifest(args, cfg, jobs)
    path = folder / "manifest.json"
    if path.exists():
        old = st.read(path)
        if any(manifest[k] != old[k] for k in ("source", "engine", "config", "jobs")):
            raise ValueError("Mixed confirmation runs")
    else:
        st.dump(path, manifest)
    st.run(args, manifest)
    result = summarize(folder, manifest)
    st.dump(folder / "metrics.json", result)
    print(folder.name, result["diff"], flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    root = parser.parse_args().root.resolve()
    for mode, samples in [("both", 13), ("local", 33), ("hybrid", 33)]:
        confirm(root, mode, samples)
