# @skiffyard/pdftools

Reading and changing existing PDFs from a Jennifer program through qpdf,
and with poppler installed, their text and their pages as images. Every
value is checked before a run; every call has a deadline and an output
cap; passwords never reach a command line.

| Guide | Covers |
|---|---|
| [The programs](programs.md) | `Pdftools`, `detect`, the supported versions, deadline and cap |
| [Inputs and results](inputs.md) | `inputFile`, `inputBytes`, `InputOptions`, `Target`, `Result`, page ranges |
| [Reading a PDF](reading.md) | `info`, `check` |
| [Changing a PDF](changing.md) | `select`, `merge`, `split`, `splitRanges`, `rotate`, `setRotation`, `linearize` |
| [Encryption](encryption.md) | `encrypt`, `decrypt`, `Encryption`, how passwords reach qpdf |
| [Text and images](poppler.md) | `text`, `textPages`, `render`, `renderFiles` |
| [Errors](errors.md) | `PdftoolsError` and its reasons, `"timeout"`, `"limit"` |
| [Cheatsheet](cheatsheet.md) | every export |
| [Design](design.md) | decisions, security, limits, testing |

## Where it fits

| Task | Use |
|---|---|
| write a new PDF from Jennifer | the core [`pdf` module](https://jennifer-lang.dev/modules/pdf.html) (`import "pdf.j"`) |
| read, check, reorder, merge, split, rotate, encrypt, linearize an existing PDF | this deck |
| the text of a PDF that has a text layer | this deck, `text` |
| the text of a scanned PDF | this deck's `render`, then [`@skiffyard/tesseract`](https://skiffyard.github.io/deck-tesseract/) on each page, whose `pdf` output gives a searchable PDF; `merge` joins the pages |

## Conventions

Snippets assume these imports:

```jennifer
use io;
use fs;

import "@skiffyard/pdftools/" as pdftools;
```

The trailing slash resolves to the entry module.

```jennifer
def p as pdftools.Pdftools init pdftools.detect();
def input as pdftools.Input init pdftools.inputFile("report.pdf");
def i as pdftools.Info init pdftools.info($p, $input);
io.printf("%d pages\n", len($i.pages));
pdftools.select($p, $input, "1-3", pdftools.Target{path: "summary.pdf"});
```

## Requirements

| Needs | Notes |
|---|---|
| Jennifer 0.31.0 or newer, default binary | capability `exec`; `jennifer-tiny` has none |
| `qpdf` 11.0.0 up to, not including, 13.0.0 | on `PATH`, or a path in `qpdf` |
| poppler 20.09.0 or newer, optional | `pdftotext` and `pdftoppm` (`poppler-utils` on Debian), for `text` and `render` |

Tested against qpdf 11.3.0 and 12.2.0, poppler 20.09.0, 22.12.0 and
25.03.0 (Debian bullseye, bookworm and trixie).
