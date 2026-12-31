"""Check the project policy plus the separate official login listener. No account access."""
import os, pathlib, re, signal, socket, subprocess, sys, tempfile, time

if sys.argv[1] == "--listen":
    for ip in ("0.0.0.0","127.0.0.1"):
        with socket.socket() as s:
            try:
                s.bind((ip,0))
            except PermissionError:
                continue
            raise AssertionError("project must not be able to bind")
    sys.exit(0)

profile = pathlib.Path(sys.argv[1]).read_text()
subprocess.run(["/usr/bin/sandbox-exec", "-D", "PORT=48392", "-p",profile,
                sys.executable, "-IB", __file__, "--listen"],check=True,timeout=6)
print("PASS project cannot bind wildcard or loopback")
if "--offline-login" not in sys.argv:
    sys.exit(0)

root = pathlib.Path(__file__).resolve().parents[2]
source = (root/"Sources/GateCore/CodeSession.swift").read_text()
exception = source.split('let callback = """',1)[1].split('"""',1)[0]
assert "network-outbound" not in exception
cli = (pathlib.Path.home()/".local/bin/claude").resolve()
req = 'anchor apple generic and identifier "com.anthropic.claude-code" and certificate leaf[subject.OU] = "Q6L2SF6YDW" and notarized'
subprocess.run(["/usr/bin/codesign","--verify","--strict","-R="+req,str(cli)],check=True)
address = subprocess.check_output(["/usr/sbin/ipconfig","getifaddr","en0"],text=True).strip()
assert address and not address.startswith("127.")
with tempfile.TemporaryDirectory() as now:
    env=dict(PATH="/usr/bin:/bin",HOME=now,LANG="en_US.UTF-8",TMPDIR=now,
             CLAUDE_CONFIG_DIR=now+"/user",BROWSER="/usr/bin/false",SHELL="/bin/zsh",TERM="xterm-256color")
    # The real CLI opens a local callback. Prevent sending, browser activation, and output capture.
    rules=profile+"\n"+exception+"""
(deny network-outbound (remote ip "*:*"))
(deny process-exec (literal "/usr/bin/open"))
(deny mach-lookup (global-name "com.apple.coreservices.launchservicesd"))
"""
    p=subprocess.Popen(["/usr/bin/sandbox-exec","-D","PORT=59983","-p",rules,str(cli),"auth","login"],
        start_new_session=True,cwd=now,env=env,stdin=subprocess.PIPE,stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL)
    try:
        names=[]
        for _ in range(25):
            if p.poll() is not None:
                break
            time.sleep(.2)
            ports=subprocess.run(["/usr/sbin/lsof","-a","-nP","-p",str(p.pid),"-iTCP","-sTCP:LISTEN","-Fn"],
                capture_output=True,text=True)
            names=[a[1:] for a in ports.stdout.splitlines() if a.startswith("n")]
            if names:
                break
        assert len(names)==1 and re.fullmatch(r'127[.]0[.]0[.]1:[0-9]+',names[0])
        port=int(names[0].split(":")[-1])
        with socket.socket() as sock:
            sock.settimeout(1)
            assert sock.connect_ex((address, port)) != 0
        with socket.create_connection(("127.0.0.1",port),timeout=1):
            pass
        print("PASS official offline sign-in callback reaches loopback only, LAN refused")
    finally:
        if p.poll() is None:
            os.killpg(p.pid,signal.SIGTERM)
        p.wait(timeout=4)
