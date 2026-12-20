#!/bin/bash
# Builds the download: a universal SpotiBar.app (Apple silicon and Intel) for macOS 26 or later,
# zipped as dist/SpotiBar.zip. It is signed ad hoc, not notarized.
set -eu
cd "$(dirname "$0")"
app=dist/SpotiBar.app
rm -rf dist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/cache
cp Info.plist "$app/Contents/"
cp SpotiBar.icns spotify.applescript "$app/Contents/Resources/"
for arch in arm64 x86_64; do
  swiftc -swift-version 5 -parse-as-library -module-cache-path "$PWD/build/cache" -O \
    -target "$arch-apple-macos26.0" SpotiBar.swift -o "dist/SpotiBar-$arch"
done
lipo -create dist/SpotiBar-arm64 dist/SpotiBar-x86_64 -output "$app/Contents/MacOS/SpotiBar"
rm dist/SpotiBar-arm64 dist/SpotiBar-x86_64
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" dist/SpotiBar.zip
echo "Built dist/SpotiBar.zip"
