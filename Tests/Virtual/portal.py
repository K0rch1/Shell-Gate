import sys,os,unittest,subprocess,socket,tempfile,threading
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"Guest"))
import portal
class Portal(unittest.TestCase):
    def test_direct_denied(self):
        self.assertFalse(portal.safe_network(["lo","eth0"]))
        self.assertFalse(portal.safe_network(["wlan0"]))
        self.assertFalse(portal.safe_network([]))
        self.assertTrue(portal.safe_network(["lo"]))
    def test_closed(self):
        a,b=socket.socketpair()
        called=[]
        def deny(*args):
            called.append(True)
            raise OSError()
        with a,b:
            portal.serve(b,deny)
            self.assertEqual(a.recv(10),b'')
            self.assertEqual(called,[True])
    def test_forward(self):
        a,b=socket.socketpair()
        c,d=socket.socketpair()
        with a,b,c,d:
            worker=threading.Thread(target=portal.serve,args=(b,lambda:c),daemon=True)
            worker.start()
            for f in [a,d]: f.settimeout(2)
            a.sendall(b'alpha')
            self.assertEqual(d.recv(10),b'alpha')
            d.sendall(b'beta')
            self.assertEqual(a.recv(10),b'beta')
            d.close()
            self.assertEqual(a.recv(10),b'')
            worker.join(1)
            self.assertFalse(worker.is_alive())
if __name__=="__main__":unittest.main()
