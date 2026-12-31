# Design

## Scope

`@skiffyard/pdftools` reads and changes existing PDFs by running qpdf on
this machine: what a PDF holds (`qpdf --json=2`), its structural check,
page selection, merge, split, rotation, AES encryption, decryption and
linearization. With poppler installed it also returns the text
(`pdftotext`) and the pages as PNG images (`pdftoppm`).

The core `pdf` module writes new PDFs and reads none; this deck does not
write content. The two meet at `inputBytes`: a PDF the module rendered can
be merged, encrypted or linearized here. For a scanned PDF the deck
renders the pages that `@skiffyard/tesseract` turns into searchable
one-page PDFs, and merges them back.

Not in scope:

- **The libraries** (`libqpdf`, `libpoppler`): Jennifer has no FFI, and the
  command lines cover what the deck offers.
- **Content editing**: overlays, stamps, form filling, annotations,
  attachments added or extracted, metadata written. qpdf offers some of
  them; each would be its own checked call.
- **Image extraction** (`pdfimages`) and the other poppler tools.
- **Writing RC4** and public-key encryption.

## Decisions

- **qpdf JSON version 2, qpdf 11.0.0 up to 13.0.0.** JSON v2 and
  `--json-key=qpdf` (every object, so media boxes and rotation can be
  read) came with 11.0.0 (2022); qpdf 10 has only v1, a different shape
  without the object values, so it is refused, not parsed twice. qpdf
  declares v2 stable within a major and adds keys only; 11.3.0 and 12.2.0
  write the same shapes (recorded: identical `info` JSON for the sample).
  13 is excluded until it is tested. The JSON is read strictly: every node
  the deck uses must exist with its type, references must resolve, a
  rotation must be a multiple of 90; keys the deck does not read are
  ignored, as qpdf adds them within v2.
- **Page attributes resolved by the deck.** `pages` in the JSON lists page
  objects only; `/MediaBox` and `/Rotate` are read from the object or the
  nearest `/Parent` that has them (qpdf reports
  `pushedinheritedpageresources: false`), following indirect references,
  64 hops at most.
- **Linearization from the objects.** qpdf's JSON does not say whether a
  file is linearized; `info` looks for an object with `/Linearized`.
  `check` reports qpdf's own verdict.
- **Exit code 3 is a result.** qpdf exits 3 when it succeeded with
  warnings, typically after reconstructing a damaged cross-reference
  table. Treating it as an error would refuse every repairable file;
  treating it as 0 would hide the repair. The deck returns the result with
  the warnings (never an empty list after exit 3), in `Result`, `Split`,
  `Info` and `Check`. `--warning-exit-0` is not used.
- **Problems are `check`'s result.** Exit 0, 3 and 2 map to `ok`, warnings
  and errors; only a password failure and other exit codes throw. qpdf
  11.3.0 exits 2 on a truncated file that 12.2.0 repairs with exit 3
  (recorded).
- **Reasons from qpdf's own lines.** `invalid password` gives reason
  `"password"`, a `numeric range` error `"pages"`; poppler's `Incorrect
  password` and `Wrong page range given` the same. These are the programs'
  fixed diagnostics, recorded on each version, and each is matched where
  the program prints it in a line: a file name or a document's own text
  elsewhere in the error output does not choose the reason.
- **Inputs must look like PDFs.** qpdf reconstructs anything as a damaged
  PDF (a text file gets four warnings and exit 2); the deck requires
  `%PDF-` in the first 1024 bytes, the window readers allow.
- **One call, one scratch directory.** Every call makes a 0700 directory
  with `in/` (input bytes), `out/` (everything the programs write) and the
  secret files, runs the programs with it as their working directory and
  removes it when the call ends. Paths are passed absolute, so no input
  name is read as an option or an `@file`.
- **One run layer.** `execute` spawns each program as a process group
  leader (`os.spawn` with `group: true`), its streams to files in `out/`,
  and waits in slices of 1 to 64 ms with `os.waitBytesTimeout`, summing the
  sizes in `out/` and its subdirectories (`fs.walk`) between slices, so a
  `split` or `render` writing pieces or pages is stopped once they pass
  the cap. At the call's deadline, past the cap, or on any error (a
  cancelled task too) the group gets SIGTERM and, after a second for the
  leader, SIGKILL in any case: a member that ignores SIGTERM, or outlives
  a leader that ended, would otherwise survive. In a cancelled
  task the wait for the leader throws: there SIGKILL follows SIGTERM at
  once. After a normal exit the group gets SIGKILL too, for
  background children.
- **One deadline and one cap per call.** `splitRanges` runs qpdf once per
  range and `text` of an encrypted input runs qpdf and pdftotext; the
  limits a caller sets are for the call, not for each run. The version
  queries of settings without versions count too.
- **Page sizes before pixels.** pdftoppm allocates the bitmap from the
  page box, which the PDF chooses (331 bytes can ask for 100 inches a
  side), and out of memory it exits 0 with a PNG of one pixel. `render`
  has qpdf copy the pages asked for into an empty document (`--empty
  --pages`, JSON output, nothing written): each page then carries its
  inherited media box and the JSON holds only what these pages use. The
  widest by the tallest page is held to `MAX_PIXELS` and passed to pdftoppm
  as `-W` / `-H` with two pixels to spare, so a file the two programs read
  differently cannot draw more either; a PNG that is not of the expected
  size is reason `"data"`. This makes `render` need qpdf; `text` does not.
- **Results by target.** A `Target` with a path moves the result from
  the scratch directory (rename, or copy to a temporary name and rename
  across file systems, keeping qpdf's file mode); its directory is checked
  for writing (a file made and removed) before any run, so a read-only
  directory fails before qpdf works. Left out, the result is read as
  bytes, at most `MAX_READ`. Both check `%PDF-` first, on the bytes.
- **Options as optional structs.** One name per operation: the settings,
  `TextOptions`, `RenderOptions`, `InputOptions` and the `Target` are
  structs with declared field defaults, taken as the optional last
  argument (`detect()`, `text(p, input)`, `render(p, input, o)`). No
  builder chains and no `xWith` twins. `inputFile` and `inputBytes` stay
  constructors because a `bytes` field cannot declare a default, so an
  `Input` literal would have to name `data`; `encryption` stays because it
  checks the passwords at once.
- **Merge starts from `--empty`.** Taking the first part as the primary
  input would carry its encryption and metadata into the result for one
  part and not the others; an empty start makes every merge alike.
- **AES only.** AES-256 (R6) by default, AES-128 (R4) on request; RC4 is
  refused before qpdf would refuse it without `--allow-weak-crypto`. The
  passwords go into `--encrypt USER OWNER BITS` as positional words, the
  form every supported qpdf takes (12.2.0 also takes `--user-password=`
  and `--owner-password=`, 11.3.0 refuses them), so a password starting
  with `-` is refused: qpdf reads it as an option and prints it in the
  usage error. The
  accessibility flag is not offered: qpdf ignores `--accessibility=n` for
  R4 and R6 (recorded warning). The owner password is required and must
  differ from the user password, or the permissions would not hold.
- **Poppler optional, detected.** `detect` records `popplerVersion` when
  both programs run, `""` when either is missing; `text` and `render`
  then throw reason `"start"` naming poppler. Poppler versions are
  year.month; the options the deck uses have not changed since before
  20.09.0, so there is a floor (the oldest tested) and no ceiling, which a
  monthly release would pass within weeks.
- **Zero means default.** `timeoutMs`, `maxOutput`, `TextOptions.first`
  and `last`, `RenderOptions.first` and `last` at 0 are left to the
  default; `math.MAX_INT` is no deadline for `timeoutMs` and the largest
  cap, `MAX_OUTPUT`, for `maxOutput` (the deck must still bound what it
  reads into memory); `dpi` is checked against 36 to 1200 (an A4 page at 1200 dpi is
  139 million pixels).

## Security

| Concern | Handling |
|---|---|
| passwords in `ps` and `/proc/<pid>/cmdline` | never on a command line: qpdf reads an input's password with `--password-file=F`, `encrypt`'s and a merge part's from an `@F` argument file |
| the password and argument files | created empty with `fs.writeNew` in the 0700 scratch directory, set to 0600, then written; removed with the directory when the call ends, by `defer`, on every path |
| poppler | takes passwords only as `-upw` / `-opw` arguments, so it never gets one: qpdf decrypts a copy into the scratch directory and poppler reads that |
| qpdf echoing a password | `check` opened with the owner password prints `User password = ...` (the user password it recovered on R2 to R4); the deck drops that line unread, and never puts qpdf's standard output into an error. `info` cuts `recovereduserpassword` out unread; both are in the PDF's own encoding, so the output is read as UTF-8 only without them. A run that carried a password (`Ran.secrets`) keeps its error output out of every error (no text in the message, `stderr` empty); a warning or `check` line holding one of its passwords is replaced by a fixed text. An `encrypt` password starting with `-` is refused, as qpdf would echo it |
| error messages | a `"password"` error says the password is wrong or missing, never which; messages show program and caller text cut to 200 or 300 characters, control and bidi characters as `?` |
| input bytes and decrypted copies | in the 0700 scratch directory only, removed with it |
| argument injection | the programs run without a shell; every word is one argument; paths are absolute; page ranges, angles, methods and permission words are checked against fixed forms; a password with a newline is refused, as it would split a line of a password or argument file |

The tests prove the first rows: the fake records its argv and the content
and mode of every password and argument file it is handed, and the tests
assert that no password appears in any argv and every such file is 0600.
The container gate repeats the argv check against the real programs.

Permissions (`print`, `modify`, `extract`) are flags viewers honour. qpdf
does not enforce them, and with either password the deck decrypts for
poppler; they are no protection against a reader with the password.

## Errors

One struct, `PdftoolsError` (kind `"pdftools"`, `message`, `reason`,
`program`, `exitCode`, `stderr`), for every failure the deck reports
itself. Reasons: `"input"`, `"start"`, `"password"`, `"pages"`, `"exit"`,
`"data"`, `"output"`, `"version"`. `program` says which of the three programs the
error is about, so a missing poppler is told from a missing qpdf without
reading the message. The deadline is kind `"timeout"`, the cap kind
`"limit"`; a `"cancelled"` from the interpreter and a `"limit"` from the
JSON decoder pass through unchanged.

## Limits

| Limit | Value |
|---|---|
| deadline of one call | `DEFAULT_TIMEOUT_MS` (5 min), configurable, `math.MAX_INT` for none |
| everything one call's runs write, subdirectories included | `DEFAULT_MAX_OUTPUT` (256 MiB), at most `MAX_OUTPUT` (1 GiB), `math.MAX_INT` for `MAX_OUTPUT` |
| a result returned as bytes | `MAX_READ` (256 MiB) |
| `stderr` kept in an error | 4096 characters |
| password | `MAX_PASSWORD` (1024 bytes) |
| merge parts / split ranges | `MAX_PARTS` (1000) / 1000 |
| page range text | 4096 characters |
| pixels of a rendered page | `MAX_PIXELS` (200 million), the widest by the tallest page of the call |
| warnings of a result, errors of `check` | `MAX_WARNINGS` (1000), then one entry counting the rest |
| error output read | the first 4 MiB and the last 64 KiB, whole lines |
| references or parents followed | 64 |
| JSON | the `json` decoder's caps (depth 1000, 2 million nodes) |

## Testing and validation

`jennifer test src/pdftools_test.j` runs without qpdf or poppler. A fake
(POSIX sh, in `src/topics/fixtures/fake_test.j`), written out as `qpdf`,
`pdftotext` and `pdftoppm`, logs every argument list and every password
and argument file with its mode, and replays answers the test writes. The
answers are real: `src/topics/fixtures/records_test.j` holds the output of
`tools/record/record.sh` run in the gate images: the version lines of qpdf
12.2.0, 11.3.0, 10.1.0 and poppler 25.03.0, 22.12.0, 20.09.0; `--json=2`
of the sample, a rotated, an AES-256, an AES-128, a linearized, an
attached and a damaged file; `--check` of clean, linearized, encrypted,
damaged and truncated files (both truncated outcomes); the password and
page range errors of qpdf and poppler; the text, the layout text and a
rendered page. The sample PDFs come from `tools/record/samples.j` (the core
`pdf` module). Hand-made inputs cover what recordings cannot: JSON with
one node broken at a time, inherited and indirect media boxes, nested
outlines, the deadline (a sleeping fake with a child, checked dead), a
child that ignores SIGTERM under the deadline, a cancelled task and a
normal exit (checked dead with `kill -0`), the cap on the top level and on
split pieces and rendered pages, the error output withheld for runs with
a password, read-only targets, the scratch directory's mode and removal,
and the argument layout of every call.

`PDFTOOLS_GATE=1 tools/check-extra.sh` builds the images in `tools/gate`
(Debian trixie, bookworm and bullseye with `qpdf` and `poppler-utils`),
makes the sample PDFs inside with the mounted static `jennifer` and its
modules, and runs `tools/pdftools-gate.j`: info, check, merge with bytes,
file and encrypted parts, split by 1 and 2 pages, split by ranges, select,
relative and absolute rotation, AES-256 to a file, no and wrong password,
user and owner password, decrypt, text and render of an encrypted file,
AES-128 with restrictions, RC4 refused, linearize, check of a damaged and
a truncated file, exit 3 as a result, text (plain, layout, a page range,
past the end), render (all, one page in gray, a last page past the end,
all past the end, a page of too many pixels), the deadline
and the cap. A shim in front of the real programs logs every argument
list of an encrypt, info, check, decrypt, merge, text and render with
passwords, and the gate asserts that none of the four passwords is in it. On bullseye it checks that qpdf 10.1.0 is refused and `render` with it, and runs
the text checks against 20.09.0. It skips without the variable or
Docker.

## Known limitations

- Poppler's warnings on a successful run are not returned.
- `info` reads the whole object graph as JSON; a PDF with millions of
  objects reaches the JSON decoder's node cap (kind `"limit"`); `render`
  does for the objects its pages use.
- Metadata strings that are not text (`b:` in qpdf's JSON) are left out.
- The deck finds the program on `PATH` itself; a `PATH` entry that is not
  absolute is searched from the current directory, as a relative program
  path is.

## Dependencies on the interpreter

Floor `>=0.31.0`, default binary only (capability `exec`; `jennifer-tiny`
has none), for field defaults, optional parameters and `os.spawn` with
options (0.31.0). It needs `os.spawn(argv, opts)` with `group` and `dir`,
`os.waitBytesTimeout`, `os.signal` and `fs.walk`. Inputs, password and
argument files stay scratch files: `SpawnOptions.input` could carry an
input's bytes or a password, not both, and not the argument files.

Publishing waits for Jennifer 0.31.0 to be tagged: until then CI runs on
the `jennifer:dev` image, and a released interpreter older than 0.31.0
refuses the deck.
