"""Freeze independent selection and pricing worlds under three response models."""
import sys
import json
from queue_local import DATA, ROOT, exclusive, sha, atomic
from shards import dispatch


def reference(number):
    if number not in [1,2,3]:
        raise ValueError('Unknown round')
    root = DATA/f'r{number}'
    bank = root/'points.jsonl'
    spec = json.loads((root/'points.json').read_text())
    assert sha(bank)==spec['sha']
    jobs = [dict(bank=str(bank), count=spec['unique'], worlds=96, samples=73,
                 policies={'r9':'res://scripts/ai/master_v3/pinned.gd'})]
    rows = dispatch(root/'reference',DATA/'base','tools/master/v3/audit.gd',jobs,8,[bank])
    dest = root/'reference.jsonl'
    temp = dest.with_suffix('.partial')
    points = [json.loads(line) for line in bank.read_text().splitlines()]
    with temp.open('w') as f:
        for row,p in zip(rows,points,strict=True):
            assert row['tag']==p['tag'] and len(row['reference'])==3
            assert all(len(ref['values'])==len(row['moves']) for ref in row['reference'])
            f.write(json.dumps(row,sort_keys=True)+'\n')
    temp.replace(dest)
    report = dict(count=len(rows),worlds_per_phase=96,models=3,bank=sha(bank),sha=sha(dest))
    atomic(ROOT/f'docs/ai/master-v4/r{number}-reference.json',report)
    print(report)


if __name__=='__main__':
    with exclusive():
        reference(int(sys.argv[1]))
