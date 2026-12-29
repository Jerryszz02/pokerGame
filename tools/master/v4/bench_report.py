"""Replay checkpoints under the chosen concurrency and report end-to-end rates."""
import json
import os
from statistics import median
from bench import BENCH, COUNT, ORDERS, select
from queue_local import ROOT, DATA, exclusive, execute, atomic

DOC = ROOT/'docs/ai/master-v4'


def report():
    rows = json.loads((BENCH/'summary.json').read_text())
    config = json.loads((DATA/'workers.json').read_text())
    assert all(r['jobs']==COUNT and r['failure']==0 and
               all(r[k]['pressure']==1 for k in ('before','after')) for r in rows)
    dest = BENCH/'train-0-1'
    tests = [([os.environ['E'],'--headless','--path',ROOT,'--log-file',BENCH/f'resume-{i}.txt',
               '-s','tests/master_v4/bench_resume.gd','--',dest,str(i)],{},BENCH/f'resume-{i}.log')
             for i in range(COUNT)]
    restart = execute(tests,config['train'])
    stats = []
    for kind in ['match','train']:
        items = [r for r in rows if r['kind']==kind]
        assert len({r['digest'] for r in items})==1 and select(rows,kind)==config[kind]
        for w in sorted(ORDERS[0]):
            group = [r for r in items if r['width']==w]
            def mid(k):
                return median(r[k] for r in group)
            rate = mid('rate')
            if w==1:
                base = rate
            stats.append(dict(kind=kind, width=w, runs=len(group), median_rate=rate,
                          factor=rate/base, median_s=mid('wall'), median_cpu_s=mid('cpu'),
                          peak_mib=max(r['peak_rss_kib'] for r in group)/1024,
                          p95_ms=mid('p95_us')/1000 if kind=='match' else None,
                          last_over_first=group[-1]['rate']/group[0]['rate']))
            print(kind,w,len(group),*(round(x,3) for x in list(stats[-1].values())[3:] if x is not None))
    atomic(DOC/'benchmark.json',dict(plan=json.loads((BENCH/'plan.json').read_text()),
           config=config, restart=restart, stats=stats, trials=rows))


if __name__=='__main__':
    with exclusive():
        report()
