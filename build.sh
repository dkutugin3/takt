#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="${1:-$PWD/build}"
mkdir -p "$build"
build="$(cd "$build" && pwd)"
app="$build/Takt.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
flags=(-swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$build/modules")
if [[ ! -f "$build/Takt.icns" || Tools/Icon.swift -nt "$build/Takt.icns" ]]; then
    swiftc "${flags[@]}" Tools/Icon.swift -o "$build/makeicon"
    "$build/makeicon" "$build/Takt.iconset"
    iconutil -c icns -o "$build/Takt.icns" "$build/Takt.iconset"
fi
swiftc "${flags[@]}" -Osize -whole-module-optimization -import-objc-header Sources/ProcessAccess.h -module-name Takt Sources/*.swift -o "$build/Takt"
plutil -lint Info.plist
cp Info.plist "$app/Contents/"
cp "$build/Takt.icns" "$app/Contents/Resources/"
cp "$build/Takt" "$app/Contents/MacOS/"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
echo "$app"
