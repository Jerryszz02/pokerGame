"""Recover each primary from its previous save to its exact frozen iteration."""
import json
import os
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory

from learn import DOC, command, config, records
from queue_local import DATA, ROOT, atomic, exclusive, execute, sha
from shards import runtime


def replay(temp):
    tasks = []
    pairs = {}
    exports = {}
    for number in (1,2,3):
        package = DATA/f'r{number}/frozen/resume'
        expected = json.loads((DOC/f'r{number}-artifacts.json').read_text())['resume']
        if sha(package/'inventory.json')!=expected['inventory']:
            raise ValueError('Changed resume inventory')
        runtime(package)
        manifest = json.loads((package/'inventory.json').read_text())
        for i in range(3):
            name = f'external-prior-{i}'
            label = f'r{number}-{name}'
            origin = package/name
            output = temp/label
            for suffix in ('.previous','.save','.json','-1.bin','-4.bin','-16.bin'):
                if sha(package/(name+suffix))!=manifest['sha256'][name+suffix]:
                    raise ValueError('Bad source '+label+suffix)
            for suffix in ('-1.bin','-4.bin'):
                shutil.copyfile(package/(name+suffix),temp/(label+suffix))
            shutil.copyfile(origin.with_suffix('.previous'),output.with_suffix('.save'))
            last = records(origin)[-1]
            # Rebuild the original serialization order of the training config.
            registered = manifest['jobs'][name]['config']
            cfg = config(number,registered['seed'],True)
            if number==3:
                cfg['balanced'] = True
            if cfg!=registered or last['level']!=16:
                raise ValueError('Different primary model')
            # With unit step count, the target is an absolute iteration number.
            # Only the temporary output label changes. Do not exceed this target.
            spec = dict(config=cfg,steps=1,levels=[last['iterations']])
            tasks.append(command(package,output,spec))
            pairs[label] = [str(origin.with_suffix('.previous')),str(origin.with_suffix('.save')),
                            str(output.with_suffix('.save'))]
            exports[label] = dict(iterations=last['iterations'],sha=last['sha'])
    limits = json.loads((DATA/'workers.json').read_text())
    execute(tasks,min(limits['maximum'],limits['train']),timeout=900)
    for label,target in exports.items():
        actual = records(temp/label)[-1]
        if any(target[k]!=actual[k] for k in target):
            raise ValueError('Export mismatch '+label)
    log = temp/'state.log'
    cmd = [os.environ['E'],'--headless','--path',ROOT,'-s','tests/master_v4/check_state.gd','--',json.dumps(pairs)]
    execute([(cmd,{},log)],1)
    counts = json.loads(next(s for s in log.read_text().splitlines() if s.startswith('{')))
    for label,entry in exports.items():
        entry['restored_steps'] = counts[label]
    if any(not any(counts[k]>0 for k in counts if k.startswith(f'r{n}-')) for n in (1,2,3)):
        raise ValueError('No actual continuation for one or more rounds')
    return exports


if __name__=='__main__':
    with exclusive(), TemporaryDirectory(dir=DATA) as folder:
        result = replay(Path(folder))
        atomic(DOC/'restored.json',result)
        print('PASS exact state and export',len(result),'models',sum(x['restored_steps'] for x in result.values()),'steps')
