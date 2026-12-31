# Errors

| Kind | Thrown as | When |
|---|---|---|
| `"pdftools"` | `pdftools.PdftoolsError` | the deck's own failures, by `reason` below |
| `"timeout"` | `Error` | a call passed `timeoutMs`; the running process group was stopped |
| `"limit"` | `Error` | a call's runs wrote more than `maxOutput`, or a result to return is over `MAX_READ`, or the JSON passed the decoder's caps |
| `"cancelled"` | `Error` | the task was cancelled; the process group was stopped |

| `reason` | Meaning | `program`, `exitCode`, `stderr` |
|---|---|---|
| `"input"` | a value refused before anything ran: a settings field, an input that is not a PDF or cannot be read, a password, a page range, an angle, encryption settings, a target whose directory is missing or not writable | empty |
| `"start"` | a program is not on `PATH`, not executable, turned off, or cannot start; the message names the package (qpdf, poppler); or the scratch directory cannot be made (`program` empty) | the program |
| `"password"` | qpdf says `invalid password`, or poppler `Incorrect password`: the PDF is encrypted and the password is wrong or missing | set |
| `"pages"` | a page the document does not have (qpdf's `numeric range` error, poppler's `Wrong page range`) | set |
| `"exit"` | any other failed run: qpdf exit 2 or another code but 0 and 3, poppler non-zero | set; qpdf's first `qpdf: ` line (else the last line) ends `message` |
| `"data"` | output that is not what the program writes: no version line, JSON that is not qpdf's version 2, `--check` without its lines, a missing or non-PDF output file, a page that is not a PNG of its size, a page to render without a media box, text that is not UTF-8 | the program |
| `"output"` | the result could not be written to the target file or a `renderFiles` directory after the run | empty |
| `"version"` | qpdf outside `QPDF_MIN_VERSION` to `QPDF_BELOW_VERSION`, poppler older than `POPPLER_MIN_VERSION` | the program |

qpdf's exit code 3 (succeeded with warnings) is not an error: the result
carries the warnings (`Result.warnings`, `Info.warnings`, `Check`). No error
repeats a password: for a run that carried one (an input's password,
`encrypt`'s, a merge part's) qpdf's error output stays out of the message
and `stderr` is `""`, and a warning or `check` line naming a password is
replaced by `(a line naming a password, withheld)`. At most
`MAX_WARNINGS` (1000) warnings are kept, and errors of `check`; one more
entry, `N more warnings`, counts the rest. The reason is still
read from it.

```jennifer
try {
    pdftools.decrypt(
        $p,
        pdftools.inputFile("locked.pdf", pdftools.InputOptions{password: $pw}),
        pdftools.Target{path: "open.pdf"});
} catch (e) {
    if ($e.kind == "pdftools") {
        def err as pdftools.PdftoolsError init $e;
        if ($err.reason == "password") {
            io.printf("wrong password\n");
        } else {
            io.printf("%s (reason %s, exit %d)\n", $err.message, $err.reason, $err.exitCode);
        }
    } elseif ($e.kind == "timeout") {
        io.printf("too slow: %s\n", $e.message);
    } else {
        throw $e;
    }
}
```

Match `kind` and `reason`, never the message. A helper that takes a caught
error is typed `pdftools.PdftoolsError`, not `Error`, which refuses a
struct.
