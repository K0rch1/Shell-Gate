"""Desktop session process. It never edits the host or a network interface."""
import os,subprocess,time,sys,shlex
from pathlib import Path
from events import notify
from check import mark,offline
from windows import client_window

def command():
    try:return Path('/run/sg-control').read_text().strip()
    except OSError:return 'HOLD'
def wait(*commands):
    while command() not in commands:time.sleep(.4)
    return command()
def fetch(allowed=True):
    url='https://downloads.claude.ai/claude-desktop/key.asc' if allowed else 'https://example.org/'
    p=subprocess.run(['curl','-qfsS','--max-time','14','--proxy','http://127.0.0.1:8765',
        '--noproxy','','--write-out','%{http_connect}','-o','/dev/null',url],capture_output=True)
    return p.returncode,p.stdout
def test():
    mark('BOOT',True)
    offline()
    mark('VSOCK',command()=='TEST')
    mark('HTTPS',fetch()==(0,b'200'))
    code,status=fetch(False)
    mark('DENIED',code!=0 and status==b'403')
    notify('REVOKE')
    wait('OFFCHECK')
    mark('OFFLINE',fetch()[0]!=0)
    offline()
    notify('REOPEN')
    wait('VERIFY')
    mark('RECONNECT',fetch()==(0,b'200'))
    mark('GRAPHICS',subprocess.call(['xdpyinfo'],stdout=subprocess.DEVNULL)==0)
    p=subprocess.run(['firefox-esr','--headless','--screenshot','/tmp/sg-screen.png','about:blank'],
        stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=55)
    mark('BROWSER',p.returncode==0 and Path('/tmp/sg-screen.png').stat().st_size>100)
    import lab
    lab.typing_test()
def visible():
    tree=subprocess.check_output(['xwininfo','-root','-tree']).decode(errors='ignore')
    window=client_window(tree)
    if not window:return False
    p=subprocess.run(['xwininfo','-id',window],capture_output=True)
    return p.returncode==0 and b'IsViewable' in p.stdout
def launch(testing):
    apps=list(Path('/usr/share/applications').glob('*laude*.desktop'))
    args=next(x[5:] for app in apps for x in app.read_text().splitlines() if x.startswith('Exec='))
    args=[x for x in shlex.split(args) if not x.startswith('%')]
    if '--no-sandbox' in args:raise RuntimeError('sandbox disabled')
    args+=['--proxy-server=http://127.0.0.1:8765','--disable-gpu']
    log=Path('/run/sg-desktop/client.log')
    with log.open('wb') as out:
        proc=subprocess.Popen(args,stdout=out,stderr=out,cwd=Path.home()/'Projects')
        for _ in range(125):
            if visible():
                time.sleep(2)
                if proc.poll() is not None:break
                if testing:
                    import lab
                    mark('DESKTOP',visible())
                    lab.live(proc,visible,wait,fetch)
                notify('RUNNING')
                proc.wait()
                return
            if proc.poll() is not None:break
            time.sleep(.5)
        if testing:
            print('EXIT',proc.poll(),args[0],flush=True)
            print(log.read_text(errors='replace')[-1300:],flush=True)
        if proc.poll() is None:proc.terminate()
        raise RuntimeError('window')
def run():
    notice=Path('/run/sg-installed')
    notify('READY')
    testing=wait('GO','TEST','VERIFY')=='TEST'
    if testing:test()
    if not notice.exists() and not Path('/var/lib/sg/desktop-v1').exists():notify('INSTALL')
    while not notice.exists():time.sleep(.5)
    sign=subprocess.check_output(['dpkg-query','-W','-f=${Version}','claude-desktop'])==b'20.12914.0'
    if not sign:raise RuntimeError('version')
    if testing:mark('SIGNATURE',sign)
    while True:
        wait('GO','VERIFY')
        notify('OPENING')
        launch(testing)
        notify('CLOSED')
        wait('HOLD')
if __name__=='__main__':
    try:run()
    except BaseException:
        notify('ERROR_CLIENT')
        raise
