"""Describe paired development failures per affected hand and per bank."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
from report import read, interval, policy_value
from statistics import mean


def describe(folder, arm, other):
    rows,_ = read(folder)
    buckets = defaultdict(list)
    cases = []
    for row in rows:
        action = row["moves"][row["actions"][arm]]["action_type"]
        delta = mean(policy_value(row,r,arm) - policy_value(row,r,other) for r in row["reference"])
        buckets[row["street"]+"/"+action].append(delta)
        cases.append((round(delta,2),row["tag"],action,row["moves"][row["actions"][other]]["action_type"]))
    return {"worst":sorted(cases)[:10],"best":sorted(cases,reverse=True)[:5],
            "streets":{k:dict(n=len(v),paired=interval(v),per_point=round(sum(v)/len(rows),5))
                       for k,v in sorted(buckets.items(),key=lambda item:sum(item[1]))}}


if __name__=="__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("arm")
    p.add_argument("other")
    args=p.parse_args()
    print(json.dumps(describe(args.folder,args.arm,args.other),indent=2))
