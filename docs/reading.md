# Reading a PDF

## info

`info(p, input)` runs `qpdf --json=2` once, with the keys `pages`,
`encrypt`, `outlines`, `attachments` and `qpdf`, and reads the JSON
strictly.

```jennifer
def i as pdftools.Info init pdftools.info($p, pdftools.inputFile("report.pdf"));
for (def page in $i.pages) {
    io.printf("%d: %f|prec=0 x %f|prec=0 pt, %d degrees\n",
        $page.number, $page.width, $page.height, $page.rotation);
}
if ($i.encrypted and not $i.security.permissions.extract) {
    io.printf("copying is not allowed\n");
}
```

| `Info` field | From |
|---|---|
| `pdfVersion` | the header version qpdf read, `1.7` |
| `pages` | each page's `/MediaBox` (inherited from the page tree when the page has none) and `/Rotate` (the same), as `Page{number, width, height, rotation}` in points |
| `objects` | the highest object number |
| `encrypted`, `security` | `encrypt`: the method (`"none"`, `"RC4"`, `"AESv2"`, `"AESv3"`), key length, which password matched, the nine permissions |
| `linearized` | whether an object is a linearization dictionary |
| `outlines` | the bookmark tree, flattened in document order, as `Outline{title, level, page}` (page 0 for an entry that leads nowhere in the document) |
| `attachments` | the embedded files' names |
| `metadata` | the document information entries that are text strings, by name without `/` (`Title`, `Author`, `Producer`, ...) |
| `warnings` | qpdf's warnings while reading |

An encrypted PDF needs its password, unless the user password is empty.
qpdf reports permissions for the password given; opened with the owner
password, every permission is granted.

The JSON must be qpdf's version 2: every node the deck reads must exist
with its type, a page rotation must be a multiple of 90, a media box four
numbers. Anything else is reason `"data"`. Keys the deck does not read are
ignored, as qpdf adds keys within a JSON version.

## check

`check(p, input)` runs `qpdf --check`, which reads every object and
decodes every stream. Problems are the result, not an error:

| qpdf exit | `Check` |
|---|---|
| 0 | `ok` true, `warnings` and `errors` empty |
| 3 | `ok` false, `warnings`: what qpdf worked around (a missing `startxref`, a wrong stream length) |
| 2 | `ok` false, `errors`: what stopped it (no trailer found); `warnings` as qpdf printed them |

A wrong or missing password is not a structural problem: it throws reason
`"password"`. qpdf 11 and 12 differ on some damaged files: a truncated
file is exit 2 on 11.3.0 and exit 3 on 12.2.0.

```jennifer
def c as pdftools.Check init pdftools.check($p, pdftools.inputFile("upload.pdf"));
if (not $c.ok) {
    io.printf("%s\n", strings.join(lists.concat($c.errors, $c.warnings), "\n"));
}
```

`check` drops the `User password = ` line qpdf prints when opened with the
owner password, which holds the user password it recovered.
