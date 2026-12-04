#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
trap 'if [[ -t 0 ]]; then read -r -p "Press Return to finish. " _ || true; fi' EXIT
[[ $(uname -s) == Darwin ]] || { echo 'This action requires macOS.' >&2; exit 1; }
bash build.sh
stage=$(mktemp -d "$PWD/build/.image.XXXXXXXX")
trap 'result=$?; rm -rf "$stage"; if [[ -t 0 ]]; then read -r -p "Press Return to finish. " _ || true; fi; exit "$result"' EXIT
mkdir "$stage/contents"
ditto "$PWD/build/Window Drag.app" "$stage/contents/Window Drag.app"
ln -s /Applications "$stage/contents/Applications"
hdiutil create -quiet -volname 'Window Drag' -srcfolder "$stage/contents" -format UDZO "$stage/Window Drag.dmg"
hdiutil verify "$stage/Window Drag.dmg"
target="$PWD/build/Window Drag.dmg"
if [[ -e "$target" ]]; then
    echo "An image already exists at $target. Move it aside if you want a fresh one."
    exit 1
fi
mv "$stage/Window Drag.dmg" "$target"
echo "Built and verified: $target"
open "$target"
