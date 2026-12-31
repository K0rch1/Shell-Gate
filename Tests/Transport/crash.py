"""The controller, tunnel, peers and optional stalled process all belong to this loopback-only lab."""
from pathlib import Path
import os, signal, subprocess, sys, time, socket, selectors, select, json, shutil
import importlib.util

def wait_until(test, seconds):
    until=time.monotonic()+seconds
    while time.monotonic()<until:
        if test(): return True
        time.sleep(.05)
    return test()

if sys.argv[1] == "--peer":
    with socket.create_connection(("127.0.0.1",int(sys.argv[2])),timeout=4) as s:
        s.sendall(b"CONNECT probe.test:443 HTTP/1.1\r\nHost: probe.test:443\r\n\r\n")
        reply=b''
        while not reply.endswith(b"\r\n\r\n"):
            data=s.recv(100)
            assert data and len(reply)<300
            reply+=data
        assert b"200 Connection Established" in reply
        s.sendall(b"live")
        assert s.recv(4)==b"live"
        print("ONLINE",flush=True)
        assert input()=="inspect"
        s.settimeout(2)
        try: assert s.recv(1)==b""
        except ConnectionResetError: pass
    try:
        with socket.create_connection(("127.0.0.1",int(sys.argv[3])),timeout=1):
            raise AssertionError("unmediated access")
    except PermissionError: pass
    print("CLOSED",flush=True)
    sys.exit(0)

module=importlib.util.spec_from_file_location("relay",Path(__file__).with_name("relay.py"))
relay=importlib.util.module_from_spec(module)
module.loader.exec_module(relay)
def expect(p,prefix):
    end=time.monotonic()+15
    while time.monotonic()<end:
        if not select.select([p.stdout],[],[],.2)[0]:continue
        line=p.stdout.readline().strip()
        assert line, "early exit"
        if line.startswith(prefix): return line
    raise TimeoutError(prefix)

def masters(directory):
    # Match only the unique throwaway key path created by this test.
    out=subprocess.check_output(["/bin/ps","-axww","-o","pid=,args="],text=True)
    result={}
    for row in out.splitlines():
        parts=row.strip().split()
        if len(parts)<4 or parts[1]!="/usr/bin/ssh" or str(directory/"id") not in parts: continue
        if "-M" in parts and "-S" in parts:
            result[int(parts[0])]=Path(parts[parts.index("-S")+1]).parent
    return result

def run(mode):
    with relay.ssh_fixture() as (directory,destination):
        policy=Path("Resources/PortGuard.sb")
        main=subprocess.Popen([sys.argv[1],str(directory),str(destination),str(policy),"--controller"],
                              stdin=subprocess.PIPE,stdout=subprocess.PIPE,bufsize=0,text=True)
        peer=None
        tunnel={}
        try:
            port=expect(main,"READY ").split()[1]
            tunnel=masters(directory)
            assert len(tunnel)==1, "need exactly one test master"
            peer=subprocess.Popen(["/usr/bin/sandbox-exec","-D","PORT="+port,"-p",policy.read_text(),
                                    sys.executable,"-IB",__file__,"--peer",port,str(destination)],
                                  stdin=subprocess.PIPE,stdout=subprocess.PIPE,bufsize=0,text=True)
            expect(peer,"ONLINE")
            print("PASS signed route, isolated client and active stream before "+mode,flush=True)
            if mode=="crash":
                main.kill()
                main.wait(timeout=4)
                budget=2
            else:
                main.send_signal(signal.SIGSTOP)
                budget=11
            gone=wait_until(lambda:not masters(directory),budget)
            peer.stdin.write("inspect\n")
            peer.stdin.flush()
            expect(peer,"CLOSED")
            assert peer.wait(timeout=5)==0
            print("PASS existing stream closed and direct route denied after "+mode,flush=True)
            with socket.create_connection(("127.0.0.1",destination),timeout=2) as other:
                other.sendall(b"ok")
                assert other.recv(2)==b"ok"
            print("PASS independent client unaffected",flush=True)
            assert gone,"SSH master outlived "+mode+" deadline"
            print("PASS test SSH master stopped after "+mode,flush=True)
            if mode=="stall":
                main.send_signal(signal.SIGCONT)
                time.sleep(.4)
                assert not masters(directory),"old permission was renewed"
                print("PASS no automatic reauthorization",flush=True)
        finally:
            if main.poll() is None:
                main.send_signal(signal.SIGCONT)
                main.kill()
                main.wait(timeout=4)
            if peer is not None and peer.poll() is None:
                peer.kill()
                peer.wait(timeout=4)
            for pid in masters(directory):
                if pid in tunnel:
                    try: os.kill(pid,signal.SIGTERM)
                    except ProcessLookupError: pass
            wait_until(lambda:not masters(directory),2)
            for folder in tunnel.values():
                if folder.parent==Path("/private/tmp") and folder.name.startswith("ShellGate-") and not folder.is_symlink():
                    if folder.exists() and all(f.name in {"m","host"} for f in folder.iterdir()):
                        for f in folder.iterdir(): f.unlink(missing_ok=True)
                        try:folder.rmdir()
                        except FileNotFoundError: pass

run("crash")
run("stall")
