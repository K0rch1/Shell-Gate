#!/usr/bin/python3
import os,socket,sys,time,stat,re
from pathlib import Path
def event(message):
    if set(os.listdir('/sys/class/net'))!={'lo'}:return 'HOLD'
    try:
        with socket.socket(socket.AF_VSOCK,socket.SOCK_STREAM) as s:
            s.settimeout(4)
            s.connect((2,5756))
            s.sendall(message.encode('ascii'))
            return s.recv(64).decode('ascii').strip()
    except (OSError,ValueError): return 'HOLD'
def read_state(path):
    try:
        fd=os.open(path,os.O_NOFOLLOW|os.O_NONBLOCK|os.O_RDONLY)
        try:
            attr=os.fstat(fd)
            if not stat.S_ISREG(attr.st_mode) or attr.st_size>65 or attr.st_nlink!=1:return 'INVALID'
            msg=os.read(fd,66).decode('ascii').rstrip('\n')
            return msg if re.fullmatch('[A-Z0-9_]{1,64}',msg) else 'INVALID'
        finally:os.close(fd)
    except FileNotFoundError:return 'STARTING'
    except (OSError,ValueError):return 'INVALID'
def download(state,count):
    if state!='INSTALL':return state
    if not 0<=count<=190755868:return 'INVALID'
    return 'LOAD_'+str(count*100//190755868)
def current():
    state=read_state('/run/shellgate/event')
    if state!='INSTALL':return state
    try:return download(state,os.stat('/var/cache/sg/claude-desktop_20.12914.0_arm64.deb').st_size)
    except OSError:return state
def notify(status):
    tmp=Path('/run/shellgate/status.tmp')
    tmp.write_text(status)
    tmp.replace('/run/shellgate/event')
if __name__=='__main__':
    if len(sys.argv)==2:
        print(event(sys.argv[1]),flush=True)
    else:
        while True:
            answer=event(current())
            tmp=Path('/run/sg-control.tmp')
            tmp.write_text(answer)
            os.chmod(tmp,0o644)
            tmp.replace('/run/sg-control')
            if answer=='STOP':
                import subprocess
                subprocess.run(['/usr/bin/systemctl','poweroff','--no-block'])
                break
            time.sleep(1)
