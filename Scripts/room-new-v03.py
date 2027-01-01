"""One reversible folder exchange for a confirmed EFSBADCRC on a restored 0.9.0 disk.

Only ShellGateVM and a private staging directory exchange locations. The old
trial and the registration directory stay put. Never boot, mount or repair a VM.
Use an ordinary macOS user, python3 -ISB and the pinned adjacent inspector.
"""
import ctypes
import fcntl
import hashlib
import os
from pathlib import Path
import runpy
import stat
import subprocess
import sys


def inspector():
    p = Path(__file__).resolve().with_name('room-v03.py')
    try:
        st = p.lstat()
        if (stat.S_ISREG(st.st_mode) and st.st_size < 32768 and st.st_nlink == 1
                and not st.st_mode & 0o022 and not p.parent.stat().st_mode & 0o022
                and hashlib.sha256(p.read_bytes()).hexdigest() ==
                '2dcf940f055556dd0440a2bd53d6cbe2ddfc872ef7c8cd4199bdacaea2ca1ddd'):
            return runpy.run_path(str(p))
    except OSError:
        pass
    raise SystemExit('Не удалось проверить файл диагностики. Остановитесь.')


report = inspector()
require, Refusal, idle = (report[k] for k in ('require', 'Refusal', 'idle'))
READ = os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW | os.O_CLOEXEC
SIZE = 10 << 30
APP_MINIMUM = 5_000_000_000


def free_bytes(root):
    fs = os.statvfs(root)
    return fs.f_bavail * fs.f_frsize


def meta(p, folder=False):
    s = p.lstat()
    normal = stat.S_ISDIR(s.st_mode) if folder else stat.S_ISREG(s.st_mode) and s.st_nlink == 1
    require(normal and s.st_uid == os.getuid() and not getattr(s, 'st_flags', 0) & 0x40000000)
    require(not s.st_mode & (0o077 if folder else 0o022))
    return s


def same(fd, s):
    t = os.fstat(fd)
    require(os.path.samestat(t, s) and t.st_size == s.st_size and t.st_mtime_ns == s.st_mtime_ns)


def receipt(p, count):
    s = meta(p)
    require(0 < s.st_size <= 160 and not s.st_mode & 0o077)
    fd = os.open(p, READ)
    try:
        same(fd, s)
        raw = os.read(fd, 161)
        parts = raw.split(b' ')
        require(len(parts) == count and all(i.isdigit() for i in parts))
        return tuple(map(int, parts))
    finally:
        os.close(fd)


def snapshot(folder, full=True):
    root = meta(folder, True)
    names = {x.name for x in folder.iterdir()}
    require(names <= {'disk.raw', 'disk.lock', 'keyring.secret', 'boot.efi', '.DS_Store'})
    require('disk.lock' in names and (not full or {'disk.raw', 'keyring.secret'} <= names))
    result = []
    for name in sorted(names):
        s = meta(folder / name)
        if name == 'disk.raw':
            require(s.st_size == SIZE)
        if name in ('disk.lock', 'disk.raw', 'keyring.secret'):
            require(not s.st_mode & 0o077)
        result.append((name, s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns))
    return root.st_dev, root.st_ino, result


def lock_folder(folder, held, full=True):
    stamp = snapshot(folder, full)
    s = meta(folder/'disk.lock')
    fd = os.open(folder/'disk.lock', READ)
    held.append(fd)
    same(fd, s)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        raise Refusal('Блокировка занята. Дождитесь штатного выхода.')
    if 'disk.raw' in {i[0] for i in stamp[2]}:
        result = subprocess.run(['/usr/sbin/lsof', '-nP', '-t', str(folder/'disk.raw')],
                                capture_output=True, timeout=15)
        require(result.returncode == 1 and not result.stdout and not result.stderr,
                'Диск занят или проверка недоступна. Остановитесь.')
    require(snapshot(folder, full) == stamp)
    return stamp


def confirm_fault(folder):
    s = meta(folder/'disk.raw')
    fd = os.open(folder/'disk.raw', READ)
    try:
        same(fd, s)
        lines = report['read_stats'](fd)
        same(fd, s)
        require(any(line.startswith('Последняя запись ext4 — EFSBADCRC,') for line in lines),
                'Нет ожидаемой ошибки EFSBADCRC. Переключение отменено.')
    finally:
        os.close(fd)


def swap(a, b):
    # RENAME_SWAP, with no non-atomic fallback.
    fn = ctypes.CDLL(None, use_errno=True).renamex_np
    fn.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
    fn.restype = ctypes.c_int
    require(fn(os.fsencode(a), os.fsencode(b), 2) == 0,
            'macOS отклонила обмен. Не меняйте папки вручную.')


def transition(root, mode):
    require(mode in ('check', 'prepare', 'status', 'restore-layout'))
    require(sys.platform == 'darwin' and os.getuid() != 0, 'Нужен обычный пользователь Mac.')
    require(root.resolve(strict=True) == root and root.stat().st_uid == os.getuid())
    active = root/'ShellGateVM'
    old = root/'ShellGateVM-Recovery-090'
    prev = old/'saved'
    archive = root/'ShellGateVM-Recovery-091'
    saved = archive/'saved'
    note = archive/'receipt'
    held = []
    before = mode in ('check', 'prepare')
    try:
        idle()
        meta(old, True)
        prior = receipt(old/'receipt', 2)
        if before:
            require(not os.path.lexists(archive), 'Уже есть папка восстановления 0.9.1. Не повторяйте операцию.')
            original, fresh = active, saved
        else:
            meta(archive, True)
            original, fresh = saved, active
        src = lock_folder(original, held)
        trial = lock_folder(prev, held)
        require(prior == (src[1], trial[1]) and src[0] == trial[0] == root.stat().st_dev,
                'Не удалось подтвердить исходную и пробную среды. Остановитесь.')
        confirm_fault(original)
        disk = meta(original/'disk.raw')
        if before:
            available = free_bytes(root)
            require(available >= APP_MINIMUM, 'Меньше 5 ГБ. Не начинайте установку.')
            if mode == 'check':
                return 'Исходная среда с EFSBADCRC и пробная подтверждены. Свободно %.2f ГБ. Изменений нет.' % (available/1e9)
            archive.mkdir(mode=0o700)
            fresh.mkdir(mode=0o700)
            fd = os.open(fresh/'disk.lock', os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW, 0o600)
            os.close(fd)
        new = lock_folder(fresh, held, False)
        require(new[0] == src[0] and len({src[1], trial[1], new[1]}) == 3)
        identity = (src[1], disk.st_ino, new[1], trial[1])
        if before:
            data = ' '.join(map(str, identity)).encode('ascii')
            fd = os.open(note, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600)
            try:
                require(os.write(fd, data) == len(data))
                os.fsync(fd)
            finally:
                os.close(fd)
        require(receipt(note, 4) == identity and receipt(old/'receipt', 2) == prior)
        require(snapshot(original) == src and snapshot(prev) == trial and snapshot(fresh, False) == new)
        idle()
        if mode == 'status':
            return 'Активна новая среда. Исходный диск и пробная папка сохранены.'
        if before:
            require(free_bytes(root) >= APP_MINIMUM, 'Изменился запас места. Остановитесь.')
        swap(active, saved)
        after_original, after_fresh = (saved, active) if before else (active, saved)
        require(snapshot(after_original) == src and snapshot(prev) == trial and snapshot(after_fresh, False) == new,
                'Обмен выполнен, но проверить расположение не удалось. Не запускайте программу.')
        if before:
            return 'Для 0.9.1 подготовлена новая среда. Прежние диски сохранены. Проверьте status до открытия.'
        return 'Возвращено прежнее расположение. Активен диск с ошибкой. Не запускайте Shell Gate VM.'
    finally:
        for fd in held:
            os.close(fd)


if __name__ == '__main__':
    try:
        require(len(sys.argv) == 2, 'Нужен один режим. Для начала используйте check.')
        print(transition(Path.home()/'Library'/'Application Support', sys.argv[1]))
    except Refusal as err:
        print(str(err))
        sys.exit(2)
    except Exception:
        print('Не удалось проверить состояние. Остановитесь. Не удаляйте папки, не повторяйте переключение.')
        sys.exit(3)
