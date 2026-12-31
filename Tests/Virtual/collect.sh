#!/bin/bash
set -eu
exec >/dev/hvc0 2>&1
trap 'echo SG_DONE; sync; systemctl poweroff --no-block' EXIT
mkdir -p /media/sg
mountpoint -q /media/sg || mount -o ro /dev/vdb /media/sg
cd /media/sg
python3 -IB check.py
mkdir -p /tmp/apt
tar -xf index.tar -C /tmp/apt
mount --bind /tmp/apt/repo /media/sg/repo
echo "BOOT FS"; df -h /
mkdir -p /tmp/empty
cat >/tmp/sources.list <<'EOF'
deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] file:/media/sg/repo trixie main
deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] file:/media/sg/repo trixie-security main
EOF
args=(-o Dir::Etc::sourcelist=/tmp/sources.list -o Dir::Etc::sourceparts=/tmp/empty -o Acquire::Languages=none -o Acquire::IndexTargets::deb::DEP-11::DefaultEnabled=false)
apt-get "${args[@]}" update >/tmp/sg-update 2>&1 || { tail -n 16 /tmp/sg-update;exit 3; }
echo "INDEX VERIFIED"
apt-get "${args[@]}" -y --no-install-recommends --print-uris install $(cat packages.txt) >/tmp/sg-list 2>&1 || { tail -n 18 /tmp/sg-list;exit 4; }
grep "^'file:" /tmp/sg-list|cut -d"'" -f2
echo COLLECTED
sync
sleep 1
