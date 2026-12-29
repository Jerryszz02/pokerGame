"""Supplemental four-seat cross-play. Cannot enter the promotion gate."""
import math
import json
import statistics as st
import sys
from collections import defaultdict
from acceptance import t_critical
from build import build
from queue_local import DATA, atomic, exclusive, sha
from shards import dispatch
from study import DOC, learned


def summarize(rows, jobs):
    styles = ['Rock','Balanced','CallingStation','LooseAggressive','TightAggressive']
    expected = {f"{job['split']}/4/50/{job['lineup']}/{styles[i%5]}/{i}"
                for job in jobs for i in range(job['count'])}
    groups = defaultdict(lambda:defaultdict(list))
    seen = set()
    for row in rows:
        label,n,bb,lineup,style,index = row['stream'].split('/')
        key = label[:-2]+'/'+lineup
        if row['stream'] in seen or n!='4' or bb!='50' or len(row['decks'])!=4:
            raise ValueError('Missing or repeated peer rotation')
        seen.add(row['stream'])
        values = row['gains']
        if set(values)!={'r9','hard','full0','full1','full2'}:
            raise ValueError('Changed arm')
        for arm,gains in values.items():
            if len(gains)!=4 or sum(gains)!=0 or len(row['trace'][arm])!=4:
                raise ValueError('Failed accounting')
        groups[key][label[-1]].append(values)
    if len(groups)!=6 or len(seen)!=360 or seen!=expected:
        raise ValueError('Wrong peer grid')
    # Two risk contrasts per lineup, three rounds and six lineups.
    critical = t_critical(29,.05/(2*3*6))
    output = {}
    for k,pair in groups.items():
        if set(pair)!={'a','b'} or any(len(x)!=30 for x in pair.values()):
            raise ValueError('Need two complete batches')
        def score(f, risk=True):
            samples = [[f(r) for r in pair[b]] for b in 'ab']
            means = list(map(st.mean,samples))
            se = math.sqrt(sum(st.variance(x)/len(x) for x in samples))/2
            m = st.mean(means)
            stats = dict(mean=m,batches=means,ci95=[m-1.96*se,m+1.96*se])
            if risk:
                stats.update(upper=m+critical*se,adverse=bool(se>0 and max(means)<0 and m+critical*se<0))
            return stats
        def hero(r):
            return st.mean(r[f'full{i}'][0] for i in range(3))
        output[k] = dict(full=score(hero),vs_r9=score(lambda r:hero(r)-r['r9'][0]),
                         vs_c4=score(lambda r:hero(r)-r['hard'][0],risk=False),
                         seat_means={arm:[st.mean(row[arm][s] for batch in pair.values() for row in batch)
                                     for s in range(4)] for arm in pair['a'][0]})
    return output


def study(number,lab):
    plan = json.loads((DATA/f'r{number}/screen.json').read_text())
    variants = {k:v for k,v in plan['jobs'][0]['arms'].items() if k.startswith('full')}
    jobs = []
    for i in range(3):
        init = 'guide' if number==1 else 'transfer'
        peer = learned(number,f'path-{init}-{i}')
        for lineup in ('controls','archive'):
            for batch in 'ab':
                jobs.append(dict(count=30,ms=-1,lineup=lineup,arms=dict(variants,peer=peer),
                            split=f'm4-dev-peer-r{number}-s{i}-{batch}'))
    path = DATA/f'r{number}/peers'
    rows = dispatch(path,lab,'tools/master/v4/peers.gd',jobs,3,[DOC/'peer-plan.md'])
    result = summarize(rows,jobs)
    sources = {k:sum(row['archive_sources'].get(k,0) for row in rows) for k in ['master_prior','master_pool']}
    atomic(DOC/f'r{number}-peers.json',dict(manifest=sha(path/'manifest.json'),cells=result,
                                           clocks=False,groups=len(rows),archive_sources=sources,promotion=False))
    print('peer diagnostics',number,len(rows),[round(x['full']['mean'],1) for x in result.values()],flush=True)


if __name__=='__main__':
    with exclusive():
        folder = DATA/sys.argv[1]
        if not (folder/'lab.json').is_file():
            build(sys.argv[1])
        for arg in sys.argv[2:]:
            study(int(arg),folder)
