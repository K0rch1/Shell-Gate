"""Local integration lab. Ephemeral credentials, one loopback destination, no shell."""
import getpass, pathlib, os, json, time, socket, sys, threading, subprocess, tempfile, ssl
from contextlib import contextmanager

@contextmanager
def ssh_fixture():
    with tempfile.TemporaryDirectory(prefix="lab-") as tmp, socket.socket() as origin:
        home = pathlib.Path(tmp)
        origin.bind(("127.0.0.1", 0))
        origin.listen(10)
        origin_port = origin.getsockname()[1]
        (home/"tls.cnf").write_text("[req]\ndistinguished_name = dn\nx509_extensions = ext\n[dn]\n[ext]\nsubjectAltName = DNS:probe.test\nbasicConstraints = CA:TRUE\n")
        subprocess.run(["/usr/bin/openssl","req","-x509","-newkey","rsa:2048","-nodes",
                        "-days","1","-subj","/CN=probe.test","-config",str(home/"tls.cnf"),
                        "-keyout",str(home/"tlskey"),"-out",str(home/"cert")],check=True,stderr=subprocess.DEVNULL)
        tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        tls.load_cert_chain(str(home/"cert"),str(home/"tlskey"))
        done = threading.Event()
        def echo(sock):
            try:
                sock.settimeout(8)
                if sock.recv(1,socket.MSG_PEEK) == b"\x16":
                    sock = tls.wrap_socket(sock,server_side=True)
            except OSError:
                sock.close()
                return
            with sock:
                while True:
                    try:
                        buf = sock.recv(2048)
                        if not buf: return
                        if buf.startswith(b"GET /sample HTTP/"):
                            sock.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 7\r\nConnection: close\r\n\r\nsuccess")
                            return
                        sock.sendall(buf)
                    except OSError: return
        def serve():
            while not done.is_set():
                try: sock, _ = origin.accept()
                except OSError: return
                threading.Thread(target=echo, args=(sock,), daemon=True).start()
        threading.Thread(target=serve, daemon=True).start()
        with socket.socket() as test:
            test.bind(("127.0.0.1", 0))
            port = test.getsockname()[1]
        for name in ("host","id","wrong"):
            subprocess.run(["/usr/bin/ssh-keygen","-q","-t","ed25519","-N","","-C","test","-f",str(home/name)], check=True)
        # No passwords, login shells or outbound traffic to non-loopback destinations.
        lines = [f"Port {port}","ListenAddress 127.0.0.1",f"HostKey {home}/host",
                 f"PidFile {home}/pid",f"AuthorizedKeysFile {home}/id.pub",
                 "AuthenticationMethods publickey","PasswordAuthentication no","PermitRootLogin no",
                 "AllowAgentForwarding no","KbdInteractiveAuthentication no","PermitTTY no",
                 "MaxSessions 0","AllowTcpForwarding local", "AllowStreamLocalForwarding no",
                 f"PermitOpen 127.0.0.1:{origin_port}", "X11Forwarding no", "UseDNS no",
                 "PrintMotd no","LogLevel ERROR"]
        conf = home/"server.conf"
        conf.write_text("\n".join(lines)+"\n")
        daemon = subprocess.Popen(["/usr/sbin/sshd","-D","-e","-f",str(conf)], stdin=subprocess.DEVNULL)
        try:
            for _ in range(100):
                if (home/"pid").exists(): break
                if daemon.poll() is not None: raise RuntimeError("ephemeral server could not start")
                time.sleep(.02)
            for file,keyname in (("profile","host"),("different","wrong")):
                public = " ".join((home/(keyname+".pub")).read_text().split()[:2])
                (home/file).write_text(json.dumps(dict(address="127.0.0.1", port=port,
                                                         user=getpass.getuser(),hostKey=public)))
            known = home/"test-known"
            known.write_text("[127.0.0.1]:"+str(port)+" "+(home/"host.pub").read_text())
            args = ["/usr/bin/ssh","-F","/dev/null","-o","BatchMode=yes","-o","StrictHostKeyChecking=yes",
                    "-o","IdentityAgent=none","-o","IdentitiesOnly=yes","-o","UserKnownHostsFile="+str(known),
                    "-i",str(home/"id"),"-p",str(port),"-W","127.0.0.1:"+str(origin_port),"127.0.0.1"]
            p = subprocess.Popen(args,stdin=subprocess.PIPE,stdout=subprocess.PIPE)
            try:
                p.stdin.write(b"probe")
                p.stdin.flush()
                import select
                assert select.select([p.stdout],[],[],6)[0] and p.stdout.read(5) == b"probe"
            finally:
                if p.poll() is None: p.terminate()
                p.wait(timeout=5)
            print("SSH fixture: pinned host and echo succeeded",flush=True)
            yield home, origin_port
        finally:
            done.set()
            if daemon.poll() is None: daemon.terminate()
            daemon.wait(timeout=5)

if __name__ == "__main__":
    with ssh_fixture() as (directory, echo_port):
        if len(sys.argv)>1:
            subprocess.run([sys.argv[1],str(directory),str(echo_port),"Resources/PortGuard.sb"],timeout=50,check=True)
