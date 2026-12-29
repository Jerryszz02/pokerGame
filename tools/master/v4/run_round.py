"""Resume one registered development round without reusing scores for selection."""
import argparse
import json
import time
from queue_local import DATA, DEADLINE, exclusive
from build import build
from freeze import freeze
from learn import DOC, train
from points import points
from reference import reference
from report_dev import screen
from study import study


def run(number, name, method, wait):
    if not (DOC/f'r{number}-plan.md').is_file():
        raise ValueError('Register the next hypothesis before training')
    if number>1 and not (DOC/f'r{number-1}-screen.json').exists():
        raise ValueError('Missing previous screen')
    if wait:
        while time.time()<DEADLINE:
            if 'Traceback' in (DATA/f'train{number}.log').read_text():
                raise RuntimeError('Training failed')
            if (DATA/f'r{number}/training/level-16.cost').exists():
                time.sleep(3)
                break
            time.sleep(10)
    with exclusive():
        lab = DATA/name
        if not (lab/'lab.json').exists():
            build(name)
        root = DATA/f'r{number}'
        if not (root/'points.json').exists():
            points(number,DATA/'bank-lab')
        if not (root/'reference.jsonl').exists():
            reference(number)
        if not (root/'training/level-16.cost').exists() or not (DOC/f'r{number}-curves.json').exists():
            train(number,lab)
        print(freeze(number,lab),flush=True)
        study(number,lab,method)
        screen(number)


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('number',type=int,choices=[1,2,3])
    parser.add_argument('runtime')
    parser.add_argument('--method',choices=['external-prior'],default='external-prior')
    parser.add_argument('--wait-for-training',action='store_true')
    args = parser.parse_args()
    run(args.number,args.runtime,args.method,args.wait_for_training)
