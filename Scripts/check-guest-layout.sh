#!/bin/bash
# Run only the offline configuration test. No VM, guests or network access.
set -euo pipefail
cd "$(dirname "$0")/.."
src="$PWD/Tests/Transport/GuestLayout.swift"
test "$(uname -m)" = arm64 || { echo 'Apple Silicon is required for this test'; exit 64; }
tmp="$(mktemp -d "${TMPDIR:-/private/tmp}/layout-test.XXXXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
cat >settings.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict><key>com.apple.security.virtualization</key><true/></dict>
</plist>
PLIST
cache="${SHELL_DEMO_BUILD_DIR:-$tmp}/modules"
/usr/bin/xcrun swiftc -swift-version 6 -target arm64-apple-macosx14.0 -module-cache-path "$cache" "$src" -o check
/usr/bin/codesign --force --sign - --entitlements settings.plist check
/usr/bin/codesign --verify --strict check
./check
