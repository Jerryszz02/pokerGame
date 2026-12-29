"""Paired development summaries. Keep diagnostics separate from promotion."""
from collections import defaultdict
import json
import math
import statistics as st
import sys
from queue_local import DATA, ROOT, atomic, sha
from study import DOC, ENTRY, POOLS, verify_groups


def load(path):
    plan = json.loads((path/'manifest.json').read_text())
    rows = []
    for p in sorted(path.glob('*.jsonl')):
        if sha(p)!=json.loads(p.with_suffix('.done').read_text())['sha']:
            raise ValueError('Corrupt shard')
        rows.extend(json.loads(s) for s in p.read_text().splitlines())
    if len(rows)!=sum(j['count'] for j in plan['jobs']):
        raise ValueError('Incomplete experiment')
    if rows and 'scores' in rows[0]:
        verify_groups(rows,plan['jobs'])
    return rows


def ci(values):
    if len(values)<2:
        raise ValueError('Need multiple independent samples')
    m = st.mean(values)
    r = 1.96*st.stdev(values)/math.sqrt(len(values))
    return [k for k in (m,m-r,m+r)]


def paired(rows, f):
    strata = defaultdict(list)
    for row in rows:
        split,_,_,pool,_,_ = row['stream'].split('/')
        strata[split[-1],pool].append(f(row['scores']))
    def interval(keys):
        groups = [strata[key] for key in keys]
        if not groups or any(len(x)!=12 for x in groups):
            raise ValueError('Invalid stratum')
        m = st.mean(st.mean(x) for x in groups)
        r = 1.96*math.sqrt(sum(st.variance(x)/len(x) for x in groups))/len(groups)
        return [k for k in (m,m-r,m+r)]
    return dict(all=interval(strata),batches=[interval([(b,p) for p in POOLS]) for b in 'ab'],
                opponents={p:interval([(b,p) for b in 'ab']) for p in POOLS})


def summarize_match(rows):
    result = {}
    for prefix in ('full','pure','root','follow'):
        compare = 'prior' if prefix=='pure' else 'search'
        result[prefix] = paired(rows,lambda s:st.mean(s[prefix+str(i)] for i in range(3)))
        result[prefix+'_gain'] = paired(rows,lambda s:st.mean(s[prefix+str(i)] for i in range(3))-s[compare])
    for arm in ('prior','search','r9','hard'):
        result[arm] = paired(rows,lambda s:s[arm])
        result['vs_'+arm] = paired(rows,lambda s:st.mean(s['full'+str(i)] for i in range(3))-s[arm])
    if 'previous0' in rows[0]['scores']:
        result['vs_previous'] = paired(rows,lambda s:st.mean(s[f'full{i}']-s[f'previous{i}'] for i in range(3)))
    result['seeds'] = [paired(rows,lambda s:s['full'+str(i)]-s['search']) for i in range(3)]
    result['worst'] = {k:min(v['opponents'],key=lambda p:v['opponents'][p][0])
                       for k,v in result.items() if k in ['full','r9','hard']}
    return result


def diagnostic(rows, reference):
    losses = defaultdict(lambda:defaultdict(list))
    rates = defaultdict(lambda:defaultdict(list))
    exposed = []
    for row,ref in zip(rows,reference,strict=True):
        assert row['tag']==ref['tag']
        moves = [(a['action_type'],int(a['amount'])) for a in ref['moves']]
        prices = [st.mean(model['values'][model['best']]-model['values'][i] for model in ref['reference'])
                  for i in range(len(moves))]
        labels = [] if ref['stress'] else ['natural',ref['street']]
        if not ref['stress'] and ref['street']!='preflop':
            labels.append('postflop')
        if ref['high']:
            labels.append('high')
        picks = row['picks']
        for key in labels:
            for arm,idx in ref['actions'].items():
                losses[key][arm].append(prices[int(idx)])
            for arm,choice in picks.items():
                idx = moves.index(tuple(choice['move']))
                info = choice['info']
                # The registered grid contains every size in the abstract
                # menu. Match by the exact action and amount, never position.
                indices = [moves.index(tuple(a)) for a in info['menu']]
                assert indices[choice['slot']]==idx and len(indices)==len(info['final'])
                price = sum(prices[i]*p for i,p in zip(indices,info['final'],strict=True))
                losses[key][arm].append(price)
                losses[key][arm+'_realized'].append(prices[idx])
                if arm.startswith('full'):
                    disabled = picks['search']['info']
                    if info['menu']!=disabled['menu'] or info['prior']!=disabled['prior']:
                        raise ValueError('Different action menu or fixed prior')
                    measurements = dict(coverage=info['weight']>=.25,weight=info['weight'],
                        prior=info['source']=='prior',fine=info['source']=='fine',tv=info['tv'],
                        probability_changed=info['p']!=disabled['p'],
                        final_changed=info['final']!=disabled['final'],
                        changed=choice['move']!=picks['search']['move'],responses=info.get('replies',0),
                        learned=info.get('learned',0),ess=info['ess'],
                        final_tv=sum(abs(x-y) for x,y in zip(info['final'],disabled['final'],strict=True))/2)
                    for feature,x in measurements.items():
                        rates[key][feature].append(float(x))
        for arm,choice in picks.items():
            if not ref['high'] and choice['risk']:
                idx = moves.index(tuple(choice['move']))
                exposed.append([row['tag'],arm,choice['move'],prices[idx]])
    result = {}
    for key,d in losses.items():
        changes = [[a-b for a,b in zip(d['search'],d['full'+str(i)],strict=True)] for i in range(3)]
        result[key] = dict(count=len(d['search']),loss={k:ci(v) for k,v in d.items()},
            gain=ci([st.mean(x) for x in zip(*changes,strict=True)]),
            seed_gains=[ci(x) for x in changes],rates={k:st.mean(v) for k,v in rates[key].items()})
    return result,exposed


def screen(number):
    folder = DATA/f'r{number}'
    plan = json.loads((folder/'screen.json').read_text())
    if sha(DOC/f'r{number}-plan.md')!=plan['protocol'] or sha(folder/'reference.jsonl')!=plan['reference']['sha']:
        raise ValueError('Registration changed')
    def verified(name, jobs):
        path = folder/name
        manifest = json.loads((path/'manifest.json').read_text())
        if manifest['jobs']!=jobs or manifest['entry']!=ENTRY or manifest['pack']!=plan['pack']:
            raise ValueError('Wrong experiment '+name)
        if jobs[0].get('bank') and manifest['inputs']!={str(folder/'points.jsonl'):plan['reference']['bank']}:
            raise ValueError('Changed bank')
        rows = load(path)
        if any(sum(row.get('fallback',{}).values()) for row in rows):
            raise ValueError('Unexpected fallback')
        return rows
    if sha(folder/'points.jsonl')!=plan['reference']['bank']:
        raise ValueError('Point bank digest mismatch')
    rows = verified('paired',plan['jobs'])
    matches = summarize_match(rows)
    price = [json.loads(line) for line in (folder/'reference.jsonl').read_text().splitlines()]
    bank,risks = diagnostic(verified('loss',plan['points']),price)
    atomic(folder/'added-risk.json',risks)
    assert len(plan['hidden'])==3
    for i,job in enumerate(plan['hidden']):
        hidden = verified(f'privacy-{i}',[job])
        assert len(hidden)==10000 and {r['id'] for r in hidden}==set(range(10000))
        assert all(r['changed']==3 for r in hidden)
    aux = {}
    by_stream = {row['stream']:row for row in rows}
    repeats = 0
    for i,grid in enumerate(plan['controls']):
        more = verified(f'controls-{i}',grid)
        verify_groups(more,grid)
        if {row['stream'] for row in more}!=set(by_stream):
            raise ValueError('Different paired controls')
        for row in more:
            original = by_stream[row['stream']]
            for seed in range(3):
                key = f'external-original-{seed}-16'
                if key not in row['scores']:
                    continue
                arm = f'previous{seed}'
                if (any(row[k][key]!=original[k][arm] for k in ('scores','trace','fallback'))
                        or len(row['us'][key])!=len(original['us'][arm])):
                    raise ValueError('Original proposal replay mismatch')
                repeats += 1
            row['scores']['search'] = original['scores']['search']
        for k in grid[0]['arms']:
            aux[k] = paired(more,lambda s:s[k]-s['search'])
    for i in range(3):
        aux[f"{plan['primary']}-{i}-16"] = matches['seeds'][i]
    curves = {}
    for k in aux:
        name,_,level = k.rsplit('-',2)
        curves.setdefault(name,{})[level] = [
            st.mean(aux[f'{name}-{i}-{level}']['batches'][b][0] for i in range(3)) for b in range(2)]
    high_base = bank['high']['loss']['search'][0]
    high_gain = st.median(x[0] for x in bank['high']['seed_gains'])
    natural_gain = st.median(x[0] for x in bank['natural']['seed_gains'])
    coverage = bank['natural']['rates']['coverage']
    gates = dict(first_seeds=sum(x['batches'][0][0]>0 for x in matches['seeds'])>=2,
                 second_positive=matches['full_gain']['batches'][1][0]>0,
                 high=high_base>0 and high_gain>=0.10*high_base,
                 natural=natural_gain>=0,coverage=coverage>=.50,
                 both_streets=all(bank[k]['rates']['coverage']>=.25 for k in ['preflop','postflop']))
    result = dict(number=number,protocol=plan['protocol'],manifest=sha(folder/'screen.json'),
                  stage2=gates,passed=all(gates.values()),promotion=False,
                  risk=dict(actions=len(risks),points=len(set(x[0] for x in risks)),
                            digest=sha(folder/'added-risk.json')),privacy=3*len(hidden),
                  matches=matches,bank=bank,curves=curves,controls=aux,
                  high_relative=high_gain/high_base if high_base>0 else None)
    if number==3:
        if repeats!=3*len(rows):
            raise ValueError('Incomplete original proposal replay')
        result['original_replays'] = repeats
    atomic(DOC/f'r{number}-screen.json',result)
    print(json.dumps({k:result[k] for k in ['stage2','passed','risk','curves','high_relative']},indent=2))
    print('gain',matches['full_gain'],'seeds',[x['batches'] for x in matches['seeds']])
    print('coverage',coverage,'natural gain',natural_gain,'high gain',high_gain)
    return result


if __name__=='__main__':
    screen(int(sys.argv[1]))
