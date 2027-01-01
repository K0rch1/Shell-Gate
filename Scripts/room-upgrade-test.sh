#!/bin/bash
# Supply the unmodified 0.7 installer media. Never use the Mac's installed workspace here.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
base="$(cd "$1" && pwd)"
dir="$base/upgrade-lab"
test ! -e "$dir"
test -f "$base/original.iso"
mkdir -m 700 "$dir"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$base/fast" -I "$base/lib" Sources/ShellRoom/{Startup,Layout,VSocket,Room,Workspace}.swift Tests/Virtual/Upgrade.swift "$base/lib/core.o" "$base/lib/sock.o" -o "$base/upgrade"
codesign --force --sign - --entitlements Resources/Room.entitlements "$base/upgrade"
tar -xSf "$base/base.tar.xz" -C "$dir" disk.raw
python3 -IB -c 'import os,sys;os.truncate(sys.argv[1],10*1024**3);os.chmod(sys.argv[1],0o600)' "$dir/disk.raw"
disk_id="$(stat -f %i "$dir/disk.raw")"
"$base/upgrade" "$dir" "$base/original.iso"
samekey="$(shasum -a 256 "$dir/keyring.secret" | cut -d' ' -f1)"
"$base/upgrade" "$dir" "$base/seed.iso"
test "$disk_id" = "$(stat -f %i "$dir/disk.raw")"
test "$samekey" = "$(shasum -a 256 "$dir/keyring.secret" | cut -d' ' -f1)"
echo "PASS 0.7 guest -> 0.9.1 media, same disk and keyring file"
