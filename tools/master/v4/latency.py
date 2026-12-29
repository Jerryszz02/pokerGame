"""Exclusive engineering measurements. No matches or strength estimates."""
from collections import Counter
import json
import math

from build import build
from queue_local import DATA, atomic, exclusive, sha
from report_dev import load
from shards import dispatch, runtime
from study import DOC, learned

ENTRY = 'tools/master/v4/latency.gd'
PROTOCOL = DOC/'latency-plan.md'


def run(folder, number, ms):
    root = DATA/f'r{number}'
    bank = root/'points.jsonl'
    if sha(bank)!=json.loads((DOC/f'r{number}-bank.json').read_text())['sha']:
        raise ValueError('Changed decision bank')
    arms = {f'full{i}':learned(number,f'external-prior-{i}') for i in range(3)}
    spec = dict(bank=str(bank),count=3000,arms=arms,ms=ms)
    dest = root/f'latency-{ms}'
    rows = dispatch(dest,folder,ENTRY,[spec],100,[PROTOCOL,bank],lane='timed')
    if len(rows)!=3000 or any(r['index']!=i or r['arm']!=f'full{i%3}'
                              or r['tag']!=f'm4-r{number}-natural/{10*i+2}' for i,r in enumerate(rows)):
        raise ValueError('Different timing sample')
    if ms<0:
        frozen = load(root/'loss')
        for r,ref in zip(rows,frozen[:3000],strict=True):
            expected = ref['picks'][r['arm']]
            if (r['tag']!=ref['tag'] or r['fallback'] or r['move']!=expected['move']
                    or r['final']!=expected['info']['final']):
                raise ValueError('Changed fixed decision '+r['tag'])
        return dict(identical=len(rows),manifest=sha(dest/'manifest.json'))
    times = sorted(r['us']/1000 for r in rows)
    p95,p99 = [times[math.ceil(len(times)*p)-1] for p in (.95,.99)]
    forced = sum(bool(r['fallback']) for r in rows)
    return dict(n=len(times),p95_ms=p95,p99_ms=p99,max_ms=max(times),late=sum(t>ms for t in times),
                reasons=dict(Counter(r['reason'] for r in rows)),forced=forced,illegal=0,
                passed=len(times)>=2000 and p95<=ms and p99<=ms*1.1 and forced/len(times)<=.005,
                manifest=sha(dest/'manifest.json'))


if __name__=='__main__':
    with exclusive():
        lab = DATA/'latency'
        if not (lab/'lab.json').exists():
            build(lab.name)
        info = runtime(lab)
        if info['fixed_only']:
            raise ValueError('Need original evaluator')
        for n in (1,2,3):
            report = dict(pack=info['pack'],protocol=sha(PROTOCOL),workers=1)
            for clock in (-1,1200,900):
                value = run(lab,n,clock)
                print(n,clock,value,flush=True)
                report[str(clock)] = value
            atomic(DOC/f'r{n}-latency.json',report)
