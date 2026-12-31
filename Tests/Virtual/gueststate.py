from pathlib import Path
import tempfile,sys,os
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'Guest'))
from events import read_state,download
from windows import client_window
assert client_window('  0x884 "Claude": ("Claude" "Claude")  900x670+20+20  +20+20')=='0x884'
for line in ['0x342 "Claude" 1x1+0+0','0xc8 "Browser" 900x480+1+1','0x70 "Claude" 90x10+0+0']:
    assert client_window(line) is None
with tempfile.TemporaryDirectory() as folder:
    p=Path(folder)/"s"
    assert read_state(p)=='STARTING'
    for x,result in [('RUNNING','RUNNING'),('a b','INVALID'),('','INVALID'),('A'*65,'INVALID'),('READY\n','READY')]:
        p.write_text(x)
        assert read_state(p)==result
    p.unlink()
    p.symlink_to('/dev/null')
    assert read_state(p)=='INVALID'
    p.unlink()
    os.mkfifo(p)
    assert read_state(p)=='INVALID'
print('PASS guest status and desktop window classification')
assert download('INSTALL',0)=='LOAD_0'
assert download('INSTALL',95377934)=='LOAD_50'
assert download('INSTALL',190755868)=='LOAD_100'
assert download('ERROR_DOWNLOAD',120)=='ERROR_DOWNLOAD'
assert download('INSTALL',190755869)=='INVALID'
assert download('INSTALL',-1)=='INVALID'
print('PASS installation progress, oversized file and error priority')
