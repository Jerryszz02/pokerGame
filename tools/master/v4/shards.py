"""Immutable local manifests and resumable whole-group jobs."""
import json
from pathlib import Path
import time
from queue_local import DATA, DEADLINE, atomic, execute, sha


def register(path, plan):
    encoded = json.loads(json.dumps(plan))
    if path.exists():
        if json.loads(path.read_text()) != encoded:
            raise ValueError(f'Changed manifest {path}')
    else:
        atomic(path, encoded)


def runtime(folder):
    lab = json.loads((folder/'lab.json').read_text())
    for key, name in [('binary','Godot'), ('pack','Godot.pck')]:
        if lab[key] != sha(folder/name):
            raise ValueError('Changed runtime '+name)
    return lab


def dispatch(folder, lab_dir, entry, jobs, chunk, inputs=(), lane='match'):
    lab = runtime(lab_dir)
    limits = json.loads((DATA/'workers.json').read_text())
    timed = any(job.get('ms',-1)>=0 for job in jobs) or lane=='timed'
    if timed and lab['fixed_only']:
        raise ValueError("Use the original evaluator with decision clocks")
    width = 1 if timed else min(limits['maximum'], limits[lane])
    plan = dict(jobs=jobs, entry=entry, chunk=chunk, pack=lab['pack'], binary=lab['binary'],
                inputs={str(p):sha(p) for p in inputs}, width=width, deadline=DEADLINE)
    register(folder/'manifest.json', plan)
    paths = {}
    for number, spec in enumerate(jobs):
        for begin in range(0,spec['count'],chunk):
            p = folder/f'{number:04}-{begin:06}.jsonl'
            paths[p] = dict(spec, begin=begin, end=min(spec['count'],begin+chunk))

    def complete(log, cpu, elapsed):
        target = log.with_suffix('.jsonl')
        tmp = log.with_suffix('.part')
        expected = paths[target]
        rows = [json.loads(line) for line in tmp.read_text().splitlines()]
        if len(rows) != expected['end'] - expected['begin'] or not all(rows):
            raise ValueError(f'Partial shard {tmp}')
        tmp.replace(target)
        atomic(log.with_suffix('.done'), dict(sha=sha(target), cpu=cpu, wall=elapsed))
        if (len(list(folder.glob('*.done'))) % 50)==0:
            print(folder.name,len(list(folder.glob('*.done'))),'/',len(paths),flush=True)

    def tasks():
        for p, job in paths.items():
            stamp = p.with_suffix('.done')
            if p.is_file() and stamp.is_file():
                try:
                    if json.loads(stamp.read_text()).get('sha') == sha(p):
                        continue
                except (ValueError, OSError):
                    pass
            stamp.unlink(missing_ok=True)
            cmd = [lab_dir/'Godot','--headless','--',json.dumps(job),p.with_suffix('.part')]
            yield cmd, dict(M3_ENTRY=entry), p.with_suffix('.log')

    for attempt in range(3):
        try:
            metrics = execute(tasks(),width,timeout=900,on_done=complete)
            if metrics['jobs']:
                atomic(folder/f'cost-{time.time_ns()}.json', metrics)
            break
        except (ValueError, TimeoutError, RuntimeError) as exc:
            print('queue retry',attempt+1,exc,flush=True)
            if time.time() >= DEADLINE or attempt==2 or 'free space' in str(exc):
                raise
            width = max(1,width//2)
            time.sleep(15 if 'pressure' in str(exc) else 1)
    if next(tasks(),None) is not None:
        raise ValueError('Shard validation failed')
    return [json.loads(line) for p in paths for line in p.read_text().splitlines()]
