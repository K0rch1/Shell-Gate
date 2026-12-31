from pathlib import Path
import re,hashlib
root=Path(__file__).parent
public_key='bd70a5e4a268002704024ceba7f8446024114e94f3f0bdd11c23a9e592be81c6'
version='20.12914.0'
path='pool/main/c/claude-desktop/claude-desktop_'+version+'_arm64.deb'
expected='af7de212e15b2a93118597d3c046428ec3433d68395f4643a5fcb0294fe0db14'
def check(key,signed,packages):
    if hashlib.sha256(key).hexdigest()!=public_key:raise ValueError("key")
    digest=hashlib.sha256(packages).hexdigest()
    if not re.search('^ '+digest+r' +'+str(len(packages))+r' main/binary-arm64/Packages$',signed,re.M):
        raise ValueError("index")
    for entry in packages.decode().split('\n\n'):
        d=dict(line.split(': ',1) for line in entry.splitlines() if ': ' in line and not line.startswith(' '))
        if d.get('Filename')==path and d.get('Architecture')=='arm64' and d.get('Version')==version and d.get('SHA256')==expected:
            return True
    raise ValueError("package")
if __name__=='__main__':
    check((root/'claude-key.asc').read_bytes(),(root/'claude-release').read_text(),(root/'claude-list').read_bytes())
