"""One natural point per hand. Supplement high commitments on separate deals."""
import json
import sys
from build import build
from queue_local import DATA, ROOT, atomic, exclusive, sha
from shards import dispatch, register


def points(number, lab):
    if number not in (1,2,3):
        raise ValueError('Unregistered generation')
    path = DATA/f'r{number}'
    natural = 3000
    target = 1000
    jobs = [dict(count=natural, stress=False, split=f'm4-r{number}-natural')]
    rows = dispatch(path/'natural',lab,'tools/master/v4/bank.gd',jobs,25)
    assert len(rows)==natural and not any(r.get('skip') for r in rows)
    overlap = sum(r['high'] for r in rows)
    attempted = high = 0
    while overlap+high<target:
        jobs = [dict(count=2500,stress=True,split=f'm4-r{number}-high-{attempted}')]
        more = dispatch(path/f'high-{attempted}',lab,'tools/master/v4/bank.gd',jobs,50)
        attempted += len(more)
        for row in more:
            if row.get('high') and high+overlap<target:
                rows.append(row)
                high += 1
        print('bank',number,natural,overlap,attempted,high,flush=True)
        if attempted >= 100000 and high+overlap<target:
            raise ValueError('Insufficient high-cost opportunities')
    assert len(set(r['tag'] for r in rows))==len(rows)
    dest = path/'points.jsonl'
    tmp = dest.with_suffix('.tmp')
    tmp.write_text(''.join(json.dumps(r,sort_keys=True)+'\n' for r in rows))
    if dest.exists() and sha(tmp)!=sha(dest):
        raise ValueError('Changed locked bank')
    tmp.replace(dest)
    report = dict(natural=natural,high=high+overlap,overlap=overlap,supplement=high,
                  extra_deals=attempted,unique=len(rows),sha=sha(dest))
    register(path/'points.json',report)
    atomic(ROOT/f'docs/ai/master-v4/r{number}-bank.json',report)
    return dest


if __name__=='__main__':
    with exclusive():
        folder = DATA/'bank-lab'
        if not (folder/'lab.json').exists():
            build('bank-lab')
        file = points(int(sys.argv[1]),folder)
        if sys.argv[1]=='1':
            spec = [dict(bank=str(file),hidden=True,samples=10,count=10000,
                         policy='res://scripts/ai/master_v3/pinned.gd')]
            rows = dispatch(DATA/'hidden-r9',folder,'tools/master/v3/audit.gd',spec,50,[file])
            assert all(r['same'] for r in rows) and len({r['tag'] for r in rows})==10000
            print('PASS 10000 hidden R9',flush=True)
