import os,socket,subprocess,sys,time

def mark(name,ok):
    print(('PASS' if ok else 'FAIL')+' '+name+'!',flush=True)
    if not ok: raise SystemExit(2)

def offline():
    mark("NOSIDE", set(os.listdir('/sys/class/net'))=={'lo'})
    for name,family,kind,addr in [
        ('TCP',socket.AF_INET,socket.SOCK_STREAM,('192.0.2.1',443)),
        ('UDP',socket.AF_INET,socket.SOCK_DGRAM,('192.0.2.1',53)),
        ('IPv6',socket.AF_INET6,socket.SOCK_STREAM,('2001:db8::1',443))]:
        with socket.socket(family,kind) as s:
            s.settimeout(2)
            mark(name,s.connect_ex(addr) in (101,113,99))
    code='import socket;assert socket.socket().connect_ex(("192.0.2.2",443))==101'
    mark("CHILD",subprocess.run([sys.executable,'-I','-c',code]).returncode==0)

if __name__=='__main__':
    mark('BOOT',True)
    offline()
    with socket.socket(socket.AF_VSOCK,socket.SOCK_STREAM) as s:
        s.settimeout(4)
        s.connect((2,5756))
        token=s.recv(36,socket.MSG_WAITALL)
        assert len(token)==36
        s.sendall(token)
        time.sleep(.5)
