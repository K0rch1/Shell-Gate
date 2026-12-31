import os,sys,subprocess,tempfile
from pathlib import Path
base=Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory() as tmp:
    p=Path(tmp)/"file"
    p.write_bytes(b'known')
    from hashlib import sha256
    good=sha256(p.read_bytes()).hexdigest()
    exe=sys.argv[1]
    def test():
        return subprocess.run([exe,"--asset",str(p),good]).returncode
    assert test()==0
    p.write_bytes(b'bad')
    assert test()!=0
    p.unlink()
    assert test()!=0
    print("PASS asset accepts approved content only")
