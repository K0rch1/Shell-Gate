"""Exercise the exact OS profile used by the launcher using only loopback."""
import json, socket, os, sys, subprocess, pathlib, contextlib

def attempt(family, port, udp=False):
    with socket.socket(family, socket.SOCK_DGRAM if udp else socket.SOCK_STREAM) as s:
        s.settimeout(1)
        try:
            endpoint = ("::1" if family == socket.AF_INET6 else "127.0.0.1", port)
            if udp:
                s.sendto(b"local", endpoint)
            else:
                s.connect(endpoint)
            return True
        except OSError as error:
            return error.errno

def probe(ports):
    return [attempt(socket.AF_INET, ports[0]), attempt(socket.AF_INET, ports[1]),
            attempt(socket.AF_INET6, ports[2]), attempt(socket.AF_INET, ports[3], True),
            attempt(socket.AF_INET6, ports[4], True)]

if sys.argv[1] == "--probe":
    args = [int(x) for x in sys.argv[2:]]
    print(json.dumps(probe(args)), flush=True)
    if not os.environ.get("IS_CHILD"):
        subprocess.run([sys.executable, "-IB", __file__, "--probe", *sys.argv[2:]],
                       env=dict(os.environ, IS_CHILD="1"), check=True)
    sys.exit(0)

with contextlib.ExitStack() as stack:
    sockets, ports = [], []
    for ip, udp in [(4, False), (4, False), (6, False), (4, True), (6, True)]:
        s = stack.enter_context(socket.socket(socket.AF_INET6 if ip == 6 else socket.AF_INET,
                                              socket.SOCK_DGRAM if udp else socket.SOCK_STREAM))
        s.bind(("::1" if ip == 6 else "127.0.0.1", 0))
        if not udp:
            s.listen(12)
        sockets.append(s)
        ports.append(s.getsockname()[1])
    control = probe(ports)
    assert all(v is True for v in control), control
    base = [sys.executable, "-IB", __file__, "--probe", *map(str, ports)]
    if sys.argv[1] != "--plain":
        guard = pathlib.Path(sys.argv[1]).read_text()
        base = ["/usr/bin/sandbox-exec", "-D", "PORT="+str(ports[0]), "-p", guard] + base
    lines = subprocess.check_output(base, timeout=10, text=True).splitlines()
    assert len(lines) == 2
    for label, row in zip(("client", "descendant"), lines):
        values = json.loads(row)
        print(label, ["allowed" if x is True else "errno="+str(x) for x in values])
        assert values[0] is True and all(type(x) is int and x in (1,13) for x in values[1:]), row
    assert all(v is True for v in probe(ports))
    print("W: control works before and after the isolated processes.")
