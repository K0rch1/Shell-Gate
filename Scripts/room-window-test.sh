#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
base="$(cd "${1:?Pass a build folder}" && pwd)"
dir="$base/lab-run"
args=()
if [[ "${2:-}" == --fresh ]];then
    dir="$base/first-launch"
    test ! -e "$dir"
    mkdir -m 700 "$dir"
elif [[ "${2:-}" == --interrupt ]];then
    dir="$base/first-launch"
    test -f "$dir/disk.raw"
    args+=(--interrupt)
else
    test -f "$dir/disk.raw"
fi
probe="$(mktemp -d "$base/qa.XXXXXXXX")/Shell Gate UI Test.app"
cp -Rc "$(cat "$base/stage")/Shell Gate VM.app" "$probe"
plutil -replace CFBundleIdentifier -string local.shellgate.uitest "$probe/Contents/Info.plist"
swiftc -D WINDOW_TEST -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$base/fast" -I "$base/lib" Sources/ShellRoom/*.swift Tests/Virtual/{WindowProbe,ScreenProbe}.swift "$base/Hashes.swift" "$base/lib/core.o" "$base/lib/sock.o" -o "$probe/Contents/MacOS/ShellRoom"
codesign --force --sign - --timestamp=none --entitlements Resources/Room.entitlements "$probe"
"$probe/Contents/MacOS/ShellRoom" "$dir" ${args[@]+"${args[@]}"} >"$base/macui.log" 2>&1
python3 -IB Tests/Virtual/macui.py "$base/macui.log" ${args[@]+"${args[@]}"}
