"""Assemble an isolated training package from an explicit source list."""
import os
from pathlib import Path
import re
import shutil
import subprocess
from lab import ROOT, DATA, sha, atomic

GAME = "card deck table_state match_config decision_snapshot poker_round hand_evaluator progression wardrobe_catalog"
AI = "abstraction cards probability round"
TRAIN = "worker store sampler grid ledger traversal"
ENGINE = "6135ad137facbb26cd73a5f7f7d541d334a84fc81650e870ef075cdd14a129cd"


def sources():
    return sorted(str(f.relative_to(ROOT)) for f in ROOT.glob("assets/art/generated/collections/*/catalog.gd")) + [f"{d}/{name}.gd" for d, names in [
        ("scripts/game",GAME), ("scripts/ai/master_v5",AI), ("tools/master/v5",TRAIN)
    ] for name in names.split()]


ADAPTER = "tools/master/v5/buffered_index.gd"
STORE = "tools/master/v5/store.gd"


def adapted_store():
    """Change only the backing file type, leaving keys and record bytes intact."""
    src = (ROOT/STORE).read_text()
    for old,new in [('var index: FileAccess','var index'),
            ('index = FileAccess.open(', 'index = preload("res://'+ADAPTER+'").open('),
            ('var chunk := index.', 'var chunk: PackedByteArray = index.')]:
        if src.count(old)!=1:
            raise ValueError("Storage interface changed")
        src = src.replace(old,new)
    return src


def build(play=False, buffered=False):
    folder = DATA/("player" if play else "buffered" if buffered else "training")
    folder.mkdir(exist_ok=True)
    if sha(DATA/"old/Godot") != ENGINE:
        raise ValueError("Wrong template")
    if not (folder/"Godot").exists():
        shutil.copy2(DATA/"old/Godot", folder/"Godot")
    if sha(folder/"Godot") != ENGINE:
        raise ValueError("Changed runtime")
    files = sources()
    if play:
        files = [f for f in files if not f.startswith("tools/")]
        files += ["scripts/ai/master_v5/"+name+".gd" for name in
                  ("book","strategy","search","world","local")]
        files.append("tools/master/v5/play.gd")
    if buffered:
        (folder/"store.gd").write_text(adapted_store())
    (folder/"sources").write_text("\n".join(files)+"\n")
    cache = (ROOT/".godot/global_script_class_cache.cfg").read_text()
    classes = [obj for obj in re.findall(r"{[^{}]*}",cache) if any(
        '"res://'+f+'"' in obj for f in files+["scripts/ai/personalities.gd"])]
    (folder/"classes").write_text("list=["+", ".join(classes)+"]\n")
    cmd = [os.getenv("GODOT","/Applications/Godot_mono.app/Contents/MacOS/Godot"),
           "--headless","--path",ROOT,"-s","tools/master/v5/pack.gd","--",folder]
    if play:
        cmd.append("play")
    if buffered:
        cmd.append("buffered")
    p = subprocess.run(cmd,capture_output=True,timeout=60)
    if p.returncode or b"ERROR:" in p.stdout+p.stderr or b"PASS M5 pack" not in p.stdout:
        raise RuntimeError(p.stdout+p.stderr)
    info = dict(binary=ENGINE,pack=sha(folder/"Godot.pck"),files={f:sha(ROOT/f) for f in files})
    if buffered:
        info["backend"] = dict(adapter=sha(ROOT/ADAPTER),store=sha(folder/"store.gd"),
                               io=sha(ROOT/"tools/master/v5/index_io.py"))
        original = __import__("json").loads((DATA/"training/manifest.json").read_text())
        if info["files"]!=original["files"]:
            raise ValueError("Different logical trainer")
    atomic(folder/"manifest.json",info)
    print(sha(folder/"Godot.pck"))


if __name__ == "__main__":
    import sys
    build("--play" in sys.argv,"--buffered" in sys.argv)
