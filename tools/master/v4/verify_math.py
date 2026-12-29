"""Run exact comparisons and real rules tests without overlapping the queue."""
import json
import os
import sys
from queue_local import DATA, ROOT, execute, exclusive, atomic

if __name__=='__main__':
    balanced = "--balanced" in sys.argv
    with exclusive():
        tasks = []
        for case in ['master_v4/math','master_v3/settlement']:
            name = case.split('/')[1]
            tasks.append(([os.environ['E'],'--headless','--path',ROOT,'--quit-after','5',
                           '-s',f'tests/{case}.gd'],{},DATA/(name+'.log')))
        if balanced:
            tasks[0][0].extend(['--','--balanced'])
        execute(tasks[:1],1)
        execute(tasks[1:],1,marker="Max error BB 0.0")
        result = json.loads(next(line for line in (DATA/'math.log').read_text().splitlines() if line.startswith('{')))
        result['settlement'] = (DATA/'settlement.log').read_text().strip().splitlines()[2:]
        atomic(ROOT/'docs/ai/master-v4'/('math-balanced.json' if balanced else 'math.json'),result)
        print(result)
