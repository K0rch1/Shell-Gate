"""Probe only our own loopback sockets. The control and the isolated child are identical."""
import json, os, pathlib, socket, subprocess, sys, tempfile

def query(family, target, kind=socket.SOCK_STREAM):
    with socket.socket(family, kind) as sock:
        sock.settimeout(1)
        try:
            if kind == socket.SOCK_DGRAM:
                sock.sendto(b"test", target)
            else:
                sock.connect(target)
            return "ok"
        except PermissionError:
            return "denied"
        except OSError as e:
            return str(e.errno)

if sys.argv[1:] and sys.argv[1] == "--child":
    path,port,alt=sys.argv[2:5]
    print(json.dumps([
        query(socket.AF_INET,("127.0.0.1",int(port))),
        query(socket.AF_INET,("127.0.0.1",int(alt))),
        query(socket.AF_UNIX,path),
        query(socket.AF_INET,("127.0.0.1",int(alt)),socket.SOCK_DGRAM),
    ]))
    if not os.getenv("IS_DESCENDANT"):
        subprocess.run([sys.executable,"-IB",__file__,*sys.argv[1:]],env=dict(os.environ,IS_DESCENDANT="1"),check=True)
    sys.exit(0)

with tempfile.TemporaryDirectory() as tmp, socket.socket(socket.AF_UNIX) as unix, socket.socket() as gateway, socket.socket() as other:
    path=os.path.join(tmp,"local")
    unix.bind(path)
    unix.listen(16)
    for s in (gateway,other):
        s.bind(("127.0.0.1",0))
        s.listen(16)
    port=str(gateway.getsockname()[1])
    base=[sys.executable,"-IB",__file__,"--child",path,port,str(other.getsockname()[1])]
    policy=pathlib.Path("Resources/PortGuard.sb").read_text()
    for control in (True,False,True):
        cmd=base if control else ["/usr/bin/sandbox-exec","-D","PORT="+port,"-p",policy]+base
        seen=[json.loads(line) for line in subprocess.check_output(cmd,text=True,timeout=7).splitlines()]
        label="control" if control else "isolated"
        print(label,"client and descendant",seen,flush=True)
        expected=["ok"]*4 if control else ["ok","denied","denied","denied"]
        assert seen == [expected,expected], label
print("PASS only the designated local TCP listener is reachable by the isolated client")
