#!/bin/bash
# A powered-off disposable 0.9.0 guest is required. Never accept the production disk.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
base="$(cd "$1" && pwd)"
sample="$base/stand-previous"
test -f "$sample/disk.raw" && test ! -L "$sample" && test ! -L "$sample/disk.raw"
work="$(mktemp -d "$base/stop-window.XXXXXXXX")"
probe="$work/Shutdown QA.app"
mkdir -p "$probe/Contents/"{MacOS,Resources}
cp Resources/Room.plist "$probe/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string local.shellgate.stoptest "$probe/Contents/Info.plist"
cp -c "$base/"{linux,initrd,seed.iso,base.tar.xz} Resources/PortGuard.sb "$probe/Contents/Resources/"
cat Sources/ShellRoom/RoomApp.swift Tests/Virtual/StopWindow.swift > "$work/App.swift"
swiftc -D WINDOW_TEST -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$base/fast" -I "$base/lib" Sources/ShellRoom/{Startup,ReportWindow,Room,Layout,VSocket,Workspace}.swift "$work/App.swift" Tests/Virtual/ScreenProbe.swift "$base/Hashes.swift" "$base/lib/core.o" "$base/lib/sock.o" -o "$probe/Contents/MacOS/ShellRoom"
codesign --force --sign - --timestamp=none --entitlements Resources/Room.entitlements "$probe"
for option in --late --retry --quit-test --disk-test;do
    dest="$(mktemp -d "$base/stop-lab-XXXXXXXX")"
    cp -c "$sample"/{disk.raw,boot.efi,keyring.secret} "$dest/"
    "$probe/Contents/MacOS/ShellRoom" "$dest" "$option" > "$work/$option.log" 2>&1
    grep '^PASS' "$work/$option.log"
    if [ "$option" = --disk-test ];then
        grep -q 'PASS D06 no second writer' "$work/$option.log"
        grep -q 'PASS D06 survived V05, no boot or retry' "$work/$option.log"
    else
        grep -q 'PASS V02 no second writer' "$work/$option.log"
    fi
    if grep -q 'FAIL' "$work/$option.log"; then exit 3;fi
    cmp "$sample/keyring.secret" "$dest/keyring.secret"
    case "$option" in
        --late) grep -q 'PASS confirmed delayed shutdown' "$work/$option.log";;
        --retry) grep -q 'PASS confirmed stop, exactly one EFI restart' "$work/$option.log";;
        --quit-test) grep -q 'PASS quit cancels retry' "$work/$option.log"
            ! grep -q 'Повторный запуск' "$dest/Diagnostics/Latest.txt";;
    esac
done
