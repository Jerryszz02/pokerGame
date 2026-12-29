"""Local MCCFR calibration, fixed-size replay, CPU curves and integrity checks."""
import argparse
import json
from pathlib import Path
import time
from statistics import median
from build import build
from queue_local import DATA, ROOT, atomic, execute, exclusive, sha
from shards import register, runtime

DOC = ROOT/'docs/ai/master-v4'
SEEDS = {1:[721327,729401,752891],2:[818379,816917,858217],3:[945113,953179,961777]}
LEVELS = [1,4,16]
UNIT = 60
ENTRY = 'tools/master/v4/train.gd'


def config(number, seed, external, guide=False, parent=''):
    return dict(n=4,bb=50,version=number,seed=seed,external=external,guide=guide,parent=parent)


def command(lab, stem, spec):
    return ([lab/'Godot','--headless','--',json.dumps(dict(spec,stem=str(stem)))],
            dict(M3_ENTRY=ENTRY),stem.with_suffix('.log'))


def records(stem):
    rows = json.loads(stem.with_suffix('.json').read_text())
    for row in rows:
        if row['sha']!=sha(stem.parent/f"{stem.name}-{row['level']}.bin"):
            raise ValueError('Bad export '+str(stem))
    return rows


def calibrate(lab):
    verify = runtime(lab)
    dest = DATA/'recalibrate'
    orders = [[1,6,10,4,12,8,2],[8,2,12,6,1,4,10],[10,4,1,8,2,12,6]]
    register(dest/'plan.json',dict(pack=verify['pack'],orders=orders,steps=[512,8],streams=24))
    results = []
    for rep,order in enumerate(orders):
        for width in order:
            path = dest/f'{rep}-{width}'
            if not (path/'result.json').exists():
                work = []
                for i in range(24):
                    stem = path/str(i)
                    for ext in ['.save','.previous','.json']:
                        stem.with_suffix(ext).unlink(missing_ok=True)
                    # Adjacent pairs share no draws or tables. Alternate the
                    # two kinds so the queue sees both traversal costs.
                    spec = dict(config=config(1,134009+i,bool(i%2)),steps=8 if i%2 else 512,levels=[1])
                    work.append(command(lab,stem,spec))
                result = execute(work,width,timeout=120)
                rows = [records(path/str(i))[0] for i in range(24)]
                assert [r['iterations'] for r in rows]==[512,8]*12
                result.update(width=width,rate=12*520/result['wall'],repeat=rep,hashes=[r['sha'] for r in rows])
                atomic(path/'result.json',result)
            result = json.loads((path/'result.json').read_text())
            if results and result['hashes']!=results[0]['hashes']:
                raise ValueError('Recalibration failed deterministic replay')
            results.append(result)
            print('calibration',rep,width,round(result['rate'],2),flush=True)
    rates = {n:median(r['rate'] for r in results if r['width']==n) for n in orders[0]}
    width = min(n for n in rates if rates[n]>=.95*max(rates.values()))
    limits = json.loads((DATA/'workers.json').read_text())
    limits.update(train=width,maximum=max(limits['match'],width))
    atomic(DATA/'workers.json',limits)
    atomic(DOC/'calibration.json',dict(width=width,medians=rates,trials=results))
    print('train width',width,flush=True)


def sources(number):
    for i,seed in enumerate(SEEDS[number]):
        for external in [True,False]:
            method = 'external' if external else 'path'
            for mode in ['prior','guide'] if number==1 else ['prior','transfer']:
                prior = None
                if mode=='transfer':
                    prior = DATA/f'r{number-1}/training/{method}-prior-{i}-16.bin'
                cfg = config(number,seed,external,mode=='guide',sha(prior) if prior else '')
                if number==3:
                    cfg['balanced'] = True
                spec = dict(config=cfg,unit=UNIT,levels=LEVELS)
                if prior:
                    spec['prior'] = str(prior)
                yield f'{method}-{mode}-{i}',spec
        if number==3:
            cfg = config(number,seed,True)
            cfg['balanced'] = False
            yield f'external-original-{i}',dict(config=cfg,unit=UNIT,levels=LEVELS)


def train(number, lab):
    path = DATA/f'r{number}/training'
    limits = json.loads((DATA/'workers.json').read_text())
    plan = dict(unit=UNIT,levels=LEVELS,jobs=dict(sources(number)),pack=runtime(lab)['pack'],
                width=limits['train'])
    register(path/'manifest.json',plan)
    for level in LEVELS:
        for attempt in range(3):
            work = []
            for name,spec in plan['jobs'].items():
                stem = path/name
                if stem.with_suffix('.json').is_file() and records(stem)[-1]['level']>=level:
                    continue
                work.append(command(lab,stem,dict(spec,levels=[x for x in LEVELS if x<=level])))
            if not work:
                break
            def saved(log,cpu,wall):
                stem = log.with_suffix('')
                rows = records(stem)
                if rows[-1]['level']!=level:
                    raise ValueError('Missing training level')
                atomic(path/f'{stem.name}-{level}.cost',dict(cpu=cpu,wall=wall))
                print('trained',stem.name,level,rows[-1]['iterations'],round(cpu,2),flush=True)
            try:
                cost = execute(work,max(1,limits['train']//(2**attempt)),timeout=1800,on_done=saved)
                atomic(path/f'level-{level}.cost',cost)
                break
            except (RuntimeError,TimeoutError,ValueError) as exc:
                print('training error',exc,flush=True)
                if attempt==2:
                    raise
                time.sleep(2)
        results = {name:records(path/name) for name in plan['jobs']}
        if any(row['cpu']<UNIT*row['level'] or row['cpu']>UNIT*row['level']+5
               for curve in results.values() for row in curve):
            raise ValueError('Review unequal CPU costs')
        atomic(DOC/f'r{number}-curves.json',dict(curves=results,plan=sha(path/'manifest.json'),
               resume={k:sha((path/k).with_suffix('.save')) for k in results}))


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode',choices=['calibrate','train','smoke'])
    parser.add_argument('number',type=int,choices=[1,2,3])
    parser.add_argument('runtime')
    args = parser.parse_args()
    with exclusive():
        # Freeze training separately from the short calibration pack.
        name = args.runtime + ('-train' if args.mode=='train' else '')
        lab = DATA/name
        if not (lab/'lab.json').exists():
            build(name)
        if args.mode=='calibrate':
            calibrate(lab)
        elif args.mode=='smoke':
            jobs = [command(lab,lab/f'smoke-{i}',dict(config=cfg,levels=[1],steps=64))
                    for i,cfg in enumerate([config(1,333,False),config(1,341,True),config(1,345,False,True)])]
            print(execute(jobs,3,timeout=100))
        else:
            if args.number==1 and not (DOC/'recovery.json').exists():
                from tempfile import TemporaryDirectory
                from resilience import drill
                with TemporaryDirectory(dir=DATA) as directory:
                    qa = drill(lab,Path(directory))
                    atomic(DOC/'recovery.json',qa)
                    print('PASS crash drills',qa,flush=True)
            train(args.number,lab)
