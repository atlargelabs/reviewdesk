#!/bin/bash
# Headless macOS integration. This never installs a viewer or uses a human key.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
bin="$tmp/Test.app/Contents/MacOS"
mkdir -p "$bin"
touch "$tmp/test-only"
cp viewer/Info.plist "$tmp/Test.app/Contents/"
# Exercise the real pipe-based creation helper. Stub only the separate,
# interactive unlock prompt, using the disposable fixture passphrase.
ssh-keygen -q -t ed25519 -N 'disposable-test-only' -f "$tmp/reviewer" -C synthetic
ssh-keygen -lf "$tmp/reviewer.pub" | awk '{print $2}' > "$tmp/fingerprint"
xcrun swiftc -parse-as-library viewer/Prompt.swift -o "$bin/KeyPrompt"
cat >"$bin/ReviewPrompt" <<'MOCK'
#!/bin/sh
if [ "${REVIEWDESK_KEYGEN_PIPE:-}" = 1 ]; then exec "${0%/*}/KeyPrompt"; fi
printf '%s\n' 'disposable-test-only'
MOCK
chmod 700 "$bin/ReviewPrompt"
xcrun swiftc viewer/Review.swift viewer/Keys.swift tests/Checks.swift -o "$bin/ReviewDesk"
"$bin/ReviewDesk" "$tmp" "${1:-examples/quickstart.pdf}" ${2:+"$2"}
# Independently verify both byte grammars with stock OpenSSH, not the app.
printf 'fdl-reviewer,reviewdesk-reviewer %s\n' "$(cat "$tmp/reviewer.pub")" > "$tmp/allowed"
ssh-keygen -Y verify -f "$tmp/allowed" -I reviewdesk-reviewer -n reviewdesk-answer-v1 \
  -s "$tmp/documents/test.review/receipts/TEST-99.sig" <<'PACKET'
ReviewDesk / answer approval v1
Document: test.review
ID: TEST-99
Question (10 UTF-8 bytes):
Test only?

I approve the answer (4 UTF-8 bytes):
Yes.
PACKET
ssh-keygen -Y verify -f "$tmp/allowed" -I fdl-reviewer -n fdl-tnn-answer-v1 \
  -s "$tmp/receipts/TEST-99.sig" <<'PACKET'
FDL / Ternary neural networks / answer approval v1
I approve the following question and answer: TEST-99

\ResearchQuestion{TEST-99}{Is this a synthetic fixture?}{%
Yes, only for testing.
}% TEST-99
PACKET
xcrun swiftc -swift-version 5 -D REVIEWDESK_TEST viewer/Review.swift viewer/Keys.swift viewer/Desk.swift tests/Navigation.swift -o "$tmp/navigation"
"$tmp/navigation" "$tmp"
# Installation requires no answers, opens nothing, and leaves keys untouched.
install_home="$tmp/install home"
app="$install_home/Applications/ReviewDesk.app"
HOME="$install_home" bash Install.command </dev/null
[[ -d "$app" && ! -e "$install_home/.reviewdesk" ]]
touch "$app/old-bundle-marker"
mkdir "$install_home/.reviewdesk"
printf 'preserved\n' > "$install_home/.reviewdesk/test-only"
HOME="$install_home" bash Install.command </dev/null
[[ -d "$app" && ! -e "$app/old-bundle-marker" ]]
[[ $(ls -A "$install_home/.reviewdesk") == test-only && $(cat "$install_home/.reviewdesk/test-only") == preserved ]]
/usr/bin/codesign --verify --deep --strict "$app"
