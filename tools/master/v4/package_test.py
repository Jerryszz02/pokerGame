"""Take copies of the frozen bundles into fresh directories and verify them."""
import json
import os
from pathlib import Path
import shutil
import sys
from tempfile import TemporaryDirectory
from queue_local import DATA, ROOT, atomic, exclusive, execute, sha
from shards import dispatch, runtime
from study import DOC, ENTRY
from learn import command, records


def playback(root, path):
    # Replay the first complete shard for every registered development
    # opponent with the packaged executable, strategy and average tables.
    design = json.loads((root/'screen.json').read_text())
    assert runtime(path)['pack']==design['pack']
    spec = design['jobs'][:4]
    expected = {}
    for i,job in enumerate(spec):
        for arm in job['arms'].values():
            if 'file' in arm:
                arm['file'] = str(path/Path(arm['file']).name)
        job['count'] = 3
        shard = root/f'paired/{i:04}-000000.jsonl'
        if sha(shard)!=json.loads(shard.with_suffix('.done').read_text())['sha']:
            raise ValueError('Corrupt original shard')
        for line in shard.read_text().splitlines():
            row = json.loads(line)
            expected[row['stream']] = row
    rows = dispatch(path/'replay',path,ENTRY,spec,3)
    for row in rows:
        ref = expected.pop(row['stream'])
        assert {k:len(v) for k,v in row.pop('us').items()}=={k:len(v) for k,v in ref.pop('us').items()}
        if row!=ref:
            raise ValueError('Different fixed decisions')
    assert not expected
    return len(rows)


def continuation(path, inventory):
    counts = {}
    for stem,settings in inventory['jobs'].items():
        if settings['config']['parent']:
            parent = next(p for p in (path/'parent').iterdir() if sha(p)==settings['config']['parent'])
            settings['prior'] = str(parent)
        # A no-op resume must verify levels and the RNG checkpoint without
        # adding extra training to the selected model.
        new = command(path,path/stem,settings)
        prior = records(path/stem)
        execute([new],1)
        if records(path/stem)!=prior:
            raise ValueError('Different export after resume')
        counts[stem] = prior[-1]['iterations']
    return counts


def verify(number):
    root = DATA/f'r{number}'
    archives = json.loads((DOC/f'r{number}-artifacts.json').read_text())
    result = {}
    for kind in ('play','resume'):
        original = root/'frozen'/kind
        if sha(original/'inventory.json')!=archives[kind]['inventory']:
            raise ValueError('Bad inventory')
        with TemporaryDirectory(dir=DATA) as folder:
            path = Path(folder)/kind
            shutil.copytree(original,path)
            inventory = json.loads((path/'inventory.json').read_text())
            if any(sha(path/name)!=v for name,v in inventory['sha256'].items()):
                raise ValueError('Bad artifact')
            result[kind] = playback(root,path) if kind=='play' else continuation(path,inventory)
    states = sorted((root/'frozen/resume').glob('*.save'))
    out = DATA/f'r{number}-mass.json'
    cmd = [os.environ['E'],'--headless','--path',ROOT,'--quit-after','5','-s',
           'tools/master/v4/concentration.gd','--',out,*states]
    execute([(cmd,{},DATA/f'r{number}-mass.log')],1)
    atomic(DOC/f'r{number}-mass.json',json.loads(out.read_text()))
    atomic(DOC/f'r{number}-package-test.json',result)
    print(result)


if __name__=='__main__':
    with exclusive():
        verify(int(sys.argv[1]))
