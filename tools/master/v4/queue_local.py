"""One offline queue for the whole lab. No per-worker executors."""
import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import time

ROOT = Path(__file__).resolve().parents[3]
DATA = Path(os.environ["M4_DATA"]).resolve()
START = 1798567007
DEADLINE = START + 162*3600
END = START + 168*3600


def sha(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def atomic(path, obj):
    path.parent.mkdir(exist_ok=True, parents=True)
    tmp = path.with_suffix(path.suffix + '.tmp')
    with tmp.open('w') as f:
        json.dump(obj, f, sort_keys=True, allow_nan=False)
        f.write('\n')
        f.flush()
        os.fsync(f.fileno())
    tmp.replace(path)


@contextlib.contextmanager
def exclusive():
    DATA.mkdir(exist_ok=True, parents=True)
    shared = Path.home()/'.cache/pokergame'
    shared.mkdir(parents=True,exist_ok=True)
    with (shared/'m4.queue.lock').open('a') as machine, (DATA.parent/'m4.lock').open('a') as run:
        for lock in [machine,run]:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def system():
    values = subprocess.check_output(['sysctl', '-n', 'kern.memorystatus_vm_pressure_level',
                                       'vm.swapusage'], text=True).splitlines()
    return dict(pressure=int(values[0]), swap=values[1],
                thermal=subprocess.check_output(['pmset', '-g', 'therm'], text=True).strip())


def execute(work, width, timeout=600, deadline=DEADLINE, on_done=None, marker="PASS "):
    """Each item is (command, environment overrides, log file). CPU excludes ps."""
    assert 1 <= width <= 12
    before = system()
    started = time.monotonic()
    pending = iter(work)
    running = {}
    cpu = peak = count = 0
    sample = check = started
    try:
        while True:
            now = time.monotonic()
            if time.time() >= deadline or shutil.disk_usage(DATA).free < 5*1024**3:
                raise RuntimeError("Deadline or free space limit reached")
            if now >= check:
                status = system()
                if status['pressure'] != 1 or 'CPU_Speed_Limit = ' in status['thermal'] and 'CPU_Speed_Limit = 100' not in status['thermal']:
                    raise RuntimeError(f"Pause for machine pressure: {status}")
                check = now+5
            while len(running) < width:
                item = next(pending, None)
                if item is None:
                    break
                cmd, env, log = item
                log.parent.mkdir(parents=True, exist_ok=True)
                with log.open('wb') as f:
                    p = subprocess.Popen(cmd, env=dict(os.environ, **env), cwd=ROOT,
                                         stdout=f, stderr=subprocess.STDOUT)
                running[p.pid] = (p, time.monotonic(), log)
            if not running:
                break
            if now >= sample:
                rss = subprocess.run(['ps','-o','rss=','-p',','.join(map(str,running))],
                                     capture_output=True, text=True).stdout
                peak = max(peak, sum(map(int, rss.split())))
                sample = now + .16
            for pid, (p, t, log) in list(running.items()):
                done, status, usage = os.wait4(pid, os.WNOHANG)
                if done:
                    p.returncode = os.waitstatus_to_exitcode(status)
                    del running[pid]
                    seconds = usage.ru_utime + usage.ru_stime
                    cpu += seconds
                    result = log.read_text()
                    if p.returncode or 'ERROR:' in result or marker not in result:
                        raise RuntimeError(f'{log}: {result[-1600:]}')
                    if on_done:
                        on_done(log, seconds, time.monotonic()-t)
                    count += 1
                elif now - t > timeout:
                    raise TimeoutError(str(log))
            if running:
                time.sleep(.015)
    finally:
        for p, _, _ in running.values():
            p.kill()
            p.wait()
    return dict(jobs=count, wall=time.monotonic()-started, cpu=cpu, peak_rss_kib=peak,
                before=before, after=system())
