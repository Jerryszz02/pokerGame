"""Check old public traces against signed-off development summaries, read only."""
import json
import os
from pathlib import Path
import subprocess
import sys

from queue_local import DATA, ROOT, exclusive, atomic, sha
from shards import dispatch, runtime

sys.path.insert(0,str(ROOT/'tools/master/v3'))
from replay_grid import differences
from review_matches import PLAN, verify_schedule
from series import verify_groups
from synthesis import load

DOC = ROOT/'docs/ai/master-v4'


def revisions():
    def git(*cmd):
        return subprocess.check_output(['git', *cmd], cwd=ROOT, text=True).strip()

    lock = {}
    for name, commit, paths in [
            ('archive','e97362d',['scripts/ai/master','scripts/ai/hard','scripts/game','tests/fixtures/master']),
            ('m2','feb51ab',['scripts/ai/master_v2','tests/fixtures/master_v2']),
            ('r9','bdede2c',['scripts/ai/master_v3','tools/master/v3','tests/strength/table.gd'])]:
        if git('diff','--name-only',commit,'--',*paths):
            raise ValueError('Changed control '+name)
        lock[name] = dict(commit=git('rev-parse',commit),
                          files={f:sha(ROOT/f) for f in git('ls-files',*paths).splitlines()})
    return lock


def replay():
    lab = runtime(DATA/'fixed')
    plan = json.loads(PLAN.read_text())
    results = dict(baseline=revisions(),version=lab['version'],pack=lab['pack'],grids={})
    for mode in ['single','table','equal']:
        original = Path(os.environ['OLD'])/'more'/('final-review-'+mode)
        jobs = verify_schedule(original,plan,mode)
        manifest = json.loads((original/'manifest.json').read_text())
        if any(lab['sources'].get(k)!=v for k,v in manifest['sources'].items()):
            raise ValueError('M3 source drift')
        timed, source = load(original)
        expected = json.loads((ROOT/f'docs/ai/master-v3/review/{mode}.json').read_text())
        if source!=expected['source']:
            raise ValueError('Historical data mismatch')
        fixed = [dict(job,ms=-1,count=5,controls=job['controls']+['r2']) for job in jobs]
        folder = DATA/('replay-'+mode)
        rows = dispatch(folder, DATA/'fixed','tools/master/v3/paired_trace.gd',fixed,5)
        verify_groups(rows,fixed)
        changes = differences(timed,rows)
        if changes:
            raise ValueError(changes[:5])
        g = dict(groups=len(rows),records=sum(len(r['trace']['candidate'])*(len(r['scores'])-1)
                    for r in rows), differences=len(changes), source=source,manifest=sha(folder/'manifest.json'),
                 costs=[json.loads(p.read_text()) for p in sorted(folder.glob('cost-*.json'))])
        print(mode,g['groups'],g['records'],g['differences'],flush=True)
        results['grids'][mode] = g
    assert sum(g['groups'] for g in results['grids'].values())==860
    assert sum(g['records'] for g in results['grids'].values())==8720
    atomic(DOC/'replay.json',results)


if __name__=='__main__':
    with exclusive():
        replay()
