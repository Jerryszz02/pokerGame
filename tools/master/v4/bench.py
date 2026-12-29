"""Fixed old policies and fixed traversal counts. Exclude warmup from selection."""
import hashlib
import json
from statistics import median
from queue_local import DATA, START, DEADLINE, END, atomic, exclusive, execute, sha

BASE = DATA/'base'
BENCH = DATA/'bench'
ORDERS = [[1, 6, 10, 4, 12, 8, 2], [8, 2, 12, 6, 1, 4, 10], [10, 4, 1, 8, 2, 12, 6],
          [6, 8], [8, 6]]
COUNT = 24


def trial(kind, width, rep):
    dest = BENCH/f'{kind}-{rep}-{width}'
    dest.mkdir(exist_ok=True, parents=True)
    result = dest/'result.json'
    if result.exists():
        return json.loads(result.read_text())
    tasks = []
    for i in range(COUNT):
        if kind == 'match':
            job = dict(split='m4-dev-speed',begin=i,end=i+1,pool='legacy_medium',
                       arms={'r9':dict(policy='pinned', samples=73)}, controls=['hard'])
            entry = 'paired_trace'
        else:
            stem = dest/str(i)
            for suffix in ('.save','-1.bin','-1.json'):
                (dest/f'{i}{suffix}').unlink(missing_ok=True)
            job = dict(stem=str(stem),seed=146501+i,external=False,toy=False,
                       centered=True,unit_us=0,levels=[1])
            entry = 'train'
        tasks.append(([BASE/'Godot','--headless','--',json.dumps(job),dest/f'{i}.jsonl'],
                      dict(M3_ENTRY=f'tools/master/v3/{entry}.gd'),dest/f'{i}.log'))
    metrics = execute(tasks, width)
    rows, lat = [], []
    for i in range(COUNT):
        row = json.loads((dest/f'{i}.jsonl').read_text())
        times = row.pop('us')
        if kind == 'match':
            assert int(row['stream'].split('/')[-1]) == i
            assert set(row['scores']) == {'r9', 'hard'} and all(len(x)==4 for x in row['trace'].values())
            row['counts'] = {k:len(x) for k,x in times.items()}
            for k,x in times.items():
                assert row['scores'][k] == sum(v[0] for v in row['trace'][k])*100/80
                lat.extend(x)
        else:
            assert row['seed'] == 146501+i and row['iterations'] == 512
            assert row['sha256'] == sha(dest/f'{i}-1.bin')
        rows.append(row)
    metrics.update(kind=kind, width=width, repeat=rep, failure=0,
                   p95_us=sorted(lat)[int(.95*len(lat))] if lat else None,
                   digest=hashlib.sha256(json.dumps(rows,sort_keys=True).encode()).hexdigest(),
                   rate=COUNT*(512 if kind=='train' else 1)/metrics['wall'])
    atomic(result,metrics)
    print(kind,rep,width,round(metrics['wall'],2),round(metrics['rate'],3),metrics['digest'][:12],flush=True)
    return metrics


def select(rows, kind):
    grouped = {n: [r['rate'] for r in rows if r['kind']==kind and r['width']==n] for n in ORDERS[0]}
    rates = {n:median(g) for n,g in grouped.items() if len(g)>=3}
    return min(n for n,r in rates.items() if r>=.95*max(rates.values()))


def main():
    lab = json.loads((BASE/'lab.json').read_text())
    assert sha(BASE/'Godot')==lab['binary'] and sha(BASE/'Godot.pck')==lab['pack'] and not lab['fixed_only']
    design = dict(start=START, deadline=DEADLINE, end=END, lab=lab['pack'], orders=ORDERS, count=COUNT)
    if (BENCH/'plan.json').exists():
        assert json.loads((BENCH/'plan.json').read_text())==design
    atomic(BENCH/'plan.json',design)
    rows = []
    for rep,order in enumerate(ORDERS):
        for step,width in enumerate(order):
            for kind in (['train','match'] if (rep+step)%2==0 else ['match','train']):
                row = trial(kind,width,rep)
                assert all(x['kind']!=kind or x['digest']==row['digest'] for x in rows)
                rows.append(row)
    for kind in ['match','train']:
        tested = set()
        while (width := select(rows,kind)) not in tested:
            tested.add(width)
            for rep in [5,6]:
                row = trial(kind,width,rep)
                assert all(x['kind']!=kind or x['digest']==row['digest'] for x in rows)
                rows.append(row)
    settings = {k:select(rows,k) for k in ('match','train')}
    atomic(DATA/'workers.json',dict(**settings, maximum=max(settings.values()), timed=1))
    atomic(BENCH/'summary.json',rows)
    print(settings)


if __name__=='__main__':
    with exclusive():
        main()
