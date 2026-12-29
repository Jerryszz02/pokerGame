"""Registered four-seat MCCFR diagnostics. No formal opponent source is accepted."""
import argparse
import json
from pathlib import Path
import sys
from queue_local import DATA, ROOT, atomic, exclusive, sha
from shards import dispatch, register, runtime

sys.path.append(str(ROOT/'tools/master/v3'))
from series import verify_groups

POOLS = ['legacy_medium','legacy_hard','medium','master']
ENTRY = 'tools/master/v4/evaluate.gd'
DOC = ROOT/'docs/ai/master-v4'


def off(search):
    return dict(search=search,root=False,follow=False)


def learned(number, stem, level=16, search=True, root=True, follow=True):
    path = DATA/f'r{number}/training/{stem}-{level}.bin'
    curve = json.loads((DOC/f'r{number}-curves.json').read_text())['curves'][stem]
    digest = next(row['sha'] for row in curve if row['level']==level)
    if sha(path)!=digest:
        raise ValueError('Changed policy '+str(path))
    return dict(file=str(path),sha=digest,search=search,root=root,follow=follow)


def arms(number, method):
    variants = dict(prior=off(False),search=off(True))
    for i in range(3):
        stem = f'{method}-{i}'
        variants['full'+str(i)] = learned(number,stem)
        variants['pure'+str(i)] = learned(number,stem,search=False,follow=False)
        variants['root'+str(i)] = learned(number,stem,follow=False)
        variants['follow'+str(i)] = learned(number,stem,root=False)
        if number==2:
            variants[f'previous{i}'] = dict(learned(number,stem),reader=1)
        if number==3:
            variants[f'previous{i}'] = learned(number,f'external-original-{i}')
    return variants


def design(number, variants, controls, split='screen'):
    return [dict(n=4,bb=50,table=False,ms=-1,pool=pool,arms=variants,controls=controls,
                 split=f'm4-r{number}-{split}-{label}',count=12)
            for label in ['a','b'] for pool in POOLS]


def run_grid(number, lab, dest, jobs):
    rows = dispatch(dest,lab,ENTRY,jobs,3)
    verify_groups(rows,jobs)
    if any(sum(row['fallback'].values()) for row in rows):
        raise ValueError('Fallback in fixed-work grid')
    return rows


def study(number, lab, method):
    if method!='external-prior':
        raise ValueError('The registered primary is the fresh external sampler')
    folder = DATA/f'r{number}'
    bank = folder/'points.jsonl'
    ref = folder/'reference.jsonl'
    anchor = json.loads((DOC/f'r{number}-reference.json').read_text())
    if sha(bank)!=anchor['bank'] or sha(ref)!=anchor['sha']:
        raise ValueError('Changed independent bank')
    variants = arms(number,method)
    jobs = design(number,variants,['r9','hard'])
    evals = [dict(arms=variants,bank=str(bank),count=anchor['count'])]
    review = [dict(arms={'candidate':variants[f'full{i}']},bank=str(bank),count=10000,hidden=True) for i in range(3)]
    controls = {}
    for alg in ['external','path']:
        for init in (['prior','guide'] if number==1 else ['prior','transfer']):
            for seed in range(3):
                for level in [1,4,16]:
                    stem = f'{alg}-{init}-{seed}'
                    if level==16 and f'{alg}-{init}'==method:
                        continue
                    controls[f'{stem}-{level}'] = learned(number,stem,level)
    if number==3:
        for i in range(3):
            for level in [1,4,16]:
                controls[f'external-original-{i}-{level}'] = learned(number,f'external-original-{i}',level)
    # Run auxiliary curves as separate jobs, on exactly the registered
    # streams. Group comparisons always use the same fixed opponents.
    extra = []
    for start in range(0,len(controls),9):
        keys = list(controls)[start:start+9]
        extra.append(design(number,{k:controls[k] for k in keys},[]))
    register(folder/'screen.json',dict(pack=runtime(lab)['pack'],primary=method,jobs=jobs,
              points=evals,hidden=review,controls=extra,reference=anchor,
              protocol=sha(DOC/f'r{number}-plan.md')))
    for i,job in enumerate(review):
        privacy = dispatch(folder/f'privacy-{i}',lab,ENTRY,[job],40,[bank])
        assert len({p['id'] for p in privacy})==10000 and all(p['changed']==3 for p in privacy)
        print('PASS 10000 privacy',i,flush=True)
    run_grid(number,lab,folder/'paired',jobs)
    rows = dispatch(folder/'loss',lab,ENTRY,evals,20,[bank])
    if len(set(r['tag'] for r in rows))!=anchor['count']:
        raise ValueError('Missing points')
    for i,grid in enumerate(extra):
        run_grid(number,lab,folder/f'controls-{i}',grid)
    print('PASS registered screen',flush=True)


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('number',type=int,choices=[1,2,3])
    parser.add_argument('runtime')
    parser.add_argument('--method',choices=['external-prior'],default='external-prior')
    args = parser.parse_args()
    with exclusive():
        study(args.number,DATA/args.runtime,args.method)
