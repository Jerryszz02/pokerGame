"""Sum action-level changes in conditional EV, centered at the off policy."""
import json
import statistics as st
import sys
from collections import defaultdict
from queue_local import DATA, ROOT, atomic
from report_dev import load


def decompose(number):
    folder = DATA/f'r{number}'
    results = defaultdict(lambda:defaultdict(lambda:[0.,0.,0.,0]))
    counts = defaultdict(int)
    for row,line in zip(load(folder/'loss'),(folder/'reference.jsonl').open(),strict=True):
        ref = json.loads(line)
        assert row['tag']==ref['tag']
        moves = [(a['action_type'],int(a['amount'])) for a in ref['moves']]
        values = [st.mean(r['values'][index] for r in ref['reference']) for index in range(len(moves))]
        off = row['picks']['search']['info']
        ev = [values[moves.index(tuple(a))] for a in off['menu']]
        center = sum(x*p for x,p in zip(ev,off['final'],strict=True))
        for i in range(3):
            info = row['picks']['full'+str(i)]['info']
            assert info['menu']==off['menu']
            for k in ['natural' if not ref['stress'] else 'supplement','high' if ref['high'] else 'other']:
                group = k+('-searched' if info.get('worlds') else '-direct')
                counts[group] += 1
                for slot,x,p,q in zip(info['slots'],ev,info['final'],off['final'],strict=True):
                    item = results[group][slot]
                    item[0] += p
                    item[1] += q
                    item[2] += (p-q)*(x-center)
                    item[3] += 1
    d = {k:{s:dict(on=v[0]/counts[k],off=v[1]/counts[k],delta_bb=v[2]/counts[k],legal=v[3])
          for s,v in g.items()} for k,g in results.items()}
    for k in sorted(d):
        if k.startswith(('high','natural')):
            print(k,counts[k]//3,{s:round(v['delta_bb'],4) for s,v in d[k].items()})
    atomic(ROOT/f'docs/ai/master-v4/r{number}-attribution.json',dict(observations=counts,groups=d))


if __name__=='__main__':
    decompose(int(sys.argv[1]))
