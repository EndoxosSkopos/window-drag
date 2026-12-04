#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -s) == Darwin ]] || { echo 'Window Drag must be compiled on macOS.' >&2; exit 1; }
[[ $# -eq 0 ]] || { echo 'Use build.sh with no arguments.' >&2; exit 2; }
command -v xcrun >/dev/null
xcrun --find swiftc >/dev/null
export MACOSX_DEPLOYMENT_TARGET=13.0
mkdir -p build
stage=$(mktemp -d "$PWD/build/.stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
name="Window Drag"
app="$stage/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/AppIcon.iconset"
cp Info.plist "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set CFBundleName $name" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set CFBundleDisplayName $name" "$app/Contents/Info.plist"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        px=$((size * scale))
        suffix=""
        if [[ "$scale" == 2 ]]; then suffix="@2x"; fi
        sips -z "$px" "$px" Assets/WindowDrag.png --out "$stage/AppIcon.iconset/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$stage/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
xcrun swiftc -swift-version 5 -framework CoreGraphics DragGeometry.swift TitleBandPolicy.swift Tests/GeometryChecks.swift -o "$stage/geometry-checks"
"$stage/geometry-checks"
xcrun swiftc -swift-version 5 -O -framework AppKit -framework CoreGraphics -framework ApplicationServices -framework QuartzCore -framework ServiceManagement DragGeometry.swift TitleBandPolicy.swift TitleDrag.swift main.swift -o "$app/Contents/MacOS/WindowDrag"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
output="$PWD/build/$name.app"
# Build and verify before replacing a previous local build.
if [[ -e "$output" ]]; then mv "$output" "$stage/previous.app"; fi
if ! mv "$app" "$output"; then
    if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$output"; fi
    exit 1
fi
printf 'Built and verified: %s\n' "$output"
