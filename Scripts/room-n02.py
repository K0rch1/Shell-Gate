"""One diagnostic SSH login to the configured Shell Gate endpoint. No shell,
port forwarding, password prompts, account login, raw log files or VM access.
Run as the Mac user with python3 -ISB room-n02.py. No parameters.
"""
import base64
import ipaddress
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import time


def require(ok):
    if not ok:
        raise ValueError()


def private(st, directory=False):
    require(st.st_uid == os.getuid() and not st.st_mode & 0o077)
    require(stat.S_ISDIR(st.st_mode) if directory else stat.S_ISREG(st.st_mode) and st.st_nlink == 1)
    require(not getattr(st, 'st_flags', 0) & 0x40000000)


def profile(folder):
    require(folder.resolve(strict=True) == folder and folder.name == 'ShellGate')
    private(folder.lstat(), True)
    key = folder/'device'
    private(key.lstat())
    require(os.access(key, os.R_OK))
    config = folder/'profile-de.json'
    if not os.path.lexists(config):
        config = folder/'profile.json'
    private(config.lstat())
    fd = os.open(config, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC)
    try:
        private(os.fstat(fd))
        data = os.read(fd, 4097)
    finally:
        os.close(fd)
    require(len(data) <= 4096)
    p = json.loads(data)
    fields = {'address', 'user', 'hostKey', 'port'}
    require(isinstance(p, dict) and set(p) in (fields, fields | {'exitIPv6'}))
    require(p['user'] == 'shellgate' and type(p['port']) is int and 1 <= p['port'] <= 65535)
    require(isinstance(p['address'], str))
    ip = ipaddress.IPv4Address(p['address'])
    require(ip.is_global and not ip.is_multicast and str(ip) == p['address'])
    k = p['hostKey']
    require(isinstance(k, str) and k.startswith('ssh-ed25519 '))
    bits = base64.b64decode(k[12:], validate=True)
    require(len(bits) == 51 and bits.startswith(b'\0\0\0\x0bssh-ed25519\0\0\0 '))
    require(k == 'ssh-ed25519 ' + base64.b64encode(bits).decode('ascii'))
    return p, key


def commands(p, key, d):
    hosts = d/'host'
    with hosts.open('x',encoding='ascii') as f:
        f.write('shell-gate ' + p['hostKey'] + '\n')
    args = ['/usr/bin/ssh', '-F', '/dev/null', '-T', '-S', str(d/'m'),
            '-p', str(p['port']), '-l', p['user']]
    for opt in ('StrictHostKeyChecking=yes', 'UpdateHostKeys=no',
                'UserKnownHostsFile=' + str(hosts), 'GlobalKnownHostsFile=/dev/null',
                'HostKeyAlias=shell-gate', 'HostKeyAlgorithms=ssh-ed25519',
                'BatchMode=yes', 'IdentityAgent=none', 'IdentitiesOnly=yes',
                'ForwardAgent=no', 'ClearAllForwardings=yes', 'ControlPersist=no',
                'KbdInteractiveAuthentication=no', 'PasswordAuthentication=no',
                'PreferredAuthentications=publickey', 'NumberOfPasswordPrompts=0',
                'ConnectionAttempts=1', 'ConnectTimeout=8'):
        args.extend(['-o', opt])
    start = args + ['-M','-N','-v','-i',str(key),p['address']]
    # No direct login if the dedicated socket disappeared.
    check = args + ['-o','ProxyCommand=/usr/bin/false','-o','PubkeyAuthentication=no',
                    '-O','check',p['address']]
    return start, check


def phase(log):
    s = log.lower()
    if b'authenticated to ' in s:
        return 'LOCAL_SOCKET'
    if b'offering public key:' in s or b'authentications that can continue' in s:
        return 'AUTH'
    if b'remote protocol version' in s:
        return 'SERVER_KEY'
    return 'HANDSHAKE' if b'connection established.' in s else 'CONNECT'


def classify(log, expired):
    s = log.lower()
    for category, words in [
        ('SERVER_KEY', (b'host key verification failed', b'host identification has changed',
                        b'no matching host key type', b'no ed25519 host key is known')),
        ('KEY_FILE', (b'load key "', b'invalid format', b'bad permissions', b'signing failed',
                      b'identity file not accessible', b'permissions for ', b'unprotected private key')),
        ('KEY_REJECTED', (b'permission denied (publickey', b'no more authentication methods',
                         b'permission denied (', b'too many authentication failures')),
        ('REFUSED', (b'connection refused',)),
        ('NETWORK', (b'network is unreachable', b'no route to host', b'network is down')),
        ('RESET', (b'connection reset', b'connection closed', b'broken pipe', b'connection aborted')),
        ('LOCAL_SOCKET', (b'muxserver_listen', b'control socket', b'authenticated to ')),
        ('TIMEOUT', (b'timed out', b'timeout during')),
    ]:
        if any(word in s for word in words):
            return category
    return 'TIMEOUT' if expired else 'UNKNOWN'


def check_once(p, key):
    with tempfile.TemporaryDirectory(prefix='ShellGateCheck-', dir='/private/tmp') as tmp:
        path = Path(tmp)
        master, check = commands(p, key, path)
        env = {'PATH':'/usr/bin:/bin', 'LC_ALL':'C', 'HOME':str(Path.home()),
               'SSH_ASKPASS_REQUIRE':'never'}
        before = time.monotonic()
        proc = subprocess.Popen(master, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE, env=env)
        ok = False
        try:
            while proc.poll() is None and time.monotonic()-before < 11:
                if (path/'m').is_socket():
                    try:
                        c = subprocess.run(check, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                           stderr=subprocess.DEVNULL, timeout=2, env=env)
                        if c.returncode == 0 and proc.poll() is None:
                            ok = True
                            break
                    except subprocess.TimeoutExpired:
                        break
                time.sleep(0.08)
        finally:
            elapsed = time.monotonic()-before
            expired = proc.poll() is None and not ok
            if proc.poll() is None:
                proc.terminate()
            try:
                log = proc.communicate(timeout=3)[1]
            except subprocess.TimeoutExpired:
                proc.kill()
                log = proc.communicate()[1]
        if ok:
            return 'OK', 'SSH_READY', elapsed
        return classify(log, expired), phase(log), elapsed


if __name__ == '__main__':
    if len(sys.argv) != 1 or sys.platform != 'darwin' or os.getuid() == 0:
        sys.exit('N02 CHECK · LOCAL_USER')
    try:
        conf, device = profile(Path.home()/'Library'/'Application Support'/'ShellGate')
    except Exception:
        sys.exit('N02 CHECK · LOCAL_PROFILE')
    try:
        result, stage, seconds = check_once(conf, device)
    except Exception:
        sys.exit('N02 CHECK · LOCAL_PROCESS')
    print('N02 CHECK · %s · %s · %.1f s' % (result,stage,seconds))
    sys.exit(0 if result == 'OK' else 2)
