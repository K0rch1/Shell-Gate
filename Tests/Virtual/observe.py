"""Read only desktop lab processes owned by this test. No packets, addresses or arguments are logged."""
import subprocess,sys,time,json
from pathlib import Path
def classify(name,endpoint,server):
    if '->' not in endpoint:
        return 'local' if endpoint.startswith(('127.0.0.1:','[::1]:')) else 'unexpected'
    target=endpoint.split('->',1)[1]
    if target.startswith(('127.0.0.1:','[::1]:')):return 'local'
    return 'server' if name=='ssh' and target==server else 'unexpected'
def tests():
    allowed='192.0.2.2:22'
    assert classify('ssh','192.0.2.5:12000->192.0.2.2:22',allowed)=='server'
    assert classify('ShellRoom','127.0.0.1:37333',allowed)=='local'
    assert classify('curl','127.0.0.1:20000->127.0.0.1:37333',allowed)=='local'
    assert classify('ssh','192.0.2.5:12000->192.0.2.3:22',allowed)=='unexpected'
    assert classify('ShellRoom','192.0.2.5:12000->192.0.2.2:22',allowed)=='unexpected'
    assert classify('ssh','*:22',allowed)=='unexpected'
    rows=['100 1 S /tmp/Shell Gate UI Test.app/Contents/MacOS/ShellRoom',
          '111 1 R /tmp/com.apple.Virtualization.VirtualMachine',
          '112 1 Z+ (com.apple.Virtualization.VirtualMachine)',
          '113 1 S /tmp/other']
    tree=live_processes(rows)
    assert tree[100][1].endswith('Shell Gate UI Test.app/Contents/MacOS/ShellRoom')
    assert live_guest(tree,111)
    assert not live_guest(tree,112) and 112 not in tree
    assert not live_guest(tree,114)
    try:live_guest(tree,113)
    except SystemExit as e:assert str(e)=='Invalid guest'
    else:raise AssertionError('accepted foreign guest')
    print('PASS socket observer controls',flush=True)
def live_processes(rows):
    tree={}
    for row in rows:
        fields=row.strip().split(None,3)
        if len(fields)==4 and not fields[2].startswith('Z'):
            tree[int(fields[0])]=(int(fields[1]),fields[3])
    return tree
def live_guest(tree,guest):
    if guest not in tree:return False
    if not tree[guest][1].endswith('/com.apple.Virtualization.VirtualMachine'):
        raise SystemExit('Invalid guest')
    return True
def observe(parent,guest):
    pairs=Path.home()/'Library/Application Support/ShellGate'
    fn=pairs/'profile-de.json'
    if not fn.exists():fn=pairs/'profile.json'
    server=json.loads(fn.read_text())
    target=server['address']+':'+str(server['port'])
    seen={'local':0,'server':0,'unexpected':0}
    samples=0
    guest_samples=0
    while True:
        rows=subprocess.check_output(['/bin/ps','-Ao','pid=,ppid=,stat=,comm='],text=True).splitlines()
        tree=live_processes(rows)
        if parent not in tree:break
        if not tree[parent][1].endswith('Shell Gate UI Test.app/Contents/MacOS/ShellRoom'):raise SystemExit('Not a QA process')
        pids={parent}
        if live_guest(tree,guest):
            guest_samples+=1
            pids.add(guest)
        while True:
            old=len(pids)
            pids.update(k for k,v in tree.items() if v[0] in pids)
            if len(pids)==old:break
        response=subprocess.run(['/usr/sbin/lsof','-nP','-a','-p',','.join(map(str,pids)),'-i','-Fpn'],capture_output=True,text=True)
        if response.returncode not in (0,1):raise RuntimeError('observer failed')
        process=''
        for line in response.stdout.splitlines():
            if line.startswith('p'):process=Path(tree[int(line[1:])][1]).name
            if line.startswith('n'):
                mode=classify(process,line[1:],target)
                seen[mode]+=1
                if mode=='unexpected':raise RuntimeError('outside permitted route')
        samples+=1
        if samples%30==0:print('samples',samples,seen,flush=True)
        time.sleep(.8)
    assert guest_samples>=5 and seen['local'] and seen['server'] and not seen['unexpected']
    print('PASS observed host network',samples,'with guest',guest_samples,seen)
if __name__=='__main__':
    tests()
    if len(sys.argv)==3:observe(int(sys.argv[1]),int(sys.argv[2]))
