#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=build/SpotiBar.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp SpotiBar.icns "$app/Contents/Resources/"
rm -f "$app/Contents/Resources/spotify.scpt"
cp spotify.applescript "$app/Contents/Resources/"
swiftc -swift-version 5 -parse-as-library -module-cache-path "$PWD/build/cache" -O SpotiBar.swift -o "$app/Contents/MacOS/SpotiBar"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
