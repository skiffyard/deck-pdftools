# Text and images

`text` and `render` need poppler (`poppler-utils` on Debian, `poppler` on
most other systems). Without it they throw reason `"start"` with `program`
`"pdftotext"` or `"pdftoppm"`; `detect` tells beforehand:

```jennifer
def p as pdftools.Pdftools init pdftools.detect();
if ($p.popplerVersion == "") {
    io.printf("no poppler: text and render are not available\n");
}
```

## Text

`text(p, input, o)` runs `pdftotext -enc UTF-8` and returns its output,
held to UTF-8. Every page ends with a form feed; `textPages` splits there.

| `TextOptions` field | Default | Word |
|---|---|---|
| `layout` | false | `-layout`: columns and indentation as on the page, instead of reading order |
| `first` | 0 (the first page) | `-f N` |
| `last` | 0 (the last page) | `-l N` |

```jennifer
def pages as list of string init pdftools.textPages(
    $p,
    pdftools.inputFile("report.pdf"),
    pdftools.TextOptions{layout: true, first: 2, last: 4});
```

A page outside the document is reason `"pages"` (pdftotext exits 99). A
scanned PDF has no text layer and gives empty pages: render it and run
OCR, see below.

## Images

`render(p, input, o?)` runs `pdftoppm -png` and returns each page as
`Rendered{page, png}`, in page order. `renderFiles(p, input, dir, o?)`
writes them as `page-<n>.png` into an existing directory instead; a file
it cannot write there is reason `"output"`.

| `RenderOptions` field | Default | Word |
|---|---|---|
| `dpi` | `DEFAULT_DPI` (150) | `-r N`, `MIN_DPI` (36) to `MAX_DPI` (1200) |
| `first` | 0 | `-f N` |
| `last` | 0 | `-l N` |
| `gray` | false | `-gray` |

```jennifer
def o as pdftools.RenderOptions init pdftools.RenderOptions{dpi: 300, gray: true};
for (def page in pdftools.render($p, pdftools.inputFile("scan.pdf"), $o)) {
    fs.writeBytes("scan-" + convert.toString($page.page) + ".png", $page.png);
}
```

The page size comes from the PDF, and pdftoppm's memory grows with the
pixels. qpdf reads the media boxes of the pages asked for first, so
`render` needs qpdf too; when the widest by the tallest of them, at the
resolution asked for, is more than `MAX_PIXELS` (200 million; an A4 page at
1200 dpi is 139 million), the call throws kind `"limit"` before pdftoppm
runs. Pages of very different sizes render better in separate calls.

Every page counts against the call's cap while pdftoppm writes them:
once they pass it, pdftoppm is stopped and the call throws kind
`"limit"`. Each file must be a PNG of the page's size, else reason
`"data"`.

## Encrypted input

Poppler takes passwords only on its command line. For an input with a
password the deck runs qpdf `--decrypt` first (password through
`--password-file`) and hands poppler the decrypted copy in the scratch
directory. An encrypted input without a password whose
user password is not empty is reason `"password"`.

## OCR with @skiffyard/tesseract

A scanned PDF becomes searchable in three steps: render each page, run
[`@skiffyard/tesseract`](https://skiffyard.github.io/deck-tesseract/) on
it with the `pdf` format, and merge the one-page PDFs.

```jennifer
def o as pdftools.RenderOptions init pdftools.RenderOptions{dpi: 300};
def parts as list of pdftools.Part init [];
for (def page in pdftools.render($p, pdftools.inputFile("scan.pdf"), $o)) {
    def one as bytes init tesseract.pdf($t, tesseract.imageBytes($page.png));
    $parts[] = pdftools.Part{input: pdftools.inputBytes($one)};
}
pdftools.merge($p, $parts, pdftools.Target{path: "searchable.pdf"});
```
