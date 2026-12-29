"""Crash drills are contained in a private scratch directory."""
import json
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

from learn import command, config, records
from queue_local import DATA, ROOT, atomic, exclusive, execute, sha
from shards import dispatch
from study import run_grid, off, ENTRY

BENCHMARK = 'bdede2cb04accf732e0d3ad15dc078d8d0ca3270'


def initial():
    return dict(r9=BENCHMARK,development=BENCHMARK,formal=None,history=[])


def pointers(path):
    if not path.exists():
        atomic(path,initial())
    state = json.loads(path.read_text())
    if state['r9']!=BENCHMARK:
        raise ValueError('Changed R9 pointer')
    return state


def crash(path):
    # Simulate exiting after the durable write but before atomic rename.
    child = os.fork()
    if child==0:
        os.replace = lambda *_: os._exit(71)
        atomic(path,dict(initial(),development='incomplete'))
        os._exit(1)
    _,result = os.waitpid(child,0)
    assert os.waitstatus_to_exitcode(result)==71 and pointers(path)==initial()


def drill(lab, temp):
    path = temp/'pointers.json'
    assert pointers(path)==initial()
    crash(path)
    atomic(path,initial())
    assert pointers(path)==initial()
    marker = DATA/'pointers.json'
    pointers(marker)
    before = sha(marker)
    cfg = config(1,274019,False)
    def run(name, levels):
        stem = temp/name
        spec = dict(steps=256,levels=levels,config=cfg)
        execute([command(lab,stem,spec)],1)
        return records(stem)
    full = run('full',[1,2,4])
    run('restart',[1,2])
    (temp/'restart.save').write_bytes(b'damaged checkpoint')
    resumed = run('restart',[1,2,4])
    assert [x['sha'] for x in full]==[x['sha'] for x in resumed]
    test = [lab/'Godot','--headless','--',str(temp/'state.bin')]
    execute([(test,dict(M3_ENTRY='tests/master_v4/restart.gd'),temp/'verify.log')],1)
    fixture = temp/'full-4.bin'
    arms = dict(search=off(True),candidate=dict(root=True,follow=True,search=True,
                file=str(fixture),sha=sha(fixture)))
    jobs = [dict(count=3,table=False,ms=-1,pool='legacy_medium',n=4,bb=50,
                 controls=['r9','hard'],split='m4-fault-play',arms=arms)]
    t = temp/'paired'
    original = run_grid(1,lab,t,jobs)
    (t/'0000-000000.jsonl').write_text('partial')
    replay = run_grid(1,lab,t,jobs)
    for row,again in zip(original,replay,strict=True):
        assert {k:len(v) for k,v in row.pop('us').items()}=={k:len(v) for k,v in again.pop('us').items()}
        assert row==again
    bank = DATA/'r1/points.jsonl'
    samples = [dict(bank=str(bank),arms=arms,count=25)]
    result = dispatch(temp/'prices',lab,ENTRY,samples,25,[bank])
    assert len(result)==25
    assert sha(marker)==before
    return dict(interrupted=True,backup=True,shard_replay=len(replay),champion_unchanged=True,
                checksums=[x['sha'] for x in full],fixture_decisions=len(result))


if __name__=='__main__':
    with exclusive(), TemporaryDirectory(dir=DATA) as directory:
        report = drill(DATA/sys.argv[1],Path(directory))
        atomic(ROOT/'docs/ai/master-v4/recovery.json',report)
        print(report)
