#!/usr/bin/python3
"""Guest-only loopback to host VSOCK. No TCP fallback or DNS lookups."""
import socket,socketserver,select,threading,os,time
def safe_network(interfaces):
    return set(interfaces)=={"lo"}

def dial(port=5755):
    if not safe_network(os.listdir('/sys/class/net')):raise OSError()
    s=socket.socket(socket.AF_VSOCK,socket.SOCK_STREAM)
    try:
        s.settimeout(8);s.connect((2,port));s.settimeout(20)
        return s
    except Exception:
        s.close()
        raise

def serve(client,new=dial):
    try:
        with client,new() as upstream:
            client.settimeout(20)
            while True:
                ready,_,_ = select.select([client,upstream],[],[],30)
                for f in ready:
                    data=f.recv(32768)
                    if not data:return
                    (client if f is upstream else upstream).sendall(data)
    except (OSError,ValueError):
        client.close()

slots=threading.BoundedSemaphore(32)
class Listener(socketserver.ThreadingTCPServer):
    allow_reuse_address=True
    daemon_threads=True
    request_queue_size=32
class Proxy(socketserver.BaseRequestHandler):
    def handle(self):
        if slots.acquire(False):
            try:serve(self.request)
            finally:slots.release()
if __name__=="__main__":
    with Listener(("127.0.0.1",8765),Proxy) as server:
        server.serve_forever()
