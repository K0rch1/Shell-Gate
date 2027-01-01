#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
base="$(cd "$1" && pwd)"
dir="$(mktemp -d "$base/screen.XXXXXXXX")"
probe="$dir/Setup Test.app"
mkdir -p "$probe/Contents/MacOS"
cp Resources/Room.plist "$probe/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string local.shellgate.screentest "$probe/Contents/Info.plist"
swiftc -D WINDOW_TEST -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$base/fast" -I "$base/lib" Sources/ShellRoom/*.swift Tests/Virtual/{WindowProbe,ScreenProbe}.swift "$base/Hashes.swift" "$base/lib/core.o" "$base/lib/sock.o" -o "$probe/Contents/MacOS/ShellRoom"
codesign --force --sign - --timestamp=none "$probe"
echo "$dir" > "$base/screen-dir"
"$probe/Contents/MacOS/ShellRoom" "$dir" --screens
