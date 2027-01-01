"""Train one independent challenger seat. Select on its own validation chips."""
from collections import defaultdict
from acceptance import critical_t
from math import sqrt
from statistics import mean, variance, NormalDist
from development import dispatch, setup, EVAL, STYLES, SOURCES
from train import pinned
from lab import queue, sha, atomic, DOC
from match_report import read

LINEUPS = {"duel":["challenger"],"fixed":["challenger","legacy_medium","legacy_hard"],
           "mixed":["challenger","medium","master"]}
TARGETS = ["A-F","r9","hard"]
REPLICATES = [170123,452831,680443]


def opponents(target):
    return setup(["A"],target,["F"],["r9","hard"])


def train(folder,common,width,roots):
    jobs = []
    for label,lineup in LINEUPS.items():
        for target in TARGETS:
            for seed in REPLICATES:
                out = folder/f"{label}-{target}-{seed}.bin"
                jobs.append(dict(common,n=len(lineup)+1,lineup=lineup,split=f"fit-{label}-{seed}",
                    target=target,count=roots,ms=-1,output=str(out)))
    dispatch(folder,jobs,width,"challenge",roots)
    arms = {}
    for j in jobs:
        path = folder/(j["output"].split("/")[-1])
        arms[path.stem] = dict(file=str(path),sha=sha(path))
    pinned(folder/"roster.json",arms)
    return arms


def tournaments(folder,common,roster,width,select):
    jobs = []
    for key,opponent in roster.items():
        label = key.split("-")[0]
        lineup = LINEUPS[label]
        name = key[len(label)+1:].rsplit("-",1)[0]
        for batch in range(1 if select else 2):
            j = dict(common,n=len(lineup)+1,bb=50,pool="challenger",lineup=lineup,
                     batch=batch,split=f"{folder.name}-{key}-{batch}",adversary=opponent,
                     table=False,count=30,ms=-1,key=key)
            if select:
                j["arms"] = [name]
            jobs.append(j)
    dispatch(folder,jobs,width)
    gains = defaultdict(list)
    for j,r in read(folder):
        for arm in j["arms"]:
            seat = 1 if select else 0
            gains[j["key"],arm,j["batch"]].append(mean(turn[seat] for turn in r["chips"][arm])*5)
    if select:
        winners = {}
        for label in LINEUPS:
            for target in TARGETS:
                keys = [k for k in roster if k.startswith(label+"-"+target+"-")]
                key = max(keys,key=lambda k:mean(gains[k,target,0]))
                winners[key] = roster[key]
        pinned(folder/"frozen.json",winners)
        return winners
    return gains


def styles(folder,common,width):
    jobs = [dict(common,n=4,bb=50,table=False,pool=pool,batch=b,count=100,ms=-1,
                 style=style,split=f"styles-{b}") for pool in SOURCES[:2] for style in STYLES for b in (0,1)]
    dispatch(folder,jobs,width)
    gains = defaultdict(list)
    for j,r in read(folder):
        for arm in j["arms"]:
            gains[j["pool"]+"-"+j["style"],arm,j["batch"]].append(r["scores"][arm])
    return gains


def audit(gains):
    keys = sorted({k for k,_,_ in gains})
    alpha = .05/(2*len(keys))
    z = NormalDist().inv_cdf(1-alpha)
    report = {}
    for key in keys:
        means = {a:mean(gains[key,a,0]+gains[key,a,1]) for a in TARGETS}
        checks = {}
        for ref in ("r9","absolute"):
            values = []
            for b in (0,1):
                data = gains[key,"A-F",b]
                if len(data)<30:
                    raise ValueError("Short adversarial sample")
                values.append(data if ref=="absolute" else [x-y for x,y in zip(data,gains[key,ref,b],strict=True)])
            batches = list(map(mean,values))
            se = sqrt(sum(variance(v)/len(v) for v in values))/2
            upper = mean(batches)+z*se if se else None
            df = min(map(len,values))-1
            robust = mean(batches)+critical_t(df,alpha)*se if se else None
            checks[ref] = dict(batches=batches,upper=upper,df=df,t_upper=robust,
                               t_veto=max(batches)<0 and robust is not None and robust<0,
                               veto=max(batches)<0 and upper is not None and upper<0)
        report[key] = dict(means=means,checks=checks)
    floors = {a:min(v["means"][a] for v in report.values()) for a in TARGETS}
    return dict(alpha=alpha,opponents=report,worst=floors,
                floor_pass=floors["A-F"]>=max(floors["r9"],floors["hard"]))


def main(target,width,roots):
    folder = EVAL/f"challenge-{target}"
    common = opponents(target)
    roster = train(folder/"training",common,width,roots)
    winners = tournaments(folder/"selection",common,roster,width,True)
    gains = tournaments(folder/"cross",common,winners,width,False)
    gains.update(styles(folder/"styles",common,width))
    atomic(DOC/"counterplay.json",audit(gains))


if __name__=="__main__":
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("--target",type=int,default=400000)
    ap.add_argument("--width",type=int,required=True)
    ap.add_argument("--roots",type=int,default=1200)
    args = ap.parse_args()
    with queue():
        main(args.target,args.width,args.roots)
