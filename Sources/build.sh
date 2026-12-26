#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
target="$PWD/../Masa.app"
if [ "$#" -gt 0 ]; then target="$1"; fi
if [ -e "$target" ]; then
    printf '%s\n' "The output path already exists. Choose a different path for the new app." >&2
    exit 1
fi
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
app="$stage/Masa.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp Layout.pdf "$app/Contents/Resources/"
xcrun swiftc -swift-version 5 -parse-as-library Icon.swift -o "$stage/icon"
"$stage/icon" Layout.pdf "$app/Contents/Resources/Masa.icns"
for cpu in arm64 x86_64; do
    xcrun swiftc -O -swift-version 5 -parse-as-library -target "$cpu-apple-macosx13.0" \
        Filter.swift Transfer.swift OverlaySpace.swift Panel.swift Masa.swift -o "$stage/Masa-$cpu"
done
xcrun lipo -create "$stage/Masa-arm64" "$stage/Masa-x86_64" -output "$app/Contents/MacOS/Masa"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --all-architectures "$app"
mv "$app" "$target"
echo "$target"
