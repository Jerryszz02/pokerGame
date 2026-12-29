"""Compact replay settings and paired uncertainty for completed development grids."""
import argparse
import json
from pathlib import Path
from batch import digest
from synthesis import load
from report import read


def describe(root, number):
    folder, bank = root/f"r{number}", root/f"meas{number}"
    _, source = load(folder)
    rows, cost = read(bank)
    play = json.loads((folder/"summary.json").read_text())
    measured = json.loads((bank/"summary.json").read_text())
    if set(play["arm_settings"])!=set(measured["arms"]) or cost!=measured["seconds"]:
        raise ValueError("Mismatched diagnostics")
    locked = json.loads((folder/"manifest.json").read_text())
    jobs = locked["spec"]["jobs"]
    one = [j for j in jobs if not j["table"]]
    table = [j for j in jobs if j["table"]]
    sizes = sorted({(j["n"],j["bb"]) for j in one})
    base = next((k for k in play["single"]["arms"]["hard"]["delta"] if k!="r2"),"r2")
    entry = dict(round=number,settings=play["arm_settings"],play=source,base=base,ms=play["ms"],
                 sizes=sizes,
                 measure=dict(seconds=cost,points=len(rows),manifest=digest(bank/"manifest.json")),
                 single_pools=list(dict.fromkeys(j["pool"] for j in one)),
                 per_batch_per_cell=[one[0]["count"], table[0]["count"]],
                 chunk=locked["chunk"],arms={})
    for arm, config in play["arm_settings"].items():
        if config != {"policy":"development",**measured["arms"][arm]}:
            raise ValueError(f"Changed arm {arm}")
        item = entry["arms"][arm] = {}
        for key in ("single","table"):
            d = play[key]["arms"][arm]
            item[key] = dict(hands=play[key]["hands"],ms=d["ms"],decisions=d["decisions"],
                             paired={k:dict(overall=v["overall"],batches=v["batches"]) for k,v in d["delta"].items()})
        item["loss"] = {k:measured[k][arm]["pooled"] for k in ("high","natural","stress")}
        item["new_high"] = dict(n=measured["new"][arm]["n"],
                               loss=(measured["new"][arm]["audit"] or {}).get("pooled"))
        item["worst"] = measured["high"][arm]["worst"]
    return entry


if __name__=="__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=Path)
    p.add_argument("output",type=Path)
    p.add_argument("versions",type=int,nargs="+")
    a=p.parse_args()
    with a.output.open("w") as out:
        for number in a.versions:
            out.write(json.dumps(describe(a.root,number),separators=(",",":"))+"\n")
