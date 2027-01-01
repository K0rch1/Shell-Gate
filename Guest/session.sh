#!/bin/bash
set -eu
cd /opt/sg
mkdir -p "$HOME/.config"
export http_proxy=http://127.0.0.1:8765 https_proxy=http://127.0.0.1:8765 no_proxy=localhost,127.0.0.1,::1
export HTTP_PROXY="$http_proxy" HTTPS_PROXY="$https_proxy" NO_PROXY="$no_proxy"
export XDG_CURRENT_DESKTOP=Openbox XDG_SESSION_TYPE=x11 BROWSER=firefox-esr
export GTK_USE_PORTAL=0
xset s off
xset -dpms 2>/dev/null || true
xsetroot -solid '#18222e'
setxkbmap -layout us,ru -option grp:alt_shift_toggle
mkdir -p "$HOME/.config/openbox"
cat > "$HOME/.config/openbox/rc.xml" <<'XML'
<openbox_config xmlns="http://openbox.org/3.4/rc">
  <keyboard>
    <keybind key="A-Tab"><action name="NextWindow"/></keybind>
    <keybind key="A-F4"><action name="Close"/></keybind>
    <keybind key="W-e"><action name="Execute"><command>thunar</command></action></keybind>
  </keyboard>
  <applications>
    <application class="*laude*" type="normal"><maximized>yes</maximized></application>
    <application class="*irefox*" type="normal"><maximized>yes</maximized></application>
  </applications>
</openbox_config>
XML
openbox > /dev/null 2>&1 &
xdg-settings set default-web-browser firefox-esr.desktop 2>/dev/null || true
xdg-mime default firefox-esr.desktop x-scheme-handler/https
xdg-mime default firefox-esr.desktop x-scheme-handler/http
export GNOME_KEYRING_CONTROL="$XDG_RUNTIME_DIR/keyring"
mkdir -p -m 700 "$GNOME_KEYRING_CONTROL"
trap 'python3 -B -c "import sys;from events import notify;notify(sys.argv[1])" ERROR_KEYRING || true' ERR
python3 -B - <<'PY'
import socket,subprocess,os,base64
with socket.socket(socket.AF_VSOCK,socket.SOCK_STREAM) as s:
    s.settimeout(4)
    s.connect((2,5756))
    s.sendall(b'KEYRING')
    data=s.recv(44,socket.MSG_WAITALL)
    if len(data)!=44 or len(base64.b64decode(data,validate=True))!=32:
        raise SystemExit("Keyring unavailable")
subprocess.run(['gnome-keyring-daemon','--unlock','--components=secrets','--control-directory='+os.environ['GNOME_KEYRING_CONTROL']],
    input=data,stdout=subprocess.DEVNULL,check=True,timeout=12)
PY
trap - ERR
echo SG_KEYRING_READY
exec python3 -Bu /opt/sg/control.py
