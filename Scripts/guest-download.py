"""Collect package files selected by the approved guest's signed apt indexes.
This build tool runs on macOS, never in a release VM. Download paths are fixed to Debian.
"""
from concurrent.futures import ThreadPoolExecutor, as_completed
import sys, pathlib, hashlib, subprocess, os, lzma, urllib.parse, re
from pathlib import Path
def digest(file):
    h=hashlib.sha256()
    with file.open('rb') as f:
        for chunk in iter(lambda: f.read(1048576),b''): h.update(chunk)
    return h.hexdigest()

def manifest(root,log):
    files={}
    for line in log.read_text(errors='replace').splitlines():
        if 'file:/media/sg/repo/' not in line: continue
        rel=urllib.parse.unquote(line.split('file:/media/sg/repo/')[-1].strip())
        if '..' in rel.split('/') or not re.fullmatch('pool/(?:updates/)?main/[a-z0-9+.-]+/[a-z0-9+.-]+/[a-z0-9+A-Z_.~-]+[.]deb',rel): raise RuntimeError(rel)
        files[rel]=None
    assert 'COLLECTED' in log.read_text(errors='replace') and len(files)>15
    for name,subdir in [('trixie','debian'),('trixie-security','debian-security')]:
        with lzma.open(root/'dists'/name/'main/binary-arm64/Packages.xz','rt',encoding='utf8',errors='replace') as stream:
            key=None
            for ln in stream:
                if ln.startswith('Filename: '): key=ln[10:].strip()
                if ln.startswith('SHA256: ') and key in files:
                    files[key]=(subdir,ln[8:].strip())
                if not ln.strip():key=None
    if None in files.values(): raise RuntimeError([k for k in files if not files[k]][:6])
    return files

def fetch(root,k,source):
    subdir,hashcode=source
    dest=root/k
    dest.parent.mkdir(parents=True,exist_ok=True)
    if dest.is_file() and digest(dest)==hashcode:return
    part=dest.with_suffix(".part")
    for host in ('deb.debian.org','ftp.debian.org' if subdir=='debian' else 'security.debian.org'):
        status=subprocess.run(['/usr/bin/curl','-qfsSL','--proto','=https','--retry','2','--max-time','120','--connect-timeout','12','https://'+host+'/'+subdir+'/'+k,'-o',str(part)],stderr=subprocess.DEVNULL)
        if not status.returncode and digest(part)==hashcode:
            os.replace(part,dest)
            return
    raise RuntimeError(k)

if __name__=='__main__':
    root=Path('repo')
    if sys.argv[1]=='--locked':
        files={}
        for line in (Path(__file__).resolve().parents[1]/'Resources/Debian.lock').read_text().splitlines():
            checksum,remote=line.split('  ')
            subdir,rel=remote.split('/',1)
            if (subdir not in ('debian','debian-security') or '..' in rel.split('/')
                or not re.fullmatch('pool/(?:updates/)?main/[a-z0-9+.-]+/[a-z0-9+.-]+/[a-z0-9+A-Z_.~-]+[.]deb',rel)
                or not re.fullmatch('[a-f0-9]{64}',checksum)):
                raise ValueError("untrusted file")
            files[rel]=(subdir,checksum)
        if len(files)!=321:raise ValueError('incomplete package list')
    else:
        files=manifest(root,Path(sys.argv[1]))
    print('Verified index entries',len(files),flush=True)
    failures=[]
    with ThreadPoolExecutor(max_workers=10) as pool:
        for i,task in enumerate(as_completed([pool.submit(fetch,root,k,v) for k,v in files.items()])):
            try:task.result()
            except Exception as err:failures.append(str(err))
            if i%50==0:print('processed',i+1,'errors',len(failures),flush=True)
    if failures:raise RuntimeError(failures[:12])
    with Path("packages.sha256").open('w') as f:
        for k,v in sorted(files.items()):print(v[1],' debs/'+Path(k).name,file=f)
    print('PASS Debian packages and checksums',len(files))
