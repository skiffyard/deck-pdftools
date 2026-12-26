# Changing a PDF

Every call here runs qpdf and returns a `Result` (`Split` for the
splits). The last argument `t` is a `Target`, left out for bytes. A call that changes one input keeps that input's encryption, its
document information and its outline; after `select`, entries for pages
left out lead nowhere (`Outline.page` 0).

| Call | qpdf words |
|---|---|
| `select(p, input, pages, t?)` | `INPUT --pages . PAGES -- OUT` |
| `merge(p, parts, t?)` | `--empty --pages A PAGES B PAGES ... -- OUT` |
| `split(p, input, every)` | `INPUT --split-pages=N OUT` |
| `splitRanges(p, input, ranges)` | one `select` run per range |
| `rotate(p, input, angle, pages, t?)` | `INPUT --rotate=+90:PAGES OUT` |
| `setRotation(p, input, angle, pages, t?)` | `INPUT --rotate=90:PAGES OUT` |
| `linearize(p, input, t?)` | `INPUT --linearize OUT` |

## Select and merge

```jennifer
pdftools.select($p, $input, "r1,1-3", pdftools.Target{path: "last-first.pdf"});

def r as pdftools.Result init pdftools.merge($p, [
    pdftools.Part{input: pdftools.inputFile("cover.pdf")},
    pdftools.Part{input: pdftools.inputFile("body.pdf"), pages: "2-z"},
    pdftools.Part{
        input: pdftools.inputFile("annex.pdf", pdftools.InputOptions{password: $pw}),
        pages: "1"
    }
], pdftools.Target{path: "book.pdf"});
```

A merge starts from an empty PDF: the result is not encrypted and carries
no outline or document information from the inputs. It takes 1 to
`MAX_PARTS` (1000) parts; an input given twice is read twice.

## Split

| Call | Pieces | `Piece.pages` |
|---|---|---|
| `split(p, input, 1)` | one per page | `1`, `2`, ... |
| `split(p, input, 10)` | ten pages each, the last shorter | `1-10`, `11-20`, `21-23` |
| `splitRanges(p, input, ["1-2", "5", "3-z"])` | one per range, in that order | the ranges as given |

Each piece keeps the input's encryption. The pieces come back as bytes;
all of them count against one cap, while qpdf writes them: once they pass
it, qpdf is stopped and the call throws kind `"limit"`.

```jennifer
def s as pdftools.Split init pdftools.split($p, $input, 1);
for (def piece in $s.pieces) {
    fs.writeBytes("page-" + $piece.pages + ".pdf", $piece.data);
}
```

## Rotate

| Call | `angle` | Effect |
|---|---|---|
| `rotate` | 90, 180, 270 clockwise; -90, -180, -270 counter-clockwise | added to each page's rotation |
| `setRotation` | 0, 90, 180, 270 | each page's rotation set |

```jennifer
pdftools.rotate($p, $input, 180, "1-z:even", pdftools.Target{path: "duplex-fixed.pdf"});
pdftools.setRotation($p, $input, 0, "", pdftools.Target{path: "upright.pdf"});
```

## Linearize

`linearize` writes the PDF so a viewer can show the first page before the
rest has arrived ("fast web view"). `info(...).linearized` and
`check(...).linearized` tell whether a file is.
