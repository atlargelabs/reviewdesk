# ReviewDesk

[![ReviewDesk checks](https://github.com/atlargelabs/reviewdesk/actions/workflows/ci.yml/badge.svg)](https://github.com/atlargelabs/reviewdesk/actions/workflows/ci.yml)

**Approve one answer, not an entire PDF revision.** Click an answer in a PDF, compare it with the text you would sign, and keep a local approval that survives unrelated edits and pagination changes. The native Mac viewer and LaTeX package work offline. A reader only needs the original PDF.

[Practice PDF](examples/quickstart.pdf) · [LaTeX source](examples/quickstart.tex) · [Package](latex/reviewdesk.sty) · [Protocol and trust model](PROTOCOL.md)

## Try it on your Mac

macOS 14 or later, recent Apple Command Line Tools (Swift 6 compiler), no TeX installation needed. Run `xcode-select --install` if the tools are missing. This is a local source build, not a notarized download. Inspect and trust the source **before** installing on your private reviewing Mac.

```sh
git clone https://github.com/atlargelabs/reviewdesk.git
cd reviewdesk
bash Install.command
```

You can also double-click **Install.command** in Finder. Press **Return** to try the viewer without creating a key. Setup builds `~/Applications/ReviewDesk.app` and opens the one-page practice PDF. It does not change your default PDF viewer.

1. Click **DEMO-01** to compare the typeset formula with the exact approval packet.
2. **DEMO-02** is intentionally wrong. Add a note and click **Copy issue**. Paste it where you want to report it. Nothing is submitted automatically.
3. **DEMO-03** is open. There's no sign button for an unanswered question.

**Ready to sign?** Run the installer again and choose **2**. Set a new nonempty review passphrase when OpenSSH asks. Save the public fingerprint separately and back up the private `~/.reviewdesk/` folder securely. The installer reuses an existing identity; option 1 does not disable an already configured key. Do not use a Git key, share your passphrase or install a signing identity on an assistant-controlled account.

Reopen the demo, choose **Review & sign DEMO-01**, check the ID and key fingerprint, confirm, then unlock your dedicated key. Reopen the PDF to see **Verified**. Use **Withdraw & copy** to undo that practice decision locally. Nothing is written into the PDF. This is not a PDF certificate signature.

For other documents, use **⌘O** or Finder → **Open With → ReviewDesk**. Use the original downloaded PDF, not a print-to-PDF copy. In Preview and most other viewers badge links just open this guide. The viewer also accepts the [FDL technical report](https://github.com/atlargelabs/fdl/blob/main/reports/technical-report.pdf) with its original per-answer protocol.

### Check an updated document

Open the new PDF. ReviewDesk checks your active receipts for that document. **Audit** repeats this on the open snapshot. **Issues** lists changes, missing IDs, invalid records and unsupported printed approval claims. **Copy issues** copies a summary. A valid approval can still be a human mistake: use **Verified** to find it, then **Withdraw & copy** to archive the record and share a correction. Withdrawal is local. Notify anyone who has an earlier copy.

### Upgrading

Quit ReviewDesk, move the old `.app` aside, and rerun the installer from a trusted revision. Keep the private folder. If upgrading from the original FDL prototype, back up `~/.fdl-review/` first. With both apps closed and **only if `~/.reviewdesk/` does not exist**, rename the original private folder to `~/.reviewdesk/` on your private Mac. The app uses that same dedicated key and preserves FDL receipt paths within it. Verify the independent fingerprint. Do not merge different identities or commit either folder.

## Write a reviewable PDF

Copy [reviewdesk.sty](latex/reviewdesk.sty) next to your `.tex` file. Use a permanent document ID unique to this publication and a stable ID per decision. Compile normally, for example with `tectonic paper.tex`. No preprocessing, shell escape, Python, signing key or FDL checkout is needed.

```tex
\documentclass{article}
\usepackage{reviewdesk}
\ReviewDocument{org.example.specification}
\begin{document}
\ResearchQuestion{API-01}{What is the timeout?}{The timeout is 30 seconds.}
\ResearchQuestion{API-02}{Which failures are retried?}{}
\end{document}
```

- Document IDs: 1–63 lowercase ASCII letters, digits, dots or hyphens, starting with a letter or digit. Keep the same ID across revisions; use a different one for a different document.
- Question IDs: uppercase letters, a hyphen and at least two digits, at most 63 characters. Do not reuse retired IDs. Use ordinary body text, not nested questions, captions, repeated headers, verbatim or moving arguments.
- The third argument is the proposed answer. Leave it empty to make an open question. **Do not include secrets**: the unexpanded question and answer tokens are embedded in the PDF, even if some aren't visible in the layout.
- TeX normalizes whitespace and removes comments before collecting tokens. Changes to external macro definitions, artwork and linked evidence are **not** covered. Put the material claim and qualifications in the answer itself. Compare what you see with the packet before approving.

## Development

- `make hooks` opts this clone into the tracked Git hooks. Pre-commit checks staged scripts, whitespace, private key markers and vault files. Pre-push runs the Mac checks on macOS and package tests when TeX and Poppler are available, from the actual Git revision. Cloning does not activate hooks automatically.
- `make viewer-test` uses PDFKit, SwiftUI, OpenSSH and a temporary test identity. It builds and locally code-signs a throwaway app. No installed key or manual interaction. Pass an optional legacy fixture via `bash scripts/check.sh examples/quickstart.pdf /path/to/technical-report.pdf`.
- `make latex-test` requires Python 3, Poppler (`pdfinfo`) and Tectonic. `OFFLINE=1 make latex-test` uses cached resources. Select a TeX Live engine with `ENGINE=xelatex`, `ENGINE=lualatex` or `ENGINE=pdflatex`. `make example` replaces the checked-in sample; use Tectonic 0.17.0 with the same resources for byte comparisons.
- `make check` runs both suites. GitHub Actions runs the Mac viewer suite and three TeX Live jobs on pushes to main and pull requests. CI does not publish binaries, handle real credentials or sign documents for users.

The original viewer was extracted from [FDL](https://github.com/atlargelabs/fdl/commit/57d831dff887d8415f9de1aaac1379e2d8f119dc7212d4aa7241f2dc734718cf). This repository is now the source of truth for the viewer and standalone LaTeX package.
