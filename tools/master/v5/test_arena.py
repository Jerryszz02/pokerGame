"""Exercise the development runners with disposable small-study play books."""
from pathlib import Path
import tempfile
from unittest.mock import patch
from development import dispatch, setup
from lab import DATA, queue, sha, atomic, DOC
from match_report import read
from diagnostics import score
from pilot import WORK


def fake(name,target):
    key = {"A":"1","B":"32","C":"128"}[name]
    folder = WORK/("play-"+key)
    return dict(folder=str(folder),sha=sha(folder/"play.json"))


def exercise(root):
    with patch("development.book",fake):
        shared = setup(["A","B","C"],0,["U","S","F","T","early","local","swap_reply"],
                       ["hard","r9","m4","master_v2"])
    test = dict(shared,n=4,bb=50,split="dry-match",ms=-1,table=False,count=1,batch=0,pool="master")
    def launch(label,job,entry="match",width=1):
        folder = root/label
        dispatch(folder,[job],width,entry,job["count"])
        return [v for _,v in read(folder)]
    rows = launch("match",test)
    if sum(rows[0]["fallback"].values()):
        raise ValueError("Unexpected fallback")
    extra = dict(test,arms=["A-F","S","r9","hard"],pool="legacy_hard",ms=900,table=True)
    launch("timed",extra)
    spec = dict(n=4,bb=50,split="dry-bank",books={"pilot":fake("B",0)},
                policy="pilot",reference=True,ms=-1,count=4,street="")
    bank = launch("bank",spec,"points")
    file = root/"bank/0000-0000000.jsonl"
    job = dict(test,bank=str(file),sha=sha(file),count=4,arms=["A-F"],hidden=True)
    points = launch("points",job,"points")
    job["books"].update(subject=fake("A",0),peer=fake("B",0))
    forecasts = launch("forecast",dict(job,worlds=4),"forecast")
    for ref in ("peer","legacy_hard","hard"):
        priced = launch(ref,dict(job,count=1,ref=ref,worlds=2,
             arms=["A-F","B-F","C-F","hard","r9","master_v2","S"]),"risk")
    opponent = root/"attack.bin"
    attack = dict(test,count=4,output=str(opponent),target="A-F",lineup=["challenger","medium","legacy_medium"])
    launch("fit",attack,"challenge")
    challenge = dict(attack,arms=["A-F","r9","hard"],pool="challenger",count=1,
                     adversary=dict(file=str(opponent),sha=sha(opponent)))
    launch("cross",challenge)
    print("PASS development runners including pricing, timing, calibration and counterplay",flush=True)


if __name__=="__main__":
    with queue(),tempfile.TemporaryDirectory(dir=DATA) as tmp:
        exercise(Path(tmp))
