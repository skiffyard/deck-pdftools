# The programs

A `Pdftools` holds the programs and how to run them. `Pdftools{}` holds
the defaults below; `detect` fills in the versions (left out, it starts
from `Pdftools{}`).

```jennifer
def p as pdftools.Pdftools init pdftools.detect();
io.printf("qpdf %s, poppler %s\n", $p.qpdfVersion, $p.popplerVersion);
```

| Field | Default | Meaning |
|---|---|---|
| `qpdf` | `"qpdf"` | a name looked up on `PATH`, or a path holding a `/`; relative ones start at the current directory |
| `pdftotext` | `"pdftotext"` | the same; `""` turns `text` off |
| `pdftoppm` | `"pdftoppm"` | the same; `""` turns `render` off |
| `timeoutMs` | 0 | deadline of one call, all its runs; 0 for `DEFAULT_TIMEOUT_MS` (5 min), `math.MAX_INT` for none |
| `maxOutput` | 0 | cap on what one call's runs write, every file and stream together, subdirectories included; 0 for `DEFAULT_MAX_OUTPUT` (256 MiB), at most `MAX_OUTPUT` (1 GiB), `math.MAX_INT` for `MAX_OUTPUT` |
| `qpdfVersion` | `""` | filled by `detect` |
| `popplerVersion` | `""` | filled by `detect`; stays `""` without poppler |

Every call checks the fields again, so they may be set directly:

```jennifer
def p as pdftools.Pdftools init pdftools.detect(pdftools.Pdftools{
    qpdf: "/opt/qpdf/bin/qpdf",
    pdftotext: "",
    pdftoppm: "",
    timeoutMs: 60000
});
```

## Versions

| Call | Runs | Accepts |
|---|---|---|
| `qpdfVersion(p?)` | `qpdf --version` | `QPDF_MIN_VERSION` (11.0.0) up to, not including, `QPDF_BELOW_VERSION` (13.0.0) |
| `popplerVersion(p?)` | `pdftotext -v`, `pdftoppm -v` | `POPPLER_MIN_VERSION` (20.09.0) or newer; both programs the same version |
| `detect(p)` | both | qpdf required; poppler recorded when installed |

`detect` throws for a missing or refused qpdf. A poppler that is not
installed leaves `popplerVersion` empty; one that is installed but too old
throws reason `"version"` (turn it off with `pdftotext = ""` and
`pdftoppm = ""` to use qpdf alone).

A call on settings without the version it needs reads it first, so a
forgotten `detect` costs a run but never skips the check. The qpdf calls
need `qpdfVersion`, `text` needs `popplerVersion` (and `qpdfVersion` only
for an input with a password), `render` needs both.

## Deadline and cap

One deadline covers a whole call, every run in it (`splitRanges` runs qpdf
once per range; `text` of an encrypted input runs qpdf, then pdftotext),
reading a missing version included.
One cap covers everything the call's runs write: output files (the pieces
of `split` and the pages of `render` in their subdirectories too), standard
output and error output, summed while the program runs. At either, the
running program's process group gets SIGTERM, then SIGKILL a second later
whether or not the program ended (a child may ignore SIGTERM); the
deadline throws kind `"timeout"`, the cap kind `"limit"`. A cancelled task
stops the group the same way, without the second. After a normal exit
whatever is left of the group gets SIGKILL.
