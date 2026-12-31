#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
app="$tmp/潮汐岛.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/Tide.iconset"
swift Tools/Icon.swift "$tmp/Tide.iconset"
iconutil -c icns "$tmp/Tide.iconset" -o "$app/Contents/Resources/Tide.icns"
./swift-build.sh -O Sources/*.swift -o "$app/Contents/MacOS/Tide"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
dest="${TIDE_OUTPUT:-$PWD}/潮汐岛.app"
if [[ -e "$dest" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist" 2>/dev/null || true)" != local.tide.island ]]; then
    echo "该目录已有其他同名应用，未覆盖。" >&2
    exit 1
fi
ditto --noextattr "$app" "$dest"
codesign --verify "$dest"
echo "$dest"
