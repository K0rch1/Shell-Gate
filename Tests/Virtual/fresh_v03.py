"""Separate temporary 0.9.0/0.9.1 folders, no data from the real Mac."""
import fcntl
import importlib.util
import os
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch

base=Path(__file__).resolve().parent
script=base.parents[1]/'Scripts'/'room-new-v03.py'
if not script.exists():
    raise SystemExit('FAIL missing safe transition after EFSBADCRC')
spec=importlib.util.spec_from_file_location('move03',script)
move=importlib.util.module_from_spec(spec)
spec.loader.exec_module(move)
factory=runpy.run_path(str(base/'v03.py'))['Checks']


class Fresh(unittest.TestCase):
    def setUp(self):
        self.fx=factory()
        self.fx.setUp()
        self.addCleanup(self.fx.doCleanups)
        self.fx.write_image(code=4,errors=1,flags=2,replay=True)
        self.root=self.fx.root
        self.active=self.fx.home
        self.old=self.root/'ShellGateVM-Recovery-090'
        self.spare=self.old/'saved'
        self.new=self.root/'ShellGateVM-Recovery-091'
        self.orig=self.new/'saved'
        self.old.mkdir(mode=0o700)
        self.spare.mkdir(mode=0o700)
        self.profile=self.root/'ShellGate'
        self.profile.mkdir(mode=0o700)
        (self.profile/'sentinel').write_text('UNCHANGED')
        for f in [self.active,self.spare]:
            for name in ('boot.efi','disk.lock','keyring.secret','disk.raw'):
                if not (f/name).exists():(f/name).touch(mode=0o600)
            (f/'keyring.secret').write_bytes(os.urandom(32))
        os.truncate(self.spare/'disk.raw',10<<30)
        self.receipt=self.old/'receipt'
        self.receipt.touch(mode=0o600)
        self.receipt.write_text('%s %s'%(self.active.stat().st_ino,self.spare.stat().st_ino))
        self.data=self.signature(self.active)
        self.trial=self.signature(self.spare)
        self.free=patch.object(move,'free_bytes',return_value=16_000_000_000)
        self.free.start()
        self.addCleanup(self.free.stop)
    def signature(self,p):
        return (p.stat().st_ino, sorted((f.name,f.stat().st_ino,f.stat().st_size,f.stat().st_mtime_ns)
                                        for f in p.iterdir()))
    def verify(self,where):
        self.assertEqual(self.data,self.signature(where))
        self.assertEqual(self.trial,self.signature(self.spare))
        self.assertEqual((self.profile/'sentinel').read_text(),'UNCHANGED')
    def step(self,mode):
        return move.transition(self.root,mode)
    def refuse(self,mode='prepare'):
        with self.assertRaises((move.Refusal,OSError,ValueError)):
            self.step(mode)
    def test_success(self):
        before=self.signature(self.root)
        self.assertIn('EFSBADCRC',self.step('check'))
        self.assertEqual(self.signature(self.root),before)
        self.verify(self.active)
        self.step('prepare')
        self.verify(self.orig)
        self.assertEqual({x.name for x in self.active.iterdir()},{'disk.lock'})
        self.assertIn('новая',self.step('status'))
        self.refuse()
        self.refuse('check')
        self.verify(self.orig)
        (self.active/'disk.raw').touch(mode=0o600)
        self.fx.write_image()
        os.truncate(self.active/'disk.raw',10<<30)
        (self.active/'keyring.secret').touch(mode=0o600)
        self.assertIn('новая',self.step('status'))
        other=self.signature(self.active)
        self.step('restore-layout')
        self.verify(self.active)
        self.assertEqual(other,self.signature(self.orig))
        self.refuse('restore-layout')
        self.refuse()
    def test_empty_rollback(self):
        self.step('prepare')
        self.step('restore-layout')
        self.verify(self.active)
    def test_bad_receipts(self):
        stamp=self.receipt.read_bytes()
        for bad in (b'0 0',stamp+b'x',b' '.join(stamp.split()[::-1])):
            self.receipt.write_bytes(bad)
            self.refuse()
        self.receipt.write_bytes(stamp)
        self.step('prepare')
        (self.new/'receipt').write_text('bad')
        self.refuse('restore-layout')
        self.verify(self.orig)
    def test_missing_or_changed(self):
        self.receipt.unlink()
        self.refuse()
        self.verify(self.active)
    def test_wrong_error(self):
        for c,n in [(0,0),(6,1),(5,1)]:
            self.fx.write_image(code=c,errors=n)
            self.refuse()
            self.assertFalse(self.new.exists())
    def test_space(self):
        with patch.object(move,'free_bytes',return_value=2_000_000_000):
            self.refuse()
        self.verify(self.active)
        self.assertFalse(self.new.exists())
    def test_locked_or_open(self):
        for which in (self.active,self.spare):
            with (which/'disk.lock').open('rb') as lock:
                fcntl.flock(lock,fcntl.LOCK_EX)
                self.refuse()
            with (which/'disk.raw').open('rb'):
                self.refuse()
        self.verify(self.active)
    def test_running(self):
        with patch.object(move,'idle',side_effect=move.Refusal('running')):
            self.refuse()
        self.verify(self.active)
    def test_links(self):
        for p in [self.active,self.spare,self.old,self.receipt,self.active/'disk.raw',self.spare/'disk.lock']:
            holder=self.root/'moved'
            p.rename(holder)
            p.symlink_to(holder)
            self.refuse()
            p.unlink()
            holder.rename(p)
        self.new.symlink_to(self.root/'missing')
        self.refuse()
        self.verify(self.active)
    def test_swap_failure(self):
        with patch.object(move,'swap',side_effect=OSError()):
            self.refuse()
        self.verify(self.active)
        self.refuse('restore-layout')
        self.refuse()
    def test_tamper(self):
        self.step('prepare')
        saved=self.orig/'disk.raw'
        saved.rename(self.orig/'hold')
        saved.touch(mode=0o600)
        os.truncate(saved,10<<30)
        self.refuse('restore-layout')
    def test_unexpected_data(self):
        (self.active/'other').touch()
        self.refuse()
        self.assertFalse(self.new.exists())


if __name__=='__main__':
    unittest.main()
