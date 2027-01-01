"""Disposable tests. No production home, profile, VM or network."""
import contextlib,os,sys,fcntl,tempfile,unittest,shutil
from pathlib import Path
from unittest.mock import patch

source=Path(__file__).resolve().parents[2]/'wiki'/'AGENT-V02.md'
if not source.is_file():raise SystemExit("FAIL missing agent recovery guide")
body=source.read_text().split('```python\n',1)[1].split('\n```',1)[0]
ns={'__name__':'agent_test'}
exec(compile(body,'agent','exec'),ns)
run=ns['run']
class Trial(unittest.TestCase):
 def setUp(self):
  t=tempfile.TemporaryDirectory()
  self.addCleanup(t.cleanup)
  self.base=Path(t.name).resolve()
  self.a=self.base/'ShellGateVM'
  self.b=self.base/'ShellGateVM-Recovery-090'/'saved'
  self.p=self.base/'ShellGate'
  self.p.mkdir(mode=0o700)
  (self.p/'unrelated').write_text('control')
  self.a.mkdir(mode=0o700)
  self.populate(self.a)
  self.old=self.a.stat().st_ino
  self.inode=(self.a/'disk.raw').stat().st_ino
  self.addCleanup(self.validate)
 def populate(self,path):
  for s in ('boot.efi','disk.lock','keyring.secret','disk.raw'):
   (path/s).touch(mode=0o600)
  os.truncate(path/'disk.raw',10<<30)
 def validate(self):
  self.assertEqual((self.p/'unrelated').read_text(),'control')
  self.assertEqual(len(list(self.p.iterdir())),1)
 def invoke(self,m):
  return run(self.base,m)
 def refuse(self,m):
  with self.assertRaises((OSError,ValueError,RuntimeError)):self.invoke(m)
 def intact(self):
  self.assertEqual(self.a.stat().st_ino,self.old)
  self.assertEqual((self.a/'disk.raw').stat().st_ino,self.inode)
 def test_switch_and_restore(self):
  self.invoke('trial')
  self.assertFalse(any(self.a.iterdir()))
  self.assertEqual(self.b.stat().st_ino,self.old)
  self.populate(self.a)
  second=(self.a/'disk.raw').stat().st_ino
  self.refuse('trial')
  self.invoke('restore')
  self.intact()
  self.assertEqual((self.b/'disk.raw').stat().st_ino,second)
  self.refuse('restore')
  self.intact()
 def test_empty_rollback(self):
  self.invoke('trial')
  self.invoke('restore')
  self.intact()
 def test_busy(self):
  with open(self.a/'disk.lock','rb') as h:
   fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB)
   self.refuse('trial')
  self.intact()
 def test_open_disk(self):
  with open(self.a/'disk.raw','rb') as h:self.refuse('trial')
  self.intact()
 def test_other_program(self):
  with patch.dict(ns,{'idle':lambda:ns['require'](False,'busy')}):self.refuse('trial')
  self.intact()
 def test_space(self):
  from types import SimpleNamespace
  with patch('shutil.disk_usage',return_value=SimpleNamespace(free=1000000)):self.refuse('trial')
  self.intact()
 def test_conflict(self):
  self.b.parent.mkdir()
  self.refuse('trial')
  self.intact()
 def test_protect(self):
  (self.a/'extra').symlink_to(self.p)
  self.refuse('trial')
  self.intact()
 def test_symlink(self):
  self.a.rename(self.base/'other')
  self.a.symlink_to(self.base/'other')
  self.refuse('trial')
  self.intact()
 def test_swap_failure(self):
  def fail(*args):raise OSError()
  with patch.dict(ns,{'swap':fail}):self.refuse('trial')
  self.intact()
 def test_changed_receipt(self):
  self.invoke('trial')
  (self.b.parent/'receipt').write_text('changed')
  self.refuse('restore')
  self.assertEqual(self.b.stat().st_ino,self.old)
 def test_damaged(self):
  os.truncate(self.a/'disk.raw',123)
  self.refuse('trial')
  self.intact()
if __name__=='__main__':unittest.main()
