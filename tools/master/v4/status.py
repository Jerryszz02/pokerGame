"""Read-only development status. Never scan or report sealed scores."""
import json
from datetime import datetime, timezone
import time
from queue_local import DATA, ROOT, START, DEADLINE, END


def read(path):
    return json.loads(path.read_text()) if path.exists() else None


def progress():
    now = time.time()
    result = dict(start=datetime.fromtimestamp(START,timezone.utc).isoformat(),
                  elapsed_hours=round((now-START)/3600,3),compute_left_hours=max(0,round((DEADLINE-now)/3600,3)),
                  delivery=datetime.fromtimestamp(END,timezone.utc).isoformat(),
                  workers=read(DATA/'workers.json'),pointers=read(DATA/'pointers.json'),rounds={})
    for i in [1,2,3]:
        path = DATA/f'r{i}'
        if not path.exists():
            continue
        train = path/'training'
        levels = {}
        for p in train.glob('*.json'):
            if p.name!='manifest.json':
                levels[p.stem] = read(p)[-1]['level']
        stages = {}
        for p in sorted(path.glob('*/manifest.json')):
            if p.parent.name=='training':
                continue
            plan = read(p)
            n = sum((j['count']+plan['chunk']-1)//plan['chunk'] for j in plan['jobs'])
            stages[p.parent.name] = [len(list(p.parent.glob('*.done'))),n]
        recorded = read(ROOT/f'docs/ai/master-v4/r{i}-screen.json')
        result['rounds'][i] = dict(shards=stages,levels=levels,reported=recorded is not None)
    return result


if __name__=='__main__':
    print(json.dumps(progress(),indent=2))
