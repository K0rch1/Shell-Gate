#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export SHELL_DEMO_BUILD_DIR="${SHELL_DEMO_BUILD_DIR:-$PWD/.scratch}"
label="Shell for Claude Demo"
binary=ShellForClaude
metadata=Resources/Info.plist
name=Shell-for-Claude-Demo
if [[ "${1:-}" == "--gate" ]]; then
    shift
    label="Shell Gate"
    binary=ShellGate
    metadata=Resources/Gate.plist
    name=Shell-Gate-0.6.0
fi
bash Scripts/swift-local.sh test -c release
bash Scripts/swift-local.sh build -c release
bin="$(bash Scripts/swift-local.sh build -c release --show-bin-path | tail -1)"
# Synced folders can attach Finder metadata to app bundles during signing.
# Stage only the bundle and its containers in a private temporary folder.
stage="$(mktemp -d "${TMPDIR:-/private/tmp}/shell-demo.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
assets="$SHELL_DEMO_BUILD_DIR/previews"
icons="$stage/Shell.iconset"
volume="$stage/volume"
app="$volume/$label.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons" "$assets"
"$bin/RenderDemo" "$assets"
if [[ "$binary" == ShellGate ]]; then
    "$bin/DrawGate" "$assets"
    cp Resources/PortGuard.sb "$app/Contents/Resources/PortGuard.sb"
    cp ThirdParty/SwiftTerm-LICENSE.txt "$app/Contents/Resources/"
    ln -s /Applications "$volume/Applications"
    cp Resources/FirstRun.txt "$volume/Первый запуск.txt"
fi
for width in 16 32 128 256 512; do
    for scale in 1 2; do
        pixels=$((width * scale))
        suffix=""
        if [[ $scale == 2 ]]; then suffix="@2x"; fi
        sips -z "$pixels" "$pixels" "$assets/Icon.png" --out "$icons/icon_${width}x${width}${suffix}.png" >/dev/null
    done
done
if ! iconutil -c icns "$icons" -o "$app/Contents/Resources/Shell.icns" 2>"$stage/iconutil.log"; then
    # Some build containers have no IconServices. Pack the same PNG payloads
    # directly, without changing the image bytes. Validate the dimensions.
    /usr/bin/python3 -B - "$icons" "$app/Contents/Resources/Shell.icns" <<'PY'
import pathlib, struct, sys
source = pathlib.Path(sys.argv[1])
def chunk(kind, payload):
    return struct.pack(">4sI", kind, 8 + len(payload)) + payload
data = []
for tag, width, scale in [
    (b"icp4",16,1), (b"ic11",16,2), (b"icp5",32,1), (b"ic12",32,2),
    (b"ic07",128,1), (b"ic13",128,2), (b"ic08",256,1), (b"ic14",256,2),
    (b"ic09",512,1), (b"ic10",512,2)
]:
    suffix = "@2x" if scale == 2 else ""
    payload = (source / f"icon_{width}x{width}{suffix}.png").read_bytes()
    assert payload[:8] == b"\x89PNG\r\n\x1a\n"
    assert struct.unpack(">II", payload[16:24]) == (width*scale, width*scale)
    data.append(chunk(tag, payload))
pathlib.Path(sys.argv[2]).write_bytes(chunk(b"icns", b"".join(data)))
PY
fi
install -m 755 "$bin/$binary" "$app/Contents/MacOS/$binary"
cp "$metadata" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
out="$SHELL_DEMO_BUILD_DIR/dist"
mkdir -p "$out"
ditto -c -k --keepParent "$app" "$stage/$name.zip"
ditto -x -k "$stage/$name.zip" "$stage/check"
codesign --verify --strict --verbose=2 "$stage/check/$(basename "$app")"
mv "$stage/$name.zip" "$out/$name.zip"
if [[ "${1:-}" != "--zip-only" ]]; then
    hdiutil create -volname "$label" -srcfolder "$volume" -format UDZO -fs HFS+ "$stage/$name.dmg"
    hdiutil verify "$stage/$name.dmg"
    mv "$stage/$name.dmg" "$out/$name.dmg"
fi
echo "Output: $out"
