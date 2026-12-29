"""Paired fixed-work switch stress, clustered by whole table and seat rotations."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import statistics as st

from batch import run
from report import interval, read


def summarize(rows, arms, count):
    seen = set()
    by_phase = defaultdict(lambda: defaultdict(list))
    for r in rows:
        key = r["pool"], r["before"], r["after"], r["index"]
        if key in seen or set(r["scores"]) != set(arms):
            raise ValueError("Repeated or incomplete table")
        seen.add(key)
        for name, (start, stop) in {"before":(0,10), "first_three":(10,13), "later":(13,20)}.items():
            values = {}
            for arm in arms:
                pair = r["scores"][arm]
                if len(pair)!=2 or any(len(line)!=20 for line in pair):
                    raise ValueError("Incomplete matched history")
                values[arm] = [st.mean(line[start:stop]) for line in pair]
            for arm, (changed, steady) in values.items():
                for label in (r["before"]+"->"+r["after"],"all"):
                    measure = by_phase[label+"/"+name]
                    measure[arm+"-vs-C4"].append(changed-values["hard"][0])
                    if start>=10:
                        measure[arm+"-history"].append(changed-steady)
    expected = {(pool,before,after,i) for pool in ("legacy_medium","legacy_hard")
                for before,after in (("Rock","LooseAggressive"),("LooseAggressive","Rock"))
                for i in range(count)}
    if seen!=expected:
        raise ValueError("Missing table")
    return {k:{a:interval(v) for a,v in data.items()} for k,data in by_phase.items()}


def assess(folder, arms, count, deadline):
    controls = ["hard","master_v2","r2"]
    jobs = [dict(split=folder.name+"-"+before,pool=pool,before=before,after=after,
                 arms=arms,controls=controls,count=count)
            for pool in ("legacy_medium","legacy_hard")
            for before, after in (("Rock","LooseAggressive"),("LooseAggressive","Rock"))]
    run(folder,dict(entry="transitions",jobs=jobs),deadline,1)
    rows,seconds = read(folder)
    data = dict(seconds=seconds,clusters=len(rows),hands_per_arm_per_condition=80*len(rows),
                arms=arms,phases=summarize(rows,[*controls,*arms],count))
    (folder/"summary.json").write_text(json.dumps(data,indent=2)+"\n")
    print(data["phases"]["all/first_three"])


if __name__=="__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("--arms",type=json.loads,required=True)
    p.add_argument("--count",type=int,required=True)
    p.add_argument("--deadline",type=float,required=True)
    a=p.parse_args()
    assess(a.folder.resolve(),a.arms,a.count,a.deadline)
