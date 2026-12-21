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
# Askpass stub exists only inside this temporary test bundle. It has no UI,
# receives no user input, and knows only the disposable fixture passphrase.
ssh-keygen -q -t ed25519 -N 'disposable-test-only' -f "$tmp/reviewer" -C synthetic
ssh-keygen -lf "$tmp/reviewer.pub" | awk '{print $2}' > "$tmp/fingerprint"
cat >"$bin/ReviewPrompt" <<'MOCK'
#!/bin/sh
printf '%s\n' 'disposable-test-only'
MOCK
chmod 700 "$bin/ReviewPrompt"
xcrun swiftc viewer/Review.swift tests/Checks.swift -o "$bin/ReviewDesk"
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
xcrun swiftc -swift-version 5 -D REVIEWDESK_TEST viewer/Review.swift viewer/Desk.swift tests/Navigation.swift -o "$tmp/navigation"
"$tmp/navigation"
bash scripts/build.sh "$tmp/ReviewDesk.app"
