#!/bin/bash
# Compile offline. Does not create or access any review key.
set -euo pipefail
cd "$(dirname "$0")/../viewer"
out=${1:?Pass an absolute destination ending in .app}
[[ "$out" == /*.app && ! -e "$out" ]] || { echo 'Choose a new absolute .app path.'; exit 1; }
export MACOSX_DEPLOYMENT_TARGET=14.0
bin="$out/Contents/MacOS"
mkdir -p "$bin"
cp Info.plist "$out/Contents/"
xcrun swiftc -swift-version 5 -O -parse-as-library Prompt.swift -o "$bin/ReviewPrompt"
xcrun swiftc -swift-version 5 -O Review.swift Keys.swift Desk.swift -o "$bin/ReviewDesk"
/usr/bin/codesign --sign - --force "$bin/ReviewPrompt"
/usr/bin/codesign --sign - --force "$out"
/usr/bin/codesign --verify --deep --strict "$out"
