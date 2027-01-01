#!/bin/bash
set -euo pipefail
cd /var/cache/sg
name=claude-desktop_20.12914.0_arm64.deb
expected=af7de212e15b2a93118597d3c046428ec3433d68395f4643a5fcb0294fe0db14
url="https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/claude-desktop/$name"
if [ -e "$name" ] && [ "$(stat -c %s "$name")" -ge 190755868 ]; then
    if ! echo "$expected  $name" | sha256sum -c --quiet;then rm -f "$name";fi
fi
if [ ! -e "$name" ] || [ "$(stat -c %s "$name")" -lt 190755868 ];then
    echo GET_PACKAGE
    if http=$(curl -qfsS --proxy http://127.0.0.1:8765 --noproxy '' --proto '=https' --connect-timeout 16 --max-time 780 --retry 2 --max-filesize 190755868 --write-out '%{response_code}' -C - "$url" -o "$name");then
        :
    else
        status=$?
        # A socket can close before the control heartbeat announces HOLD.
        # Only an unsupported range invalidates a partial download.
        if [ "$status" -eq 33 ] || [ "$http" = 416 ];then rm -f "$name";fi
        exit 1
    fi
fi
echo "$expected  $name" | sha256sum -c --quiet || exit 71
echo CHECKED_PACKAGE
if ! dpkg -i "$name" > /run/sg-desktop.log 2>&1;then tail -n 20 /run/sg-desktop.log;exit 72;fi
test "$(dpkg-query -W -f='${Version}' claude-desktop)" = 20.12914.0 || exit 72
rm -f "$name"
echo INSTALLED_PACKAGE
