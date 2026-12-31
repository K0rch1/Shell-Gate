#!/bin/bash
# Separate diagnostic for the owner of an already paired Mac. Never part of a normal build.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${SHELL_GATE_TEST_DEVICE:-0}" != 1 ]]; then
    echo 'This check needs a paired Mac, Internet and SHELL_GATE_TEST_DEVICE=1.' >&2
    exit 64
fi
base="${SHELL_DEMO_BUILD_DIR:-$PWD/.scratch}"
base="$(cd "$base" && pwd)"
out="$base/build/out"
lib="$out/Products/Release"
module="$out/Intermediates.noindex/GeneratedModuleMaps/SocketGuard.modulemap"
[[ -r "$module" && -f "$lib/GateCore.o" && -f "$lib/SocketGuard.o" ]] || {
    echo "Expected a release build using Swift Build on macOS." >&2
    exit 1
}
temp="$(mktemp -d "$base/route-audit.XXXXXX")"
trap 'rm -f "$temp/probe"; rmdir "$temp"' EXIT
swiftc -swift-version 6 -target arm64-apple-macosx14.0 -module-cache-path "$base/modules" -I "$lib" \
    -Xcc "-fmodule-map-file=$module" Tests/Transport/RouteLifetime.swift "$lib/GateCore.o" "$lib/SocketGuard.o" -o "$temp/probe"
"$temp/probe" Resources/PortGuard.sb
