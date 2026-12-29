"""Separate replay and resume inventories. No implicit promotion."""
import json
from pathlib import Path
import shutil
import sys
from queue_local import DATA, ROOT, atomic, exclusive, sha
from shards import register, runtime
from resilience import pointers, initial
from learn import DOC, records


def pin(directory, name, source):
    target = directory/name
    target.parent.mkdir(exist_ok=True,parents=True)
    digest = sha(source)
    if target.exists():
        if sha(target)!=digest:
            raise ValueError('Conflicting frozen data '+name)
    else:
        tmp = target.with_suffix('.copying')
        shutil.copy2(source,tmp)
        if sha(tmp)!=digest:
            raise ValueError('Incomplete copy')
        tmp.replace(target)
    return digest


def freeze(number,lab):
    root = DATA/f'r{number}'
    training = root/'training'
    plan = json.loads((training/'manifest.json').read_text())
    info = runtime(lab)
    if info['pack']!=plan['pack']:
        raise ValueError('Runtime changed')
    summaries = json.loads((DOC/f'r{number}-curves.json').read_text())
    packages = {}
    for kind in ['play','resume']:
        path = root/'frozen'/kind
        archive = {name:pin(path,name,lab/name) for name in ['Godot','Godot.pck','lab.json']}
        for stem,spec in plan['jobs'].items():
            curve = records(training/stem)
            if curve!=summaries['curves'][stem] or [r['level'] for r in curve]!=[1,4,16]:
                raise ValueError('Missing or stale curve')
            if kind=='play':
                files = [f'{stem}-{r["level"]}.bin' for r in curve]
            else:
                files = [stem+ext for ext in ['.save','.previous','.json','-1.bin','-4.bin','-16.bin']]
                if sha(training/(stem+'.save'))!=summaries['resume'][stem]:
                    raise ValueError('Changed training state')
                if 'prior' in spec:
                    src = Path(spec['prior'])
                    archive['parent/'+src.name] = pin(path,'parent/'+src.name,src)
            for name in files:
                archive[name] = pin(path,name,training/name)
        jobs = {k:{field:value for field,value in job.items() if field!='prior'}
                for k,job in plan['jobs'].items()}
        register(path/'inventory.json',dict(kind=kind,generation=number,jobs=jobs,sha256=archive,
                 fallback='same fixed prior',target='self-play',origin=sha(training/'manifest.json')))
        packages[kind] = dict(inventory=sha(path/'inventory.json'),files=len(archive),
                            bytes=sum((path/k).stat().st_size for k in archive))
    atomic(DOC/f'r{number}-artifacts.json',packages)
    return packages


if __name__=='__main__':
    with exclusive():
        print(freeze(int(sys.argv[1]),DATA/sys.argv[2]))
