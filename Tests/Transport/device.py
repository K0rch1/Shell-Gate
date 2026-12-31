"""Opt-in after pairing. Static checks alone must never open the GUI."""
import os
from pathlib import Path
import subprocess
import sys

program = Path(sys.argv[1])
assert program.is_file()
assert b'--check-connection' in program.read_bytes(), "Проверка подключения ещё не реализована"
assert os.environ.get("SHELL_GATE_TEST_DEVICE") == "1", "Требуется явная проверка устройства"
def check(flag):
    return subprocess.run([str(program), flag], timeout=115, stdin=subprocess.DEVNULL, capture_output=True, text=True)
assert check("--check-unknown").returncode == 64
assert check("--check-mac").returncode == 0
result = check("--check-connection")
print(result.stdout.strip())
if len(sys.argv) == 3 and sys.argv[2] == "--unpaired":
    assert result.returncode != 0 and "PASS round" not in result.stdout
else:
    assert result.returncode == 0
    assert result.stdout.splitlines() == ["PASS isolation", "PASS Code signature", "PASS round 1 HTTPS + revoke", "PASS round 2 HTTPS + revoke"]
print("PASS noninteractive validation")
