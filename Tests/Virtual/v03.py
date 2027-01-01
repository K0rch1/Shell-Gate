"""Read-only V03 inspector tests. Only synthetic sparse images under mkdtemp."""
import binascii, fcntl, importlib.util, io, os, struct, tempfile, unittest
from pathlib import Path
from unittest.mock import patch

source = Path(__file__).resolve().parents[2]/'Scripts'/'room-v03.py'
if not source.is_file():
    raise SystemExit('FAIL missing read-only inspector')
spec=importlib.util.spec_from_file_location('v03',source)
probe=importlib.util.module_from_spec(spec)
spec.loader.exec_module(probe)

def put(b,offset,value,fmt='I'):
    struct.pack_into('<'+fmt,b,offset,value)

ROOT=262144*512+1024
class Checks(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name).resolve()
        self.home=self.root/'ShellGateVM'
        self.home.mkdir(mode=0o700)
        self.lock=self.home/'disk.lock'
        self.disk=self.home/'disk.raw'
        for f in (self.lock,self.disk):
            f.touch(mode=0o600)
        os.truncate(self.disk,10<<30)
        self.write_image()

    def write_image(self,old=False,code=0,flags=0,errors=0,replay=False,start=262144):
        last=(6291456 if old else 20971520)-1
        end=6289407 if old else 20969471
        table=bytearray(16384)
        table[:16]=bytes.fromhex('45b021b9f01dc341af444c6f280d3fae')
        put(table,32,start,'Q')
        put(table,40,end,'Q')
        header=bytearray(512)
        struct.pack_into('<8sII',header,0,b'EFI PART',65536,92)
        struct.pack_into('<QQQQ',header,24,1,last,2048,last-33)
        struct.pack_into('<QIII',header,72,2,128,128,binascii.crc32(table))
        put(header,16,binascii.crc32(header[:92]))
        sb=bytearray(1024)
        put(sb,4,(end-262144+1)//8)
        put(sb,12,123456)
        put(sb,24,2)
        struct.pack_into('<HHH',sb,56,0xef53,1|flags,1)
        put(sb,96,0x22c2|(4 if replay else 0))
        put(sb,100,0x46b)
        sb[0x175]=1
        put(sb,0x194,errors)
        sb[0x27b]=code
        if errors:put(sb,0x1cc,1798808500)
        sb[0x1e0:0x1e8]=b'PRIVATE!'
        put(sb,1020,probe.super_sum(sb[:1020]))
        with self.disk.open('r+b') as stream:
            for off,data in ((512,header),(1024,table),(ROOT,sb)):
                stream.seek(off)
                stream.write(data)

    def inspect(self):
        return probe.inspect(self.home)
    def denied(self):
        with self.assertRaises((OSError,ValueError,probe.Refusal)):
            self.inspect()
    def test_clean(self):
        for old in (True,False):
            self.write_image(old=old)
            st=self.disk.stat()
            with patch.object(os,'pread',wraps=os.pread) as reads,patch.object(os,'open',wraps=os.open) as opens:
                text=self.inspect()
            self.assertEqual([c.args[1:] for c in reads.call_args_list],[(512,512),(16384,1024),(1024,ROOT)])
            for c in opens.call_args_list:
                self.assertFalse(c.args[1] & (os.O_WRONLY|os.O_RDWR|os.O_TRUNC|os.O_CREAT))
            self.assertNotIn('PRIVATE',text)
            self.assertIn('ошибок 0',text)
            self.assertNotIn(str(self.root),text)
            self.assertEqual(self.disk.stat().st_mtime_ns,st.st_mtime_ns)
    def test_explicit_092(self):
        self.assertEqual(probe.selection([]),'ShellGateVM')
        self.assertEqual(probe.selection(['--092']),'ShellGateVM-092')
        for args in [['../other'],['--092','--092'],['--092','/tmp'],['--091']]:
            with self.assertRaises(probe.Refusal):
                probe.selection(args)
        self.home=self.home.rename(self.root/'ShellGateVM-092')
        self.assertIn('ошибок 0',self.inspect())
        self.home=self.home.rename(self.root/'ShellGateVM-other')
        self.denied()
    def test_errors(self):
        for n,label in [(2,'EIO'),(3,'ENOMEM'),(4,'EFSBADCRC'),(5,'EFSCORRUPTED'),(6,'ENOSPC'),(251,'неизвестно')]:
            self.write_image(code=n,errors=1,flags=2,replay=True)
            s=self.inspect()
            self.assertIn(label,s)
            self.assertIn('журнал требует восстановления',s)
            self.assertIn('UTC',s)
            self.assertNotIn('PRIVATE',s)
    def test_unclean_only(self):
        self.write_image(replay=True)
        self.assertIn('журнал требует восстановления',self.inspect())
        self.assertNotIn('EFSCORRUPTED',self.inspect())
    def test_bad_checksums(self):
        for offset in [512+17,1024+120,ROOT+79]:
            self.write_image()
            with self.disk.open('r+b') as f:
                f.seek(offset)
                f.write(b'X')
            self.denied()
    def test_bad_location(self):
        self.write_image(start=100)
        with patch.object(os,'pread',wraps=os.pread) as reads:
            self.denied()
        self.assertEqual(len(reads.call_args_list),2)
    def test_busy_and_open(self):
        with self.lock.open('rb') as f:
            fcntl.flock(f,fcntl.LOCK_EX)
            self.denied()
        with self.disk.open('rb'):
            self.denied()
    def test_linked_objects(self):
        for item in [self.disk,self.lock,self.home]:
            moved=self.root/'moved'
            item.rename(moved)
            item.symlink_to(moved)
            self.denied()
            item.unlink()
            moved.rename(item)
        os.link(self.disk,self.root/'other')
        self.denied()
    def test_absent_lock(self):
        self.lock.unlink()
        self.denied()
        self.assertFalse(self.lock.exists())
    def test_running(self):
        with patch.object(probe.subprocess,'check_output',return_value=b'/Applications/App/Contents/MacOS/ShellRoom\n'):
            self.denied()
    def test_short_or_wrong_file(self):
        os.truncate(self.disk,500)
        self.denied()
    def test_changed_while_open(self):
        orig=os.pread
        def change(fd,length,offset):
            b=orig(fd,length,offset)
            if offset==1024:
                self.disk.rename(self.root/'away')
                self.disk.touch(mode=0o600)
            return b
        with patch.object(os,'pread',side_effect=change):
            self.denied()

if __name__=='__main__':unittest.main()
