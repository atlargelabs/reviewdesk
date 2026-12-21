#!/bin/bash
# Reviewer's Mac only. No download, no admin privileges, no signing during setup.
set -euo pipefail
umask 077
cd "$(dirname "$0")"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
folder="$HOME/.reviewdesk"
app="$HOME/Applications/ReviewDesk.app"
echo 'Build ReviewDesk locally and open the practice PDF.'
echo '  1  Try the reader without creating a signing key (default)'
echo '  2  Enable signing on this private reviewer Mac'
echo '  q  Quit'
read -r -p 'Choose [1/2/q]: ' answer
case "${answer:-1}" in
    1) ;;
    2) if [[ -e "$HOME/.fdl-review" && ! -e "$folder" ]]; then
        echo 'Existing FDL identity detected. See README → Upgrading before enabling signing.'; exit 1
       fi ;;
    *) exit 0 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ ! -e "$app" ]]; then
    bash scripts/build.sh "$tmp/ReviewDesk.app"
    mkdir -p "$HOME/Applications"
    mv "$tmp/ReviewDesk.app" "$app"
else
    echo 'Using installed app. To upgrade, quit and move the old .app aside first. Keep ~/.reviewdesk.'
fi
if [[ "$answer" == 2 ]]; then
    if [[ ! -e "$folder" ]]; then
        echo 'Choose a NEW nonempty passphrase, not your login or Git credentials.'
        ssh-keygen -t ed25519 -C 'ReviewDesk approval' -f "$tmp/reviewer"
        if ssh-keygen -y -P '' -f "$tmp/reviewer" >/dev/null 2>&1; then
            echo 'Empty passphrase: no key installed. Please start again.'; exit 1
        fi
        mkdir "$folder"
        mv "$tmp/reviewer" "$tmp/reviewer.pub" "$folder/"
        ssh-keygen -lf "$folder/reviewer.pub" | awk '{print $2}' > "$folder/fingerprint"
    fi
    [[ -s "$folder/reviewer" && -s "$folder/reviewer.pub" && -s "$folder/fingerprint" ]] || { echo 'Incomplete setup. Check your private key backup.'; exit 1; }
    echo 'Keep a separate record of this fingerprint:'
    ssh-keygen -lf "$folder/reviewer.pub"
fi
echo "Installed: $app"
open -a "$app" "$PWD/examples/quickstart.pdf"
