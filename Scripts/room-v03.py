"""Read three fixed metadata ranges on an idle Shell Gate VM 0.9.1 or 0.9.2 disk.
No mounts, filesystem traversal inside the image, repairs, profile or network.
Run with python3 -ISB. Only --092 selects the isolated 0.9.2 disk. Output is limited to fixed categories and counts.
"""
import binascii
import datetime
import fcntl
import os
from pathlib import Path
import stat
import struct
import subprocess
import sys


class Refusal(Exception):
    pass


def require(ok, why="Служебные данные отличаются от ожидаемых. Ничего не меняйте."):
    if not ok:
        raise Refusal(why)


def super_sum(data):
    # ext4 metadata_csum: CRC32C through byte 1019, initial ~0, no final XOR.
    crc = 0xffffffff
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0x82f63b78 if crc & 1 else 0)
    return crc


def value(buf, offset, fmt='I'):
    return struct.unpack_from('<' + fmt, buf, offset)[0]


def read_stats(fd):
    # Only the layout shipped in Shell Gate VM, before/after cloud-init growpart.
    head = os.pread(fd, 512, 512)
    require(len(head) == 512 and head[:8] == b'EFI PART' and value(head, 8) == 65536)
    require(value(head, 12) == 92 and value(head, 24, 'Q') == 1)
    require(binascii.crc32(head[:16] + bytes(4) + head[20:92]) == value(head, 16),
            'Не совпала контрольная сумма заголовка GPT. Сохраните обе среды.')
    require(struct.unpack_from('<QII', head, 72) == (2, 128, 128))
    last = value(head, 32, 'Q')
    require(last in (6291455, 20971519))
    table = os.pread(fd, 16384, 1024)
    require(len(table) == 16384 and binascii.crc32(table) == value(head, 88),
            'Не совпала контрольная сумма таблицы GPT. Сохраните обе среды.')
    require(table[:16] == bytes.fromhex('45b021b9f01dc341af444c6f280d3fae'))
    start, end = struct.unpack_from('<QQ', table, 32)
    require(start == 262144 and 6289407 <= end <= last - 33)
    # Never follow pointers read from the image.
    sb = os.pread(fd, 1024, 262144 * 512 + 1024)
    require(len(sb) == 1024 and value(sb, 56, 'H') == 0xef53 and value(sb, 24) == 2)
    require(value(sb, 100) & 0x400 and sb[0x175] == 1)
    require(super_sum(sb[:1020]) == value(sb, 1020),
            'Не совпала контрольная сумма суперблока ext4. Сохраните обе среды.')
    require(value(sb, 336) == value(sb, 344) == 0)
    blocks, free = value(sb, 4), value(sb, 12)
    require(0 <= free <= blocks and 0 < blocks * 8 <= end - start + 1)
    state, count = value(sb, 58, 'H'), value(sb, 0x194)
    flags = []
    if state & 2:
        flags.append('есть флаг ошибки')
    if not state & 1:
        flags.append('нет отметки чистого завершения')
    if value(sb, 96) & 4:
        flags.append('журнал требует восстановления')
    result = [
        'ext4 по счётчикам суперблока, размер %.2f ГБ, свободно %.2f ГБ' %
        (blocks * 4096 / 1e9, free * 4096 / 1e9),
        'Зарегистрировано ошибок %d, %s' % (count, ', '.join(flags) or 'нет флагов ошибки и восстановления')
    ]
    if count:
        # Linux 6.12 fs/ext4/ext4.h EXT4_ERR_* numbers, not host errno.
        label = {2:'EIO', 3:'ENOMEM', 4:'EFSBADCRC', 5:'EFSCORRUPTED', 6:'ENOSPC'}.get(sb[0x27b], 'неизвестно')
        seconds = value(sb, 0x1cc) + (sb[0x279] << 32)
        when = 'время неизвестно'
        if 0 < seconds <= 0xffffffff:
            when = datetime.datetime.fromtimestamp(seconds, datetime.timezone.utc).strftime('%Y-%m-%d %H:%M:%S UTC')
        result.append('Последняя запись ext4 — %s, %s' % (label, when))
    return result


def idle():
    out = subprocess.check_output(['/bin/ps', '-A', '-o', 'comm='],
                                  stderr=subprocess.PIPE, timeout=8)
    require(out.strip() and not any(p.strip().split(b'/')[-1] in (b'ShellRoom', b'Shell Gate VM')
                                    for p in out.splitlines()),
            'Shell Gate VM ещё работает или состояние неизвестно. Остановитесь.')


def validate(st, directory=False):
    normal = stat.S_ISDIR(st.st_mode) if directory else stat.S_ISREG(st.st_mode) and st.st_nlink == 1
    require(normal and st.st_uid == os.getuid() and not st.st_mode & 0o077 and
            not getattr(st, 'st_flags', 0) & 0x40000000,
            'Неожиданный тип, владелец, права или ссылка. Остановитесь.')
    return st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns


def selection(args):
    require(args in ([], ['--092']), 'Допустим только выбор отдельного диска через --092.')
    return 'ShellGateVM-092' if args else 'ShellGateVM'


def inspect(folder):
    require(sys.platform == 'darwin' and os.getuid() != 0, 'Нужен обычный пользователь macOS.')
    idle()
    require(folder.name in ('ShellGateVM', 'ShellGateVM-092') and folder.resolve(strict=True) == folder)
    here = validate(folder.lstat(), True)
    flags = os.O_NOFOLLOW | os.O_RDONLY | os.O_NONBLOCK | os.O_CLOEXEC
    files = []
    try:
        d = os.open(folder, flags | os.O_DIRECTORY)
        files.append(d)
        require(here == validate(os.fstat(d), True))
        def identify(name):
            return validate(os.stat(name, dir_fd=d, follow_symlinks=False))
        def checked(name, ref):
            fd = os.open(name, flags, dir_fd=d)
            files.append(fd)
            require(validate(os.fstat(fd)) == ref)
            return fd
        lock_id = identify('disk.lock')
        lock = checked('disk.lock', lock_id)
        try:
            fcntl.flock(lock, fcntl.LOCK_SH | fcntl.LOCK_NB)
        except OSError:
            raise Refusal('Блокировка занята. Не открывайте вторую копию.')
        disk_id = identify('disk.raw')
        require(disk_id[2] == 10 << 30, 'Неожиданный размер виртуального диска. Остановитесь.')
        status = subprocess.run(['/usr/sbin/lsof', '-nP', '-t', str(folder/'disk.raw')],
                                capture_output=True, timeout=15)
        require(status.returncode == 1 and not status.stdout and not status.stderr,
                'Диск открыт или его занятость неизвестна. Остановитесь.')
        idle()
        require(here == validate(folder.lstat(), True) and lock_id == identify('disk.lock'))
        disk = checked('disk.raw', disk_id)
        fs = os.fstatvfs(disk)
        lines = ['Свободно на Mac %.2f ГБ' % (fs.f_bavail * fs.f_frsize / 1e9)]
        lines.extend(read_stats(disk))
        require(here == validate(folder.lstat(), True) and lock_id == identify('disk.lock')
                and disk_id == validate(os.fstat(disk)) == identify('disk.raw'))
        return '\n'.join(lines)
    finally:
        for fd in reversed(files):
            os.close(fd)


if __name__ == '__main__':
    try:
        print(inspect(Path.home()/'Library'/'Application Support'/selection(sys.argv[1:])))
    except Refusal as e:
        print(str(e))
        sys.exit(2)
    except Exception:
        print('Проверку не удалось выполнить. Не меняйте файлы, блокировки или права доступа.')
        sys.exit(2)
