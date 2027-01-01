from pathlib import Path
import sys
output=Path(sys.argv[1]).read_text()
for label in ['unpaired screen without guest','stage and elapsed time visible','read-only Debian preview and return','automatic local progress report','journal opens without closing guest','desktop inside Mac window','window persists with network closed','restored same virtual screen','guest powered off']:
    assert 'PASS '+label in output,label
    print('PASS',label)
assert 'FAIL' not in output
if '--interrupt' in sys.argv:
    for label in ['interrupted download at','retry button during install','partial download continued']:
        assert 'PASS '+label in output,label
        print('PASS',label)
