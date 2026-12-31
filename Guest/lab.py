"""Offline guest diagnostics for a disposable test disk only."""
import ctypes as C
from pathlib import Path
import tkinter as tk
import time,socket,select
from check import mark,offline
from events import notify

def typing_test():
    win=tk.Tk()
    box=tk.Entry(win)
    box.pack()
    win.update()
    box.focus_force()
    win.update()
    x=C.CDLL('libX11.so.6')
    xt=C.CDLL('libXtst.so.6')
    x.XOpenDisplay.restype=C.c_void_p
    d=C.c_void_p(x.XOpenDisplay(None))
    try:
        if not d.value:raise RuntimeError('display')
        for state in [1,0]:
            xt.XTestFakeKeyEvent(d,38,state,0)
        x.XSync(d,0)
        for _ in range(8):
            win.update()
            if box.get():break
            time.sleep(.08)
        mark('KEYBOARD',box.get()=='a')
    finally:
        if d.value:x.XCloseDisplay(d)
        win.destroy()
    f=Path.home()/'Projects'/'.shellgate-test-07'
    if f.exists():mark('PERSIST',f.read_bytes()==b'workspace')
    f.write_bytes(b'workspace')
    mark('PROJECT',f.read_bytes()==b'workspace')

def live(proc,visible,wait,fetch):
    import subprocess
    windows=subprocess.check_output(['xwininfo','-root','-tree'],text=True)
    titles=[line for line in windows.splitlines() if '"' in line and not ' 1x1' in line and len(line)<220]
    dialogs=[line for line in titles if 'gcr-prompter' in line.lower() or 'keyring' in line.lower()]
    print('KEYRING_DIALOGS',len(dialogs),flush=True)
    print('CLIENT_WINDOWS',sum('claude' in line.lower() for line in titles),flush=True)
    mark('NO_KEY_DIALOG',not dialogs)
    with socket.create_connection(('127.0.0.1',8765),timeout=12) as s:
        h=b'downloads.claude.ai:443'
        s.sendall(b'CONNECT '+h+b' HTTP/1.1\r\nHost: '+h+b'\r\n\r\n')
        reply=s.recv(1024)
        if not reply.startswith(b'HTTP/1.1 200') or select.select([s],[],[],0)[0]:raise RuntimeError('test flow failed')
        notify('REVOKE')
        wait('OFFCHECK')
        s.settimeout(4)
        try:closed=s.recv(1)==b''
        except ConnectionResetError:closed=True
        mark('STREAM_CLOSED',closed)
    offline()
    time.sleep(2)
    mark('WINDOW_OFFLINE',proc.poll() is None and visible() and fetch()[0]!=0)
    notify('REOPEN')
    wait('VERIFY')
    mark('WINDOW_BACK',fetch()==(0,b'200') and proc.poll() is None and visible())
