# @skiffyard/pdftools

[![test](https://github.com/skiffyard/deck-pdftools/actions/workflows/test.yml/badge.svg)](https://github.com/skiffyard/deck-pdftools/actions/workflows/test.yml)
[![Documentation](https://img.shields.io/badge/docs-github%20pages-blue)](https://skiffyard.github.io/deck-pdftools/)
[![release](https://img.shields.io/github/v/release/skiffyard/deck-pdftools)](https://github.com/skiffyard/deck-pdftools/releases/latest)

Reading and changing existing PDFs from [Jennifer](https://jennifer-lang.dev/)
programs through qpdf: what a PDF holds (pages, sizes, rotation,
encryption, outline, attachments, metadata), a structural check, page
selection, merge, split, rotation, AES encryption and decryption,
linearization. With poppler installed, the text and the pages as PNG
images. Passwords never reach a command line; every call has a deadline
and an output cap, and its failures are one typed error.

The core `pdf` module writes new PDFs; this deck works on existing ones.
With [`@skiffyard/tesseract`](https://github.com/skiffyard/deck-tesseract)
it turns a scanned PDF into a searchable one: `render` the pages, OCR
each to a one-page PDF, `merge` them.

**[Documentation](https://skiffyard.github.io/deck-pdftools/)**

## Install

```sh
jvc add @skiffyard/pdftools
```

This vendors the deck to `vendor/skiffyard/pdftools/`. Without `jvc`,
unpack the `src/` subtree of a release archive
(`skiffyard-pdftools-<version>.tar.gz`) there.

## Usage

```jennifer
import "@skiffyard/pdftools/" as pdftools;

def p as pdftools.Pdftools init pdftools.detect();
def input as pdftools.Input init pdftools.inputFile("report.pdf");
def i as pdftools.Info init pdftools.info($p, $input);
io.printf("%d pages, encrypted: %t\n", len($i.pages), $i.encrypted);

pdftools.merge($p, [
    pdftools.Part{input: $input, pages: "1-3"},
    pdftools.Part{input: pdftools.inputFile("annex.pdf")}
], pdftools.Target{path: "combined.pdf"});

def e as pdftools.Encryption init pdftools.encryption("", $owner);
$e.modify = "none";
pdftools.encrypt($p, pdftools.inputFile("combined.pdf"), $e, pdftools.Target{path: "locked.pdf"});

io.printf("%s", pdftools.text($p, $input));
```

## Requirements

| Needs | Notes |
|---|---|
| Jennifer 0.31.0 or newer, default binary | capability `exec`; not `jennifer-tiny` |
| `qpdf` 11.0.0 up to, not including, 13.0.0 | JSON version 2; tested with 11.3.0 and 12.2.0 |
| poppler 20.09.0 or newer, optional | `pdftotext`, `pdftoppm` (`poppler-utils` on Debian); tested with 20.09.0, 22.12.0, 25.03.0 |

qpdf is Apache-2.0, poppler GPL-2.0-or-later; the deck runs them as
separate programs and ships no part of them.

## Development

```sh
tools/check-all.sh                    # the full gate, as CI runs it
jennifer test src/pdftools_test.j     # the test overlay (a fake qpdf and poppler)
PDFTOOLS_GATE=1 tools/check-extra.sh  # against the real programs in Docker
tools/pack.sh dist                    # build the release archive
```

## Licence

LGPL-3.0-only, see [LICENSE](LICENSE). Copyright (C) 2026 mplx &lt;mplx@jennifer-lang.dev&gt;.

`tools/check-headers.sh` checks every source file's SPDX header against
`deck.toml`.
