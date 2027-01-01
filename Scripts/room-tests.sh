#!/bin/bash
# Build the local probes using the same sources as the VM application.
set -euo pipefail
cd "$(dirname "$0")/.."
base="$(cd "${1:?Prepared build directory required}" && pwd)"
src="$PWD"
for file in Guest/*.sh Scripts/room-*.sh;do bash -n "$file";done
for t in portal gueststate download observe;do python3 -IB "Tests/Virtual/$t.py";done
python3 -IB Tests/Virtual/metadata.py "$base"
opts=(-swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$base/fast" -I "$base/lib")
for item in Diagnostics Recovery Panic BeforeReady; do
    files=(Sources/ShellRoom/Startup.swift)
    if [ "$item" = BeforeReady ];then
        files+=(Sources/ShellRoom/{Layout,VSocket,Room,Workspace}.swift "$base/lib/core.o" "$base/lib/sock.o")
    fi
    swiftc "${opts[@]}" "${files[@]}" "Tests/Virtual/$item.swift" -o "$base/test-$item"
    "$base/test-$item"
done
for item in guard Disk Secret Probe;do
    files=(Sources/ShellRoom/Layout.swift)
    if [ "$item" = Disk ] || [ "$item" = Secret ];then files+=(Sources/ShellRoom/Workspace.swift);fi
    swiftc "${opts[@]}" "${files[@]}" "Tests/Virtual/$item.swift" -o "$base/test-$item"
    if [ "$item" = guard ];then
        codesign --force --sign - --entitlements Resources/Room.entitlements "$base/test-$item"
    fi
    if [ "$item" = Probe ];then
        python3 -IB Tests/Virtual/assets.py "$base/test-$item"
    else
        "$base/test-$item"
    fi
done
if [ "${2:-}" != --vm ];then exit 0;fi
# Only use an explicitly requested disposable clean disk. Never boot the user's disk here.
test ! -e "$base/lab-run"
mkdir -m 700 "$base/lab-run"
swiftc "${opts[@]}" Sources/ShellRoom/{Layout,VSocket,Room,Workspace,Startup}.swift Tests/Virtual/Exercise.swift "$base/lib/core.o" "$base/lib/sock.o" -o "$base/test-Exercise"
codesign --force --sign - --entitlements Resources/Room.entitlements "$base/test-Exercise"
tar -xSf "$base/base.tar.xz" -C "$base/lab-run" disk.raw
python3 -IB -c 'import sys,os;os.truncate(sys.argv[1],10*1024**3)' "$base/lab-run/disk.raw"
for round in 1 2;do
    log="$base/lab-run/boot-$round.log"
    args=(--online --desktop --live --prompts)
    if [ "$round" = 2 ];then args+=(--again);fi
    "$base/test-Exercise" "$base/lab-run" "$base/seed.iso" "$src/Resources/PortGuard.sb" > "$log" 2>&1
    python3 -IB Tests/Virtual/accept.py "$log" "${args[@]}"
done
