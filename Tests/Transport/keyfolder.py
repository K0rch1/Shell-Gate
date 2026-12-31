"""Verify the sandbox path rule with dummy data. Never read real credentials."""
from pathlib import Path
import subprocess, sys, tempfile
if sys.argv[1:] and sys.argv[1] == "--child":
    hidden, project = map(Path,sys.argv[2:4])
    assert project.read_text() == "stub"
    project.write_text("verified")
    for op in [hidden.read_bytes, lambda: hidden.write_bytes(b"changed")]:
        try:
            op()
        except PermissionError:
            continue
        raise AssertionError("should not be able to access proxy configuration")
    sys.exit(0)
root = Path(__file__).resolve().parents[2]
source = (root/"Sources/GateCore/CodeSession.swift").read_text()
secret = source.split('let protection = """',1)[1].split('"""',1)[0]
login = source.split('let callback = """',1)[1].split('"""',1)[0]
profile = (root/'Resources/PortGuard.sb').read_text()
with tempfile.TemporaryDirectory(prefix="Example folder ") as directory:
    vault = Path(directory).resolve()/"Credentials"
    vault.mkdir()
    hidden = vault/"device"
    hidden.write_text("fake")
    project = vault.parent/"Example"
    for purpose in ["",login]:
        project.write_text("stub")
        subprocess.run(["/usr/bin/sandbox-exec", "-D","PORT=43012", "-p",profile+"\n"+secret+"\n"+purpose,
                        "-D","SGDIR="+str(vault),sys.executable,"-IB",__file__,"--child",str(hidden),str(project)],
                       timeout=7,check=True)
        assert hidden.read_text()=="fake" and project.read_text()=="verified"
print("PASS both processes denied read and write in key directory, project accessible")
