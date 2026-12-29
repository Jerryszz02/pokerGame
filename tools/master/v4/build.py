"""Pin a local Godot pack for a specific experiment, including training code."""
import json
import os
import shutil
import subprocess
import sys
from queue_local import ROOT, DATA, atomic, exclusive, sha
from shards import runtime


def build(name):
    baseline = runtime(DATA/'base')
    folder = DATA/name
    source = dict(baseline['sources'])
    for d in ('scripts/ai/master_v4','tools/master/v4','tests/master_v4'):
        source.update({str(p.relative_to(ROOT)):sha(p) for p in (ROOT/d).rglob('*.gd')})
    if any(sha(ROOT/k)!=v for k,v in source.items()):
        raise ValueError('Changed frozen files')
    if (folder/'lab.json').exists():
        if runtime(folder)['sources']!=source:
            raise ValueError('Choose a fresh experiment directory')
        return folder
    folder.mkdir(parents=True,exist_ok=True)
    shutil.copy2(DATA/'base/Godot',folder/'Godot')
    cmd = [os.environ['E'],'--headless','--path',ROOT,'--quit-after','5','-s',
           'tools/master/v4/pack.gd','--',folder/'Godot.pck']
    if subprocess.check_output([cmd[0],'--version'],text=True).strip()!=baseline['version']:
        raise ValueError('Editor and template must match')
    result = subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=120)
    if result.returncode or 'ERROR:' in result.stdout or 'PASS lab pack' not in result.stdout:
        raise RuntimeError(result.stdout[-1500:])
    if any(sha(ROOT/k)!=v for k,v in source.items()):
        raise ValueError('Changed while packing')
    lab = dict(baseline, sources=source, pack=sha(folder/'Godot.pck'), fixed_only=False)
    atomic(folder/'lab.json',lab)
    print(name,lab['pack'],flush=True)
    return folder


if __name__=='__main__':
    with exclusive():
        build(sys.argv[1])
