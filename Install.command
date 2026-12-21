#!/bin/bash
# Build and install locally. No demo, key setup or administrator privileges.
set -euo pipefail
umask 077
cd "$(dirname "$0")"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
applications="$HOME/Applications"
app="$applications/ReviewDesk.app"
if [[ -e "$app" || -L "$app" ]]; then
    if [[ -L "$app" || $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null) != $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' viewer/Info.plist) ]]; then
        echo "Not replacing an unrecognized app at $app" >&2
        exit 1
    fi
fi
mkdir -p "$applications"
work=$(mktemp -d "$applications/.ReviewDesk-install.XXXXXX")
backup="$work/Previous.app"
installed=0
cleanup() {
    if [[ -e "$backup" && "$installed" == 0 ]]; then
        if [[ -e "$app" || -L "$app" ]] || ! mv "$backup" "$app"; then
            printf 'The previous app is still at %s\n' "$backup" >&2
            return
        fi
    fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
bash scripts/build.sh "$work/ReviewDesk.app"
if [[ -e "$app" ]]; then mv "$app" "$backup"; fi
mv "$work/ReviewDesk.app" "$app"
installed=1
printf 'Installed: %s\nOpen ReviewDesk to read a PDF or create a key in the Reviewer Keys menu.\n' "$app"
