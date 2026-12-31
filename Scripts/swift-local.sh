#!/bin/bash
# Keep build files and toolchain caches inside the chosen scratch directory.
set -eu
cd "$(dirname "$0")/.."
base="${SHELL_DEMO_BUILD_DIR:-$PWD/.scratch}"
mkdir -p "$base"
base="$(cd "$base" && pwd)"
export CLANG_MODULE_CACHE_PATH="$base/modules"
export SWIFTPM_MODULECACHE_OVERRIDE="$base/modules"
export SWIFT_MODULECACHE_PATH="$base/modules"
commandName="$1"
shift
if [[ "$commandName" == test ]]; then
    plugins="$(dirname "$(xcrun -f swiftc)")/../lib/swift/host/plugins/testing"
    if [[ -f "$plugins/libTestingMacros.dylib" ]]; then
        set -- --disable-xctest -Xswiftc -plugin-path -Xswiftc "$(cd "$plugins" && pwd -P)" "$@"
    fi
fi
if [[ "${SHELL_DEMO_NESTED:-0}" == 1 ]]; then
    # SwiftPM cannot nest sandbox-exec inside some development containers.
    set -- --disable-sandbox -debug-info-format none "$@"
fi
set -- "$commandName" --cache-path "$base/swift-cache" --config-path "$base/config" --security-path "$base/security" --scratch-path "$base/build" --manifest-cache local "$@"
# Some upgraded CLT installations retain a 5.10 private interface alongside
# the 6.x public one. Use the matching interface for the manifest only.
api="$(dirname "$(xcrun -f swiftc)")/../lib/swift/pm/ManifestAPI/PackageDescription.swiftmodule"
if [[ -d "$api" ]]; then
    interface="$(cd "$api" && pwd -P)/$(uname -m)-apple-macos"
    if grep -q 'Apple Swift version 5\.10' "$interface.private.swiftinterface" 2>/dev/null &&
       grep -q 'Apple Swift version 6\.' "$interface.swiftinterface" 2>/dev/null; then
        /usr/bin/python3 -B - "$interface" "$base/manifest-overlay.json" <<'PY'
import json, sys
prefix, output = sys.argv[1:]
with open(output, "w") as file:
    json.dump({"version": 0, "roots": [{"type": "file", "name": prefix + ".private.swiftinterface",
              "external-contents": prefix + ".swiftinterface"}]}, file)
PY
        set -- "$@" -Xbuild-tools-swiftc -vfsoverlay -Xbuild-tools-swiftc "$base/manifest-overlay.json"
    fi
fi
exec /usr/bin/swift "$@"
