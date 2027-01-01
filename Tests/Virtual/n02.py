"""Connection checks with synthetic inputs. Never use the network or a real key."""
import base64, json, os, runpy, tempfile, unittest
from pathlib import Path
from unittest.mock import patch

src=Path(__file__).resolve().parents[2]/'Scripts'/'room-n02.py'
if not src.exists():raise SystemExit('FAIL missing N02 helper')
m=runpy.run_path(str(src))

class Probe(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name).resolve()
        self.directory=self.root/'ShellGate'
        self.directory.mkdir(mode=0o700)
        self.key=self.directory/'device'
        self.key.touch(mode=0o600)
        self.key.write_text('TEST PRIVATE TEXT')
        key=base64.b64encode(b'\0\0\0\x0bssh-ed25519\0\0\0 '+bytes(32)).decode()
        self.p=dict(user='shellgate',port=22,address='8.8.8.8',hostKey='ssh-ed25519 '+key)
        self.file=self.directory/'profile-de.json'
        self.file.touch(mode=0o600)
        self.file.write_text(json.dumps(self.p))
    def test_categories(self):
        cases={'Permission denied (publickey).':'KEY_REJECTED','Host key verification failed.':'SERVER_KEY',
               'Connection refused':'REFUSED','No route to host':'NETWORK',
               'Connection timed out':'TIMEOUT','Connection reset by peer':'RESET',
               'Load key "private": invalid format':'KEY_FILE',
               'muxserver_listen: bind(): error':'LOCAL_SOCKET',
               'Authenticated to private':'LOCAL_SOCKET',
               'Other failure':'UNKNOWN'}
        for text,expected in cases.items():
            self.assertEqual(m['classify'](('private 192.0.2.4 '+text).encode(),False),expected)
        self.assertEqual(m['classify'](b'',True),'TIMEOUT')
    def test_settings(self):
        p,key=m['profile'](self.directory)
        with tempfile.TemporaryDirectory(dir=self.root) as t:
            a,c=m['commands'](p,key,Path(t))
            for flag in ['-N','-M','ClearAllForwardings=yes','NumberOfPasswordPrompts=0','IdentitiesOnly=yes',
                         'BatchMode=yes','PasswordAuthentication=no','IdentityAgent=none','StrictHostKeyChecking=yes',
                         'UpdateHostKeys=no','ConnectionAttempts=1','ControlPersist=no','HostKeyAlgorithms=ssh-ed25519']:
                self.assertIn(flag,a)
            self.assertIn('ProxyCommand=/usr/bin/false',c)
            self.assertIn('check',c)
            self.assertEqual(a[-1],p['address'])
            self.assertFalse(any(o in a for o in ['-W','-L','-R','-D']))
            self.assertNotIn('TEST PRIVATE TEXT',' '.join(a))
            self.assertEqual(self.key.read_text(),'TEST PRIVATE TEXT')
    def test_profile_options(self):
        for change in [dict(user='root'),dict(address='localhost'),dict(address='127.0.0.1'),
                       dict(address='-oProxyCommand=x'),dict(port=65536),dict(port=True),
                       dict(hostKey=self.p['hostKey']+'\nwrong'),dict(extra=42)]:
            self.file.write_text(json.dumps(dict(self.p,**change)))
            with self.assertRaises(ValueError):m['profile'](self.directory)
    def test_permissions(self):
        self.key.chmod(0o644)
        with self.assertRaises(ValueError):m['profile'](self.directory)
        self.key.rename(self.root/'moved')
        self.key.symlink_to(self.root/'moved')
        with self.assertRaises(ValueError):m['profile'](self.directory)
    def test_pin(self):
        self.file.rename(self.directory/'profile.json')
        self.assertEqual(m['profile'](self.directory)[0],self.p)
        self.file.symlink_to(self.directory/'profile.json')
        with self.assertRaises(ValueError):m['profile'](self.directory)
    def test_single_diagnostic(self):
        from unittest.mock import MagicMock
        proc=MagicMock()
        proc.poll.return_value=None
        proc.communicate.return_value=(None,b'Authenticated to private')
        proc.stdin=None
        with patch.object(m['subprocess'],'Popen',return_value=proc) as launch, \
             patch.object(m['subprocess'],'run',return_value=MagicMock(returncode=0)) as check, \
             patch.object(Path,'is_socket',return_value=True):
            code,stage,_=m['check_once'](self.p,self.key)
            self.assertEqual((code,stage),('OK','SSH_READY'))
            launch.assert_called_once()
            check.assert_called_once()
            proc.terminate.assert_called_once()
            self.assertFalse((Path(launch.call_args.args[0][5]).parent).exists())
    def test_denied(self):
        from unittest.mock import MagicMock
        proc=MagicMock()
        proc.poll.return_value=255
        proc.communicate.return_value=(None,b'Offering public key: X private-address TEST PRIVATE TEXT\nPermission denied (publickey).')
        with patch.object(m['subprocess'],'Popen',return_value=proc) as launch, \
             patch.object(m['subprocess'],'run') as check:
            code,stage,_=m['check_once'](self.p,self.key)
            self.assertEqual((code,stage),('KEY_REJECTED','AUTH'))
            launch.assert_called_once()
            check.assert_not_called()
            proc.terminate.assert_not_called()
    def test_progress(self):
        for msg,phase in [(b'', 'CONNECT'),(b'Connection established.', 'HANDSHAKE'),
                          (b'Remote protocol version 2.0', 'SERVER_KEY'),
                          (b'Offering public key:', 'AUTH'),(b'Authenticated to example','LOCAL_SOCKET')]:
            self.assertEqual(m['phase'](msg),phase)

if __name__=='__main__':unittest.main()
