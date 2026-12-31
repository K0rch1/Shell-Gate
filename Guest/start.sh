#!/bin/bash
# Seed the boot service on the first boot only. Never add a network device.
set -eu
exec >/dev/hvc0 2>&1
echo FIRST_BOOT
cat > /etc/systemd/system/shellroom.service <<'SERVICE'
[Unit]
Description=Shell Gate isolated workspace
After=local-fs.target dbus.service systemd-logind.service
Conflicts=getty@tty1.service
[Service]
Type=simple
ExecStartPre=/bin/mkdir -p /media/sg
ExecStartPre=/bin/sh -ec 'mountpoint -q /media/sg || mount -o ro /dev/vdb /media/sg'
ExecStart=/bin/bash /media/sg/install.sh
TimeoutStopSec=15
KillMode=control-group
[Install]
WantedBy=multi-user.target
SERVICE
for service in ssh.service ssh.socket apt-daily.timer apt-daily-upgrade.timer systemd-networkd-wait-online.service getty@tty1.service serial-getty@hvc0.service; do
    ln -sfn /dev/null "/etc/systemd/system/$service"
done
mkdir -p /etc/systemd/system/multi-user.target.wants
ln -sfn ../shellroom.service /etc/systemd/system/multi-user.target.wants/shellroom.service
touch /etc/cloud/cloud-init.disabled
sync
systemctl daemon-reload && systemctl --no-block start shellroom.service || systemctl reboot --no-block
echo SERVICE_REQUESTED
