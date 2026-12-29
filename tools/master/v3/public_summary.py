"""Report action frequencies and chip attribution using completed public hands only."""
from collections import defaultdict, Counter
import argparse
from pathlib import Path
import json

from report import read


def stats(rows, arm):
    by_type = defaultdict(Counter)
    payoffs = defaultdict(list)
    for r in rows:
        for net, trace in r["trace"][arm]:
            started = False
            for i, ev in enumerate(trace):
                actor,street,action,cost,facing,pot,stack,live,raised = ev
                focal = (actor==0) != r["table"]
                active_bets = sum(e[-1] for e in trace[:i] if e[1]==street)
                price = min(facing,stack)/max(1,pot+min(facing,stack))
                kind = ("unopened" if street=="preflop" and not active_bets else
                        "free" if not facing else "all" if facing>=stack else
                        "cheap" if price<=.2 else "mid" if price<.32 else "big")
                result = ("jam" if cost==stack and raised else "raise" if raised else
                          "fold" if action=="fold" else "call" if cost else "check")
                target = "policy" if focal else "rest"
                by_type[f"{target}/{street}/{kind}"][result]+=1
                if focal and not started and not r["table"]:
                    payoffs[kind+"/"+result].append(net/20)
                    started=True
    values = {name:[len(v),round(sum(v)/len(v),3),round(sum(v),3)]
              for name,v in sorted(payoffs.items())}
    return {"frequency":dict(sorted(by_type.items())), "first_action":values}


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    a=p.parse_args()
    records,_=read(a.folder)
    print(json.dumps({k:stats(records,k) for k in records[0]["trace"]},indent=2))
