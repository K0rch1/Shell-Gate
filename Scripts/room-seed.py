"""Use a separate build directory with the verified installer files only."""
from pathlib import Path
from hashlib import sha256
import tarfile, shutil, subprocess, sys
root=Path(__file__).resolve().parents[1]
seed=Path('seed')
seed.mkdir(exist_ok=True)
for f in seed.iterdir():
    if f.name not in ('user-data','meta-data','network-config','install.sh','start.sh','debs.tar','code.tar'):
        raise RuntimeError('Use a fresh seed folder')
def add(archive,f,n):
    if f.is_symlink() or not f.is_file():raise ValueError(f)
    info=archive.gettarinfo(str(f),n)
    info.uid=info.gid=info.mtime=0
    info.mode=0o644
    info.uname=info.gname='root'
    with f.open('rb') as src:archive.addfile(info,src)
(seed/'user-data').write_text("""#cloud-config
users: []
ssh_deletekeys: true
ssh_genkeytypes: []
disable_root: true
package_update: false
package_upgrade: false
manage_etc_hosts: true
bootcmd:
 - |
    mkdir -p /media/sg
    for try in $(seq 1 15); do
      if mountpoint -q /media/sg || mount -o ro /dev/vdb /media/sg; then
        exec bash /media/sg/start.sh
      fi
      sleep 1
    done
    echo SG_MEDIA_ERROR > /dev/hvc0
    exit 1
""")
(seed/'meta-data').write_text('instance-id: shellroom-07\nlocal-hostname: workspace\n')
(seed/'network-config').write_text('version: 2\nethernets: {}\n')
for item in ['install.sh','start.sh']:
    shutil.copyfile(root/'Guest'/item,seed/item)
check=''
for item in ['claude-list','claude-key.asc','claude-release','claude-release.gpg']:
    check+=sha256(Path(item).read_bytes()).hexdigest()+'  '+item+'\n'
Path('official.sha256').write_text(check)
with tarfile.open(seed/'code.tar','w',format=tarfile.GNU_FORMAT) as t:
    for item in ['claude-list','claude-key.asc','claude-release','claude-release.gpg','official.sha256']:add(t,Path(item),item)
    for item in ['events.py','portal.py','check.py','session.sh','control.py','desktop.sh','verify.py','firefox.json','lab.py','windows.py']:
        add(t,root/'Guest'/item,item)
if not (seed/'debs.tar').exists() or '--reuse' not in sys.argv:
    index={x.name:x for x in Path('repo/pool').rglob('*.deb')}
    with tarfile.open(seed/'debs.tar','w',format=tarfile.GNU_FORMAT) as t:
        add(t,Path('packages.sha256'),'packages.sha256')
        for item in Path('packages.sha256').read_text().splitlines():
            hashcode,name=item.split('  ')
            f=index[Path(name).name]
            if name!='debs/'+f.name or sha256(f.read_bytes()).hexdigest()!=hashcode: raise ValueError(name)
            add(t,f,name)
subprocess.run(['/usr/bin/hdiutil','makehybrid','-quiet','-ov','-iso','-joliet','-default-volume-name','cidata','-o','seed.iso',str(seed)],check=True)
print("PASS installer media")
