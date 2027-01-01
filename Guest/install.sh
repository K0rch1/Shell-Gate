#!/bin/bash
set -Eeuo pipefail
exec >/dev/hvc0 2>&1
export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
umask 022
failure=ERROR_SETUP
trap 'echo "SETUP_ERROR line $LINENO"; python3 -IB /opt/sg/events.py "$failure" || true; exit 1' ERR
test "$(ls /sys/class/net)" = lo
echo ROOM_BOOT
mkdir -p /opt/sg /var/cache/sg /var/lib/sg /run/shellgate
tar -xf /media/sg/code.tar -C /opt/sg
cd /opt/sg
python3 -IB events.py STARTING >/dev/null
python3 -IB events.py &
echo PREPARING > /run/shellgate/event
if [ ! -f /var/lib/sg/debian-v1 ]; then
    echo INSTALL_BASE
    cd /var/cache/sg
    tar -xf /media/sg/debs.tar
    echo SG_UNPACKED
    failure=ERROR_CHECKSUM
    sha256sum --check --quiet packages.sha256
    echo SG_VERIFIED
    failure=ERROR_SETUP
    dpkg --configure -a > /run/sg-dpkg.log 2>&1 || true
    mkdir -p /run/sg-empty
    if ! apt-get -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts=/run/sg-empty -o Dir::State::lists=/run/sg-empty -y --no-install-recommends install "$PWD"/debs/*.deb > /run/sg-apt.log 2>&1; then
        tail -n 24 /run/sg-apt.log
        false
    fi
    rm -rf /var/cache/sg/debs
    id -u guest >/dev/null 2>&1 || useradd --create-home --shell /bin/bash guest
    usermod -a -G video,render,audio guest
    mkdir -p /etc/firefox/policies /usr/lib/firefox-esr/distribution /etc/X11/xorg.conf.d
    cp /opt/sg/firefox.json /etc/firefox/policies/policies.json
    cp /opt/sg/firefox.json /usr/lib/firefox-esr/distribution/policies.json
    cat > /etc/X11/xorg.conf.d/40-guest.conf <<'XORG'
Section "Device"
  Identifier "Screen"
  Driver "modesetting"
  Option "AccelMethod" "none"
EndSection
XORG
    touch /var/lib/sg/debian-v1
    sync
fi
cd /opt/sg
echo BASE_READY
mkdir -p /run/sg-key
chmod 700 /run/sg-key
export GNUPGHOME=/run/sg-key
failure=ERROR_CHECKSUM
sha256sum --check --quiet official.sha256
gpg --batch --yes --dearmor -o /run/sg-key/archive.gpg claude-key.asc
gpg --batch --no-default-keyring --keyring /run/sg-key/archive.gpg --verify claude-release.gpg claude-release
python3 -IB verify.py
echo METADATA_OK
failure=ERROR_DISPLAY
unset GNUPGHOME
export DISPLAY=:0 HOME=/home/guest XDG_RUNTIME_DIR=/run/sg-desktop XAUTHORITY=/run/sg-display.auth
install -d -o guest -g guest -m 700 "$XDG_RUNTIME_DIR" "$HOME/Projects"
chown guest:guest /run/shellgate
chmod 700 /run/shellgate
touch "$XAUTHORITY"
chmod 600 "$XAUTHORITY"
xauth -f "$XAUTHORITY" add :0 . "$(mcookie)"
chown guest:guest "$XAUTHORITY"
/usr/lib/xorg/Xorg :0 -noreset vt1 -nolisten tcp -auth "$XAUTHORITY" >/run/sg-x.log 2>&1 &
xpid=$!
for n in $(seq 1 40);do
    if xdpyinfo >/dev/null 2>&1; then break; fi
    sleep .5
done
if ! xdpyinfo >/dev/null 2>&1; then
    tail -n 18 /run/sg-x.log
    tail -n 20 /var/log/Xorg.0.log || true
    false
fi
echo DISPLAY_OK
failure=ERROR_SETUP
asGuest() {
    runuser -u guest -- env HOME="$HOME" XAUTHORITY="$XAUTHORITY" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" DISPLAY=:0 LANG=C.UTF-8 "$@"
}
asGuest python3 -IB /opt/sg/portal.py &
asGuest dbus-run-session -- bash /opt/sg/session.sh &
session=$!
while kill -0 "$xpid" && kill -0 "$session"; do
    choice=$(cat /run/sg-control 2>/dev/null || true)
    if [[ "$choice" == GO || "$choice" == VERIFY ]];then
        if [ ! -f /var/lib/sg/desktop-v1 ];then
            asGuest python3 -B -c 'from events import notify;notify("INSTALL")'
            if bash /opt/sg/desktop.sh;then
                touch /var/lib/sg/desktop-v1
                sync
            else
                result=$?
                case "$result" in
                    71) failed=ERROR_CHECKSUM ;;
                    72) failed=ERROR_INSTALL ;;
                    *) failed=ERROR_DOWNLOAD ;;
                esac
                asGuest python3 -B -c 'from events import notify;import sys;notify(sys.argv[1])' "$failed"
                while [[ "$(cat /run/sg-control)" == "$choice" ]];do sleep 1; done
                continue
            fi
        fi
        touch /run/sg-installed
        break
    fi
    sleep 1
done
wait "$session"
