#!/bin/bash
# Prepare the exact public packages for this version. No device credentials.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
src="$PWD"
base="${1:?Choose a private build folder}"
mkdir -p "$base"
cd "$base"
verified_base() {
    test -f "$1" && [ "$(shasum -a 256 "$1"|cut -d ' ' -f1)" = f7bb4a4748776dbae713b6a8e069ce8ffb0b173be79282b0f8eb716b65520b78 ]
}
if ! verified_base base.tar.xz;then
    for path in 20261231-2709/debian-13-generic-arm64-20261231-2709.tar.xz latest/debian-13-generic-arm64.tar.xz;do
        if curl -qfsS --proto '=https' --retry 2 --max-time 900 "https://cloud.debian.org/images/cloud/trixie/$path" -o image.tmp && verified_base image.tmp;then
            mv image.tmp base.tar.xz
            break
        fi
    done
    verified_base base.tar.xz || { echo 'Pinned Debian image unavailable'; exit 1; }
fi
cp "$src/Resources/Repository/"claude-* .
python3 -IB "$src/Tests/Virtual/metadata.py" .
python3 -IB "$src/Scripts/guest-download.py" --locked
python3 -IB "$src/Scripts/room-seed.py"
