---
name: document-convert
description: convert docx to markdown, markdown to docx, office document conversion, edit a Word document as markdown, .docx to .md roundtrip, read a Word doc, write a report as docx, convert pptx/odt/rtf, pandoc document conversion, closed-network offline document editing
---

# Skill: document-convert

Convert Office documents (`.docx`, `.odt`, `.rtf`, ...) to Markdown so the agent can read and edit
their content as plain text with the normal file tools, then convert back. Wraps
[Pandoc](https://pandoc.org) — a single offline binary, no internet needed once installed. Built for
closed-network use: everything below runs with zero network access.

## When to use

- Asked to read, summarize, or edit the content of a `.docx` (or `.odt`/`.rtf`) file.
- Asked to produce a `.docx` deliverable (report, memo) from scratch or from a Markdown draft.
- Asked to convert between Office/markup formats generally.

## Setup (once per machine)

Pandoc must be installed and on PATH.

- Windows: download the offline installer from https://pandoc.org/installing.html (or place
  `pandoc-*-windows-x86_64.msi` in `packaging/closed-network/offline_installers/` alongside the
  Node/MySQL installers so it travels with the closed-network bundle) and run it once.
- Verify: `pandoc --version`

## Read a Word document (docx to markdown)

```bash
node .opencode/skills/document-convert/scripts/convert.mjs to-md report.docx
```

Writes `report.md` next to the source (pass a second argument to choose the output path) and
extracts any embedded images into a sibling `report.media/` folder. Read/edit `report.md` with the
normal file tools — do not hand-transcribe the docx.

## Write a Word document (markdown to docx)

```bash
node .opencode/skills/document-convert/scripts/convert.mjs to-docx report.md
```

Writes `report.docx`. Pass `--reference-doc <template.docx>` to match a house style (fonts, heading
styles, margins, letterhead) — Pandoc copies the template's *styles*, not its text, so start from a
short one-page template with the styles set the way you want.

## Other formats

The same script accepts `--from <fmt>` / `--to <fmt>` for anything Pandoc supports (`odt`, `rtf`,
`html`, `epub`, and Markdown to `pptx` slides). Two formats Pandoc does not handle well:

- `.xlsx` (spreadsheets) — Pandoc is not a spreadsheet tool. Export the sheet to CSV instead (Excel:
  File > Save As > CSV) and read the CSV directly with the normal file tools.
- `.pdf` as *input* — Pandoc can only *write* PDF, not read one. Use `pdftotext` (poppler, also
  offline-installable) or a PDF-reading MCP server to extract text from an existing PDF first.

## Rules

- Never overwrite a source `.docx`/`.md` in place without the user's OK — write to a new path when
  the intent is unclear.
- Large embedded images land in a sibling `*.media/` folder; do not inline giant base64 blobs into
  the markdown yourself.
- Confirm the round trip: after `to-docx`, skim the result (or re-run `to-md` on it) before treating
  the `.docx` as final — heavy custom Word formatting does not always survive a roundtrip losslessly.
