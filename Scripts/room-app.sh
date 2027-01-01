#!/bin/bash
# Standalone Apple Silicon build. Use a private working directory outside iCloud.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$(uname -m)" = arm64 ]
base="$(cd "${1:?Pass a prepared build directory}" && pwd)"
umask 077
mkdir -p "$base/fast" "$base/lib"
target=arm64-apple-macosx14.0
if [ "${ROOM_REUSE_CORE:-0}" != 1 ]; then
    clang -arch arm64 -mmacosx-version-min=14.0 -c Sources/SocketGuard/SocketGuard.c -ISources/SocketGuard/include -o "$base/lib/sock.o"
    printf 'module SocketGuard {\n umbrella header "%s"\n export *\n}\n' "$PWD/Sources/SocketGuard/include/SocketGuard.h" > "$base/lib/module.modulemap"
    swiftc -swift-version 6 -parse-as-library -target "$target" -module-cache-path "$base/fast" -O -whole-module-optimization -emit-object -emit-module -emit-module-path "$base/lib/GateCore.swiftmodule" -module-name GateCore -I "$base/lib" Sources/GateCore/*.swift -o "$base/lib/core.o"
fi
sha() { shasum -a 256 "$1" | cut -d ' ' -f1; }
expected=f7bb4a4748776dbae713b6a8e069ce8ffb0b173be79282b0f8eb716b65520b78
[ "$(sha "$base/base.tar.xz")" = "$expected" ]
python3 -IB Scripts/room-kernel.py "$base"
cat > "$base/Hashes.swift" <<SWIFT
enum Hashes {
    static let seed="$(sha "$base/seed.iso")"
    static let rules="$(sha Resources/PortGuard.sb)"
    static let base="$expected"
}
SWIFT
swiftc -O -whole-module-optimization -swift-version 5 -target "$target" -module-cache-path "$base/fast" -I "$base/lib" Sources/ShellRoom/*.swift "$base/Hashes.swift" "$base/lib/core.o" "$base/lib/sock.o" -o "$base/Room"
stage="$(mktemp -d "$base/publish.XXXXXXXX")"
app="$stage/Shell Gate VM.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$base/Room" "$app/Contents/MacOS/ShellRoom"
cp Resources/Room.plist "$app/Contents/Info.plist"
cp -c Resources/Room.icns "$app/Contents/Resources/Shell.icns"
cp -c Resources/PortGuard.sb "$base/seed.iso" "$base/base.tar.xz" "$base/linux" "$base/initrd" "$app/Contents/Resources/"
cp Resources/VM.txt "$stage/Первый запуск.txt"
cp wiki/AGENT-VM.md "$stage/Для агента.md"
cp wiki/AGENT-VM.md "$app/Contents/Resources/"
ln -s /Applications "$stage/Applications"
chmod -R u+rwX,go+rX "$app"
chmod 644 "$stage/Первый запуск.txt" "$stage/Для агента.md"
xattr -d -r com.apple.FinderInfo "$app" 2>/dev/null || true
codesign --force --sign - --timestamp=none --entitlements Resources/Room.entitlements "$app"
python3 -IB Tests/Virtual/release.py "$stage"
echo "$stage" > "$base/stage"
echo "Staged $stage"
