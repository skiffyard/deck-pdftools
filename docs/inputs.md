# Inputs and results

## Inputs

| Call | The program reads |
|---|---|
| `inputFile(p, opts?)` | the file where it is, by its absolute path (a relative one is taken from the current directory) |
| `inputBytes(data, opts?)` | the bytes, written to `in/<n>.pdf` in a 0700 scratch directory, removed after the call |

`InputOptions{password: $pw}` opens either with the user or owner
password; left out, the input has none.

An input must be readable and hold `%PDF-` in its first 1024 bytes, else
reason `"input"`;
qpdf would otherwise try to rebuild any file as a damaged PDF. A password
is at most `MAX_PASSWORD` (1024) bytes and holds no control characters;
spaces, leading and trailing, are kept.

```jennifer
def plain as pdftools.Input init pdftools.inputFile("report.pdf");
def fromMemory as pdftools.Input init pdftools.inputBytes(fs.readBytes("report.pdf"));
def locked as pdftools.Input init pdftools.inputFile(
    "locked.pdf",
    pdftools.InputOptions{password: $pw});
```

## Targets and results

The calls that write a PDF take a `Target` as their optional last
argument:

| Target | The result |
|---|---|
| left out, `Target{}` | in `Result.data`, at most `MAX_READ` (256 MiB), else kind `"limit"` |
| `Target{path: p}` | written to `p` (its directory must exist and be writable, checked before any run; a file there is replaced): moved from the scratch directory, or copied under a temporary name and renamed across file systems, so `p` never holds half a file; a failure then is reason `"output"` |

| `Result` field | Holds |
|---|---|
| `data` | the PDF returned as bytes, empty for a file |
| `path` | the file written, `""` for bytes |
| `size` | the PDF's size in bytes |
| `warnings` | what qpdf warned about, without its `WARNING: ` prefix; the first `MAX_WARNINGS`, then `N more warnings` |

qpdf exits 3 when it succeeded with warnings, typically after repairing a
damaged file. The deck returns that result with `warnings` filled in,
never empty: check it before trusting the output.

```jennifer
def r as pdftools.Result init pdftools.select($p, $input, "1-z", pdftools.Target{path: "copy.pdf"});
for (def w in $r.warnings) {
    io.printf("qpdf: %s\n", $w);
}
```

## Page ranges

`select`, `Part.pages`, `splitRanges`, `rotate` and `setRotation` take qpdf's
page ranges. The deck checks the form before the run; a page the document
does not have is qpdf's to find (reason `"pages"`).

| Range | Pages |
|---|---|
| `3` | page 3 |
| `1-3,5` | 1, 2, 3, then 5 |
| `z` or `r1` | the last page |
| `r3-r1` | the last three |
| `5-1` | 5 down to 1 |
| `1-z:odd`, `1-z:even` | the odd or the even pages |
| `2-5:odd` | 2 and 4: the suffix ends the range and takes the 1st, 3rd, ... (`:even`: 2nd, 4th, ...) of all the pages it lists |

Pages are numbers from 1 without leading zeros, joined by `,` with no
spaces; anything else is reason `"input"`. `""` means every page where a
call allows it (`Part.pages`, `rotate`, `setRotation`).
