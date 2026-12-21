#!/bin/bash
# Build in isolation with just the package and source, not an FDL checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cp latex/reviewdesk.sty examples/quickstart.tex "$tmp/"
export SOURCE_DATE_EPOCH=1767225600
engine=${ENGINE:-tectonic}
case "$engine" in
    tectonic) (cd "$tmp" && tectonic --untrusted -Z deterministic-mode "$@" quickstart.tex) ;;
    pdflatex|lualatex|xelatex) (cd "$tmp" && "$engine" -halt-on-error -no-shell-escape -interaction=nonstopmode quickstart.tex) ;;
    *) echo "Unknown engine: $engine" >&2; exit 2 ;;
esac
mkdir -p .build
cp "$tmp/quickstart.pdf" .build/quickstart.pdf
