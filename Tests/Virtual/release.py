"""Inspect only an explicitly selected staged or mounted volume."""
from pathlib import Path
import hashlib,plistlib,subprocess,sys
volume=Path(sys.argv[1])
app=volume/'Shell Gate VM.app'
contents=app/'Contents'
resources=contents/'Resources'
assert (volume/'Applications').readlink()==Path('/Applications')
assert (volume/'Первый запуск.txt').stat().st_size>500
config=plistlib.loads((contents/'Info.plist').read_bytes())
assert config['CFBundleShortVersionString']=='0.9.0' and config['CFBundleVersion']=='90'
assert (volume/'Для агента.md').read_bytes()==(resources/'AGENT-VM.md').read_bytes()==(Path(__file__).resolve().parents[2]/'wiki/AGENT-VM.md').read_bytes()
assert (volume/'Первый запуск.txt').read_bytes()==(Path(__file__).resolve().parents[2]/'Resources/VM.txt').read_bytes()
assert config['CFBundleIdentifier']=='local.shellgate.workspace'
assert (contents/'MacOS'/config['CFBundleExecutable']).is_file()
assert {x.name for x in resources.iterdir()}=={'Shell.icns','PortGuard.sb','seed.iso','base.tar.xz','AGENT-VM.md'}
for x in app.rglob('*'):
    assert not x.is_symlink()
    assert x.name not in ('device','keyring.secret','disk.raw','boot.efi','profile-de.json','profile.json','authorized_keys')
assert hashlib.sha256((resources/'base.tar.xz').read_bytes()).hexdigest()=='f7bb4a4748776dbae713b6a8e069ce8ffb0b173be79282b0f8eb716b65520b78'
subprocess.run(['codesign','--verify','--strict','--deep',app],check=True)
data=subprocess.check_output(['codesign','-d','--entitlements', ':-',app],stderr=subprocess.DEVNULL)
assert plistlib.loads(data)=={'com.apple.security.virtualization':True}
subprocess.run([sys.executable,'-IB',str(Path(__file__).with_name('seed.py')),str(resources/'seed.iso')],check=True)
print("PASS VM 0.9.0 deployment, identity, system image, signature, entitlements and resources")
