"""Verify the three development records, account for work and keep R9 on failure."""
import json
from statistics import mean
from learn import DOC, SEEDS
from queue_local import DATA, START, atomic, exclusive, sha
from report_dev import screen
from resilience import initial


def read(path):
    return json.loads(path.read_text())


def cost(files):
    rows = [read(p) for p in files]
    if not rows or any(r['jobs']<=0 for r in rows):
        raise ValueError('Missing queue metrics')
    return dict(cpu_s=sum(r['cpu'] for r in rows),wall_s=sum(r['wall'] for r in rows),
                peak_mib=max(r['peak_rss_kib'] for r in rows)/1024,
                jobs=sum(r['jobs'] for r in rows))


def summarize(n):
    p = DATA/f'r{n}'
    s = screen(n)
    if s['passed'] or s['promotion']:
        raise ValueError('Review requires the next full development gate')
    a = read(DOC/f'r{n}-artifacts.json')
    b = read(DOC/f'r{n}-package-test.json')
    c = read(DOC/f'r{n}-curves.json')
    peer = read(DOC/f'r{n}-peers.json')
    files = list(p.glob('*/cost-*.json'))
    if b['play']!=12 or c['plan']!=sha(p/'training/manifest.json'):
        raise ValueError('Missing package replay or training inventory')
    for kind in ('play','resume'):
        if a[kind]['inventory']!=sha(p/'frozen'/kind/'inventory.json'):
            raise ValueError('Stale package')
    final = {k:v[-1] for k,v in c['curves'].items()}
    if b['resume']!={k:v['iterations'] for k,v in final.items()}:
        raise ValueError('Missing training schedule')
    if peer['manifest']!=sha(p/'peers/manifest.json') or peer['groups']!=360:
        raise ValueError('Stale peer summary')
    for label in ('natural','high'):
        observed = s['bank'][label]
        losses = observed['loss']
        full = mean(losses[f'full{i}'][0] for i in range(3))
        observed['aggregate'] = {k:losses[k][0] for k in ('master_v2','r9','hard','search')}
        observed['aggregate']['full'] = full
    training = cost(list((p/'training').glob('level-*.cost')))
    if training['jobs']!=3*len(final):
        raise ValueError('Missing CPU block')
    clocks = read(DOC/f'r{n}-latency.json')
    if clocks['workers']!=1 or clocks['-1']['identical']!=3000:
        raise ValueError('Incomplete fixed-work verification')
    return dict(seeds=SEEDS[n],schedules=len(final),
                cpu_range=[min(r['cpu'] for r in final.values()),max(r['cpu'] for r in final.values())],
                effective_cpu_s=sum(r['cpu'] for r in final.values()),
                traversals=sum(r['iterations'] for r in final.values()),
                terminal_states=sum(r['terminals'] for r in final.values()),
                training=training,shard_costs=cost(files),
                hours_from_start_at_last_shard=(max(int(f.stem[5:]) for f in files)/1e9-START)/3600,
                paired_screen_elapsed_h=(int(next((p/'paired').glob('cost-*.json')).stem[5:])/1e9-START)/3600,
                peer_min={k:min(v[k]['mean'] for v in peer['cells'].values()) for k in ('full','vs_r9','vs_c4')},
                peer_flags=sum(v[k]['adverse'] for v in peer['cells'].values() for k in ('full','vs_r9')),
                decision_loss={k:s['bank'][k]['aggregate'] for k in ('natural','high')},
                stage2=s['stage2'],clock_checks={ms:clocks[ms]['passed'] for ms in ('900','1200')})


def review():
    if read(DATA/'pointers.json')!=initial():
        raise ValueError('Unexpected change to champion')
    if len({s for group in SEEDS.values() for s in group})!=9:
        raise ValueError('Seed reuse across generations')
    result = dict(pointers=initial(),stopped_after=2,formal_endpoints_run=0,rounds={})
    tags = set()
    for n in (1,2,3):
        bank = DATA/f'r{n}/points.jsonl'
        points = [json.loads(line)['tag'] for line in bank.read_text().splitlines()]
        if len(set(points))!=len(points) or tags.intersection(points):
            raise ValueError('Repeated decision bank')
        tags.update(points)
        result['rounds'][n] = summarize(n)
    atomic(DOC/'review.json',result)


if __name__=='__main__':
    with exclusive():
        review()
