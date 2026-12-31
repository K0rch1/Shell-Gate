"""Recreate a broken read before the next control heartbeat, without network or a guest."""
import os,subprocess,tempfile
from pathlib import Path
root=Path(__file__).resolve().parents[2]
script=(root/'Guest/desktop.sh').read_text().replace('cd /var/cache/sg','cd "$TMP"').replace('/run/sg-control','./control')
script=script.replace('stat -c %s','stat -f %z')
with tempfile.TemporaryDirectory() as tmp:
    p=Path(tmp)
    (p/'control').write_text("GO")
    name=p/'claude-desktop_20.12914.0_arm64.deb'
    for tool,body in [('curl','printf "%s" "$STATUS";exit "$ERR"'),('dpkg','touch unauthorized; exit 82')]:
        (p/tool).write_text('#!/bin/bash\n'+body+'\n')
        (p/tool).chmod(0o700)
    for http,error,keep in [('206',56,True),('000',28,True),('000',33,False),('416',22,False)]:
        name.write_bytes(b'partial')
        result=subprocess.run(['/bin/bash','-c',script],env=dict(os.environ,TMP=tmp,PATH=tmp+':/usr/bin:/bin',STATUS=http,ERR=str(error)),capture_output=True)
        assert result.returncode!=0 and not (p/'unauthorized').exists()
        assert name.exists()==keep,(http,error)
        if keep:assert name.read_bytes()==b'partial'
print("PASS partial download survives interrupted transfer and timeout, clears unsupported range")
