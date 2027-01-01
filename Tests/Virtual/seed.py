"""Allow only the build inputs on the read-only media. No installed VM or profile."""
import hashlib,io,subprocess,sys,tarfile,tempfile
from pathlib import Path
root=Path(__file__).resolve().parents[2]
iso=Path(sys.argv[1])
def read(item):
    return subprocess.check_output(['/usr/bin/tar','-xOf',str(iso),item])
children=subprocess.check_output(['/usr/bin/tar','-tf',str(iso)],text=True).splitlines()
assert len(children)==8 and set(children)=={'.','start.sh','install.sh','meta-data','user-data','network-config','debs.tar','code.tar'}
assert b'ethernets: {}' in read('network-config')
assert b'users: []' in read('user-data')
assert b'SG_MEDIA_ERROR' in read('user-data') and b'/dev/vdb' in read('user-data')
for token in [b'SG_UNPACKED',b'SG_VERIFIED',b'ERROR_DISPLAY',b'ERROR_CHECKSUM']:
    assert token in read('install.sh'),token
for name in ('start.sh','install.sh'):assert read(name)==(root/'Guest'/name).read_bytes()
with tarfile.open(fileobj=io.BytesIO(read('code.tar'))) as t:
    guest={'events.py','portal.py','check.py','session.sh','control.py','desktop.sh','verify.py','firefox.json','lab.py','windows.py'}
    trusted={'claude-list','claude-key.asc','claude-release','claude-release.gpg'}
    expected=guest|trusted|{'official.sha256'}
    assert len(t.getnames())==len(expected) and set(t.getnames())==expected
    for f in t:
        assert f.isfile()
        if f.name=='official.sha256':
            lines=t.extractfile(f).read().decode().splitlines()
            assert len(lines)==len(trusted)
            assert set(lines)=={hashlib.sha256((root/'Resources/Repository'/n).read_bytes()).hexdigest()+'  '+n for n in trusted}
        else:
            src=root/('Guest' if f.name in guest else 'Resources/Repository')/f.name
            assert t.extractfile(f).read()==src.read_bytes(),f.name
expected={}
for line in (root/'Resources/Debian.lock').read_text().splitlines():
    digest,url=line.split('  ')
    expected['debs/'+Path(url).name]=digest
assert len(expected)==321
with subprocess.Popen(['/usr/bin/tar','-xOf',str(iso),'debs.tar'],stdout=subprocess.PIPE) as loader:
    with tarfile.open(fileobj=loader.stdout,mode='r|') as t:
        seen=set()
        for f in t:
            assert f.isfile() and f.name not in seen
            seen.add(f.name)
            if f.name=='packages.sha256':
                lines=t.extractfile(f).read().decode().splitlines()
                assert set(lines)=={digest+'  '+n for n,digest in expected.items()}
            else:
                h=hashlib.sha256()
                with t.extractfile(f) as stream:
                    for part in iter(lambda:stream.read(1024*1024),b''):h.update(part)
                assert h.hexdigest()==expected[f.name],f.name
        assert len(seen)==322
    loader.stdout.read()
    assert loader.wait()==0
print('PASS installer contains verified scripts, public metadata and 321 pinned Debian packages only')
