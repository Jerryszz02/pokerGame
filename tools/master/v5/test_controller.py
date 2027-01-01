"""Fault injection against disposable offline packages and live Godot processes."""
import json
import index_io
from pathlib import Path
import tempfile
from unittest.mock import patch
import unittest
from controller import Pool, Run, DATA, sha
from lab import queue, DOC, atomic


class Recovery(unittest.TestCase):
    def test_atomicity(self):
        with tempfile.TemporaryDirectory(dir=DATA) as tmp, Pool(1) as p:
            def restore():
                return Run(p,tmp,"fault",batch=8,bits=18)
            a = restore()
            r = a.step(2,50)
            self.assertGreater(r["new"],0)
            self.assertGreater(min(r["ess"]),0)
            valid = a.version
            item = a.base(2,50,8)
            parts = a.parts(item)
            for broken in (parts[:-1],[[parts[0][0],"bad"]]+parts[1:]):
                with self.assertRaises(ValueError):
                    a.merge(item,broken)
            with self.assertRaises(ValueError):
                a.merge(dict(item,version="stale"),parts)
            # A torn cache and unsealed files must not advance the cursor.
            with patch("controller.atomic",side_effect=OSError(28,"no space")):
                with self.assertRaises(OSError):
                    a.merge(item,parts)
            (Path(tmp)/"index").write_bytes(b"torn")
            (Path(tmp)/"rows").write_bytes(b"torn")
            a = restore()
            self.assertEqual(valid,a.version)
            a.merge(item,list(reversed(parts))+parts[:1])
            twice = a.version
            b = restore()
            self.assertEqual(twice,b.version)
            self.assertEqual(b.roots,16)
            p.workers[0].process.kill()
            p.workers[0].process.wait()
            with self.assertRaises((RuntimeError,BrokenPipeError)):
                b.step(2,50)
            with Pool(1) as q:
                c = Run(q,tmp,"fault",batch=8,bits=18)
                self.assertEqual(twice,c.version)
                c.step(2,50)
                self.assertEqual(c.roots,24)
                (Path(tmp)/"0000001.bin").write_bytes(b"broken")
                with self.assertRaises(ValueError):
                    Run(q,tmp,"fault",batch=8,bits=18)

    def test_schedule(self):
        report = []
        for width,editor in [(1,False),(1,True),(8,False)]:
            with tempfile.TemporaryDirectory(dir=DATA) as tmp, Pool(width,editor) as p:
                a = Run(p,tmp,"sync",batch=16,bits=20)
                for i in range(2):
                    for n in range(2,7):
                        for bb in [50,100]:
                            a.step(n,bb)
                if a.buffered:
                    index_io.flush(a.folder,force=True)
                state = dict(version=a.version,rows=sha(a.folder/"rows"),
                             index=sha(a.folder/"index"),roots=a.roots)
                print(width,editor,state,flush=True)
                if report:
                    self.assertEqual(state,report[0]["state"])
                report.append(dict(width=width,editor=editor,state=state))
        atomic(DOC/"recovery.json",report)


if __name__ == "__main__":
    with queue():
        unittest.main(verbosity=2)
