"""Check only markers from a real, freshly booted lab VM. No credentials."""
import sys
from pathlib import Path
if len(sys.argv)<2 or not Path(sys.argv[1]).exists():
    raise SystemExit("FAIL expected a laboratory VM report")
s=Path(sys.argv[1]).read_text(errors="replace")
checks=["BOOT", "VSOCK", "NOSIDE", "TCP", "UDP", "IPv6", "CHILD"]
if '--online' in sys.argv: checks+=["HTTPS", "DENIED", "OFFLINE", "RECONNECT"]
if '--desktop' in sys.argv: checks+=["SIGNATURE", "GRAPHICS", "BROWSER", "DESKTOP"]
if '--live' in sys.argv: checks+=["KEYBOARD","PROJECT","STREAM_CLOSED","WINDOW_OFFLINE","WINDOW_BACK"]
if '--again' in sys.argv: checks+=["PERSIST"]
if '--prompts' in sys.argv: checks+=["NO_KEY_DIALOG"]
for key in checks:
    assert "PASS "+key+"!" in s,key
    print("PASS",key)
assert 'FAIL ' not in s
