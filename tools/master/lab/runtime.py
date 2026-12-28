"""Build an immutable local development runtime from an installed Godot template."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[3]


def digest(path):
    with path.open("rb") as f:
        h = hashlib.sha256()
        for block in iter(lambda:f.read(1024*1024),b""):
            h.update(block)
    return h.hexdigest()


def build(args):
    folder = args.path.resolve()
    folder.mkdir(exist_ok=False,parents=True)
    if ROOT in folder.parents:
        raise ValueError("Use a directory outside the Godot project")
    binary = folder/"Godot"
    pack = binary.with_suffix(".pck")
    sources = [p for directory in ("scripts","tests/strength","tests/master_v3","tests/solver",
                "tests/fixtures/master","tests/fixtures/master_v2","tools/master/lab","tools/master/v3","assets/art/generated/collections")
               for p in (ROOT/directory).rglob("*") if p.suffix in (".gd",".bin",".json",".csv",".txt")]
    source_map = {p.relative_to(ROOT).as_posix():digest(p) for p in sources}
    with zipfile.ZipFile(args.template) as z:
        with z.open("macos_template.app/Contents/MacOS/godot_macos_release.universal") as src, binary.open("xb") as dst:
            shutil.copyfileobj(src,dst)
    binary.chmod(0o755)
    version = subprocess.check_output([binary,"--version"],cwd=folder,text=True).strip()
    if version != subprocess.check_output([args.editor,"--version"],cwd=folder,text=True).strip():
        raise ValueError("Use matching editor and template versions")
    cmd = [args.editor,"--headless","--path",ROOT,"--quit-after","5","-s","tools/master/lab/pack.gd","--",pack]
    if args.fixed_only:
        cmd.append("--fixed-only")
    result = subprocess.run(cmd,check=True,timeout=120,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
    if "PASS lab pack" not in result.stdout or "ERROR:" in result.stdout:
        raise RuntimeError(result.stdout[-1500:])
    if any(digest(ROOT/name)!=v for name,v in source_map.items()):
        raise ValueError("Sources changed during packing")
    lock = dict(binary=digest(binary),pack=digest(pack),version=version,fixed_only=args.fixed_only,sources=source_map)
    (folder/"lab.json").write_text(json.dumps(lock,indent=2,sort_keys=True)+"\n")
    print(version,"fixed only" if args.fixed_only else "original evaluator",lock["pack"])


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("path",type=Path)
    p.add_argument("--editor",required=True,type=Path)
    p.add_argument("--template",required=True,type=Path)
    p.add_argument("--fixed-only",action="store_true")
    build(p.parse_args())
