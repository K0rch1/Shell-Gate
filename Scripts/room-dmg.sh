#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
base="$(cd "${1:?Pass the build directory}" && pwd)"
stage="$(cat "$base/stage")"
dmg="$base/Shell-Gate-VM-0.9.2.dmg"
test ! -e "$dmg"
python3 -IB Tests/Virtual/release.py "$stage"
/usr/bin/hdiutil create -quiet -volname "Shell Gate VM" -srcfolder "$stage" -format UDZO -fs HFS+ "$dmg"
mount="$(mktemp -d "$base/check.XXXXXXXX")"
hdiutil verify "$dmg" >/dev/null
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg" >/dev/null
trap 'hdiutil detach "$mount" >/dev/null' EXIT
python3 -IB Tests/Virtual/release.py "$mount"
diff -qr "$stage/Shell Gate VM.app" "$mount/Shell Gate VM.app"
(cd "$base" && shasum -a 256 "$(basename "$dmg")" > SHA256SUMS && cat SHA256SUMS)
