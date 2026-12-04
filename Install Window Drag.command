#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
finish() {
    local result="$1"; trap - EXIT
    if ((result)); then
        printf '\nInstall did not finish (exit %s). See the reason above.\n' "$result"
        if [[ -t 0 ]]; then read -r -p 'Press Return to close this error. ' _ || true; fi
    fi
    exit "$result"
}
trap 'finish "$?"' EXIT
[[ $(uname -s) == Darwin ]] || { echo 'This installer requires macOS.' >&2; exit 1; }
id_expected=local.windowdrag.preview
target="/Applications/Window Drag.app"
[[ ! -L "$target" ]] || { echo 'Target is a symbolic link. No change made.' >&2; exit 1; }
if [[ -e "$target" ]]; then
    existing=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$target/Contents/Info.plist")
    [[ "$existing" == "$id_expected" ]] || { echo 'An unrelated Window Drag.app already exists. No change made.' >&2; exit 1; }
fi
bash build.sh
if [[ ! -w /Applications ]]; then
    echo 'No write access to /Applications. Showing the compiled app in Finder.'
    echo 'If permitted, drag it to Applications in Finder; otherwise stop.'
    open -R "$PWD/build/Window Drag.app"
    exit 1
fi
stage=$(mktemp -d "/Applications/.windowdrag-stage.XXXXXXXX")
trap 'result=$?; rm -rf "$stage"; finish "$result"' EXIT
ditto "$PWD/build/Window Drag.app" "$stage/Window Drag.app"
codesign --verify --strict "$stage/Window Drag.app"
# Stop only a process whose executable path is the exact installed app.
# If a path cannot be verified, leave the process alone and ask for a normal quit.
if pgrep -x -u "$(id -u)" WindowDrag >/dev/null; then
    while IFS= read -r pid; do
        [[ "$pid" =~ ^[0-9]+$ ]] || continue
        running=$(ps -p "$pid" -o comm= 2>/dev/null || true)
        if [[ "$running" == "$target/Contents/MacOS/WindowDrag" ]]; then kill -TERM "$pid"; fi
    done < <(pgrep -x -u "$(id -u)" WindowDrag || true)
    for attempt in {1..20}; do
        pgrep -x -u "$(id -u)" WindowDrag >/dev/null || break
        sleep 0.15
    done
    if pgrep -x -u "$(id -u)" WindowDrag >/dev/null; then
        echo 'A Window Drag process is still running (possibly the sandbox test). Quit it and retry. No app was replaced.' >&2
        exit 1
    fi
fi
backup=""
if [[ -e "$target" ]]; then
    mkdir -p "$HOME/Library/Application Support/Window Drag/Backups"
    backup_dir=$(mktemp -d "$HOME/Library/Application Support/Window Drag/Backups/Previous.XXXXXXXX")
    backup="$backup_dir/Window Drag.app"
    ditto "$target" "$backup"
    codesign --verify --strict "$backup"
    mv "$target" "$stage/prior.app"
fi
if ! mv "$stage/Window Drag.app" "$target" || ! codesign --verify --strict "$target"; then
    if [[ -e "$target" ]]; then mv "$target" "$stage/failed.app"; fi
    if [[ -e "$stage/prior.app" ]]; then mv "$stage/prior.app" "$target"; fi
    echo 'Install failed. Prior app restored if present.' >&2; exit 1
fi
printf 'Installed: %s\n' "$target"
if [[ -n "$backup" ]]; then printf 'Previous Window Drag: %s\n' "$backup"; fi
open "$target"
