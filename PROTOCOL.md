# What a ReviewDesk approval means

## Packet v1

For `\ReviewDocument{test.review}` and `\ResearchQuestion{TEST-99}{Test only?}{Yes.}` the signed bytes are the following UTF-8 text with LF line endings, including exactly one final LF:

```text
ReviewDesk / answer approval v1
Document: test.review
ID: TEST-99
Question (10 UTF-8 bytes):
Test only?

I approve the answer (4 UTF-8 bytes):
Yes.
```

Sizes count the UTF-8 **bytes of the field alone**. The package serializes TeX's unexpanded, detokenized arguments, not a file byte range or the typeset page. For example `\times60` becomes `\times 60`. An empty answer isn't signable. Moving a block or changing unrelated prose does not affect a packet; changing either field or ID does. Reverting to an identical packet restores a still-active approval.

The app uses an encrypted, reviewer-owned Ed25519 key and OpenSSH `-Y sign`/`-Y verify`, namespace `reviewdesk-answer-v1`, local allowed-signers identity `reviewdesk-reviewer`. It verifies a new signature before saving it. To check independently, use your own trusted `allowed_signers` containing `reviewdesk-reviewer ssh-ed25519 …` and verify the packet you independently expected, not just an accompanying file:

```sh
ssh-keygen -Y verify -f allowed_signers -I reviewdesk-reviewer \
  -n reviewdesk-answer-v1 -s TEST-99.sig < expected.packet
```

For legacy `FDLReviewV1` PDFs only, the viewer reconstructs the [original FDL packet](https://github.com/atlargelabs/fdl/blob/main/fdl/reporting/review.py), namespace `fdl-tnn-answer-v1`, identity `fdl-reviewer`. The standalone package never writes that format.

## Transport

`reviewdesk.sty` writes PDF Info strings. `ReviewDeskV1` is the document slug. For each one-based index `i`, `RD{i}ID` gives the corresponding stable question ID. `RD{i}Q` and `RD{i}A` give the **hex character counts** of prompt and answer. Their chunks use the field name followed by `x` and a one-based start offset (1, 8001, ...). Each holds up to 8,000 uppercase hex characters encoding UTF-8. Zero length has no chunks. Limits: 2,048 questions, 64,000 bytes per field, 4 MB total field bytes in the viewer. Each question must have one matching clickable link, `https://github.com/atlargelabs/reviewdesk/blob/main/README.md#review-ID`. ReviewDesk intercepts it locally.

## Receipts at compile time

With `receipts=<folder>`, the package reads `<folder>/ID.packet` for each answered question and prints `VERIFIED` when `ID.sig` exists and the packet's lines equal the packet the current source would produce, ignoring trailing spaces on a line (TeX drops them when reading; the byte counts in the packet still state each field's length). No signature is checked and no program is run. Anyone who can write the folder can produce this badge, so it carries no authority; only verification against a trusted public key does.

## Trust and storage

The PDF carries no signing authority. Printed badge recognition is a best-effort text check, not authentication of graphics. The reviewer must compare the packet, document ID, context and rendered claim. Treat a PDF that misrepresents the source as suspicious. A document author can reuse an ID; the slug is not proof of authorship. Open documents from trusted sources only. The viewer is not a sandbox.

Private state is under `~/.reviewdesk/`. Each identity created in the app gets a private `keys/<UUID>/` directory containing its key, fingerprint pin and approval state. An existing identity stays directly under `~/.reviewdesk/` so old approvals need no migration. The local `active-key` file selects an identity or read-only mode. ReviewDesk compares the active identity's `reviewer.pub` to its `fingerprint` pin and verifies receipts only for that identity. Key generation uses OpenSSH; the passphrase is passed through anonymous pipes, not written to disk. The installer does not create, read or import keys.

Protect the entire private directory, especially each `reviewer` file (private key). Keep independently verified fingerprints and backups elsewhere; a compromised account can replace both the public key and pin, modify the viewer or delete history. Never share the private file or enter your passphrase outside the expected creation or confirmation flow.

For each slug, the active receipts are `ID.sig` and `ID.packet` in one folder: by default `receipts/` beside the opened PDF, otherwise `documents/<slug>/receipts/` in the selected identity's directory or a folder the reviewer chose. That preference is stored per slug in the app's settings, never read from the PDF. When signing into a shared folder the viewer also writes `ID.pub`, the signer's `ssh-ed25519` public key without its comment. A shared folder is untrusted input. A receipt is **Verified** only if its signature verifies for the active identity. If it instead verifies for the key in `ID.pub`, the viewer reports **Signed by another key** and that key's fingerprint; this shows the packet was signed by the holder of that key, not who that is, so the fingerprint must be compared with an independent record. Packets naming another slug are ignored. Withdrawal markers and history always stay in the identity's private directory. Legacy FDL uses `receipts/` directly under that identity's directory. Identical IDs in distinct publications have separate storage and distinct packet bytes. On a mismatch the viewer checks the old packet to distinguish a changed answer from an invalid record. A missing ID is reported as removed. Withdrawal moves the receipt and packet to `history/` with an issue summary and leaves a local marker. This is not a revocation service, audit timestamp or proof of completeness. **Copy issue** uses the system clipboard and may include your note; review it before sharing.
