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

You can also double-click **Install.command** in Finder. It installs or updates `~/Applications/ReviewDesk.app` without opening a PDF, creating keys or changing your default PDF viewer.

Open ReviewDesk and use **⌘O**, or use Finder → **Open With → ReviewDesk**. Use the original downloaded PDF, not a print-to-PDF copy. In Preview and most other viewers badge links just open this guide. The viewer also accepts the [FDL technical report](https://github.com/atlargelabs/fdl/blob/main/reports/technical-report.pdf) with its original per-answer protocol. You can read answers and use **Copy issue** without a key. Nothing is submitted automatically.

### Manage reviewer keys

- Choose **Reviewer Keys → Create Reviewer Key…** to create and activate a dedicated signing identity. Give it a name and a new, nonempty passphrase. Don't reuse your Mac password or Git credentials, share your passphrase, or create signing keys on an assistant-controlled account.
- Choose **Reviewer Keys → Active Reviewer Key** to switch keys or select **Read Only**. Your selection persists across launches. Each key has its own approvals; switch back to see or withdraw approvals made with another key you own.
- Use **Reviewer Keys → Show Active Key Fingerprint…** to record the public fingerprint separately. Back up the entire private `~/.reviewdesk/` folder securely.

To sign, select an answered item awaiting review and choose **Review & sign…**. Compare the typeset answer with the exact approval packet, check the ID and key fingerprint, and unlock the dedicated key. The answer is then marked **Verified** for that key. Unanswered items can't be signed. Nothing is written into the PDF. This is not a PDF certificate signature. The [practice PDF](examples/quickstart.pdf) is available separately if you want to try this first.

### Check an updated document

Open the new PDF. ReviewDesk checks your active receipts for that document. **Audit** repeats this on the open snapshot. **Issues** lists changes, missing IDs, invalid records and unsupported printed approval claims. **Copy issues** copies a summary. A valid approval can still be a human mistake: use **Verified** to find it, then **Withdraw & copy** to archive the record and share a correction. Withdrawal is local. Notify anyone who has an earlier copy.

### Upgrading

Quit ReviewDesk and rerun the installer from a trusted revision. It replaces the app bundle but leaves the private folder alone. An existing ReviewDesk identity appears as **Original reviewer key** and is active by default unless you've explicitly selected another key or **Read Only**.

If upgrading from the original FDL prototype, back up `~/.fdl-review/` first. With both apps closed and **only if `~/.reviewdesk/` does not exist**, rename the original private folder to `~/.reviewdesk/` on your private Mac before creating any new keys. ReviewDesk uses that same dedicated key and preserves FDL receipt paths within it. Verify the independent fingerprint. Do not merge different identities or commit either folder.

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
- `make viewer-test` uses PDFKit, SwiftUI, OpenSSH and disposable test identities. It tests fresh installation and upgrade in a temporary home. No installed key or manual interaction. Pass an optional legacy fixture via `bash scripts/check.sh examples/quickstart.pdf /path/to/technical-report.pdf`.
- `make latex-test` requires Python 3, Poppler (`pdfinfo`) and Tectonic. `OFFLINE=1 make latex-test` uses cached resources. Select a TeX Live engine with `ENGINE=xelatex`, `ENGINE=lualatex` or `ENGINE=pdflatex`. `make example` replaces the checked-in sample; use Tectonic 0.17.0 with the same resources for byte comparisons.
- `make check` runs both suites. GitHub Actions runs the Mac viewer suite and three TeX Live jobs on pushes to main and pull requests. CI does not publish binaries, handle real credentials or sign documents for users.

The original viewer was extracted from [FDL](https://github.com/atlargelabs/fdl/commit/57d831dff887d8415f9de1aaac1379e2d8f119dc7212d4aa7241f2dc734718cf). This repository is now the source of truth for the viewer and standalone LaTeX package.
