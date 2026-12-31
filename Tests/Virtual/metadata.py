from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'Guest'))
from verify import check
files=Path(sys.argv[1])
a=(files/'claude-key.asc').read_bytes()
b=(files/'claude-release').read_text()
c=(files/'claude-list').read_bytes()
assert check(a,b,c)
for args in [(a+b' ',b,c),(a,b.replace('main/binary-arm64/Packages','bad'),c),(a,b,c+b' ')]:
    try:check(*args)
    except ValueError:continue
    raise AssertionError('accepted untrusted metadata')
print('PASS valid source and 3 corrupted files')
