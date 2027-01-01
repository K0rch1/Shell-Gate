"""Copy original, contiguous boot files from the one pinned, pristine Debian archive.

The two offsets apply only to this exact base image. Verify the archive *and*
the two payloads. Never access an installed VM. No filesystem mount or root.
"""
import hashlib,os,sys,tempfile,subprocess
from pathlib import Path

EXPECTED='f7bb4a4748776dbae713b6a8e069ce8ffb0b173be79282b0f8eb716b65520b78'
# /boot/vmlinuz-6.12.123+deb13-arm64 and /boot/initrd.img-6.12.123+deb13-arm64
BOOT=[
 ('linux',1426063360,37797824,'fa845c158b0004c949c9331107059e50ee3869ab0eabc7007e9daab1f6c6a395'),
 ('initrd',2030043136,37417228,'7a96c75f65a4aea99fa8d1be88bfe9c94ae814dd5cd78e9686345e87d15a372c'),
]

def valid(p,expected):
    if p.is_symlink() or not p.is_file():return False
    h=hashlib.sha256()
    with p.open('rb') as stream:
        for data in iter(lambda:stream.read(1048576),b''): h.update(data)
    return h.hexdigest()==expected

def extract(root):
    src=root/'base.tar.xz'
    if not valid(src,EXPECTED): raise ValueError('Unexpected Debian image')
    if all(valid(root/name,h) for name,_,_,h in BOOT):return
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        subprocess.run(['/usr/bin/tar','-xSf',str(src),'-C',tmp,'disk.raw'],check=True)
        with (Path(tmp)/'disk.raw').open('rb') as disk:
            for name,offset,size,h in BOOT:
                disk.seek(offset)
                p=Path(tmp)/name
                p.write_bytes(disk.read(size))
                if not valid(p,h): raise ValueError('Unexpected boot file')
        for name,_,_,_ in BOOT:
            os.replace(Path(tmp)/name,root/name)

if __name__=='__main__':
    extract(Path(sys.argv[1]).absolute())
    print("PASS Debian kernel and initrd verified")
