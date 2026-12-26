# Encryption

## encrypt

`encryption(userPassword, ownerPassword)` gives AES-256 with every
permission granted and checks the passwords at once; set the fields to
restrict it. An `Encryption` literal does the same with the fields named
(`pdftools.Encryption{userPassword: "", ownerPassword: $owner, print:
"low"}`), checked by `encrypt`.

```jennifer
def e as pdftools.Encryption init pdftools.encryption("", $owner);
$e.print = "low";
$e.modify = "none";
$e.extract = false;
pdftools.encrypt($p, pdftools.inputFile("report.pdf"), $e, pdftools.Target{path: "locked.pdf"});
```

| Field | Default | qpdf word | Accepts |
|---|---|---|---|
| `userPassword` | as given | `--encrypt USER ...` | `""` (anyone opens it; the permissions still apply) or a password |
| `ownerPassword` | as given | `--encrypt ... OWNER ...` | required, not the user password |
| `method` | `"aes256"` | `256` | `"aes256"` (R6), `"aes128"` (`128 --use-aes=y`, R4) |
| `print` | `"full"` | `--print=` | `"full"`, `"low"`, `"none"` |
| `modify` | `"all"` | `--modify=` | `"all"`, `"annotate"`, `"form"`, `"assembly"`, `"none"` |
| `extract` | true | `--extract=y/n` | copying text and images |
| `cleartextMetadata` | false | `--cleartext-metadata` | leave the XMP metadata readable |

Neither password may start with `-` (reason `"input"`): qpdf 11 reads the
two as positional words of `--encrypt`, so such a password is taken for an
option and repeated in qpdf's error output (qpdf 11.3 does not take
`--user-password=`). An input's password and a merge part's may start with
`-`: qpdf reads them from a file or after `--password=`.

RC4 (40 and 128 bits) is refused, reason `"input"`: it is broken, and
qpdf 11 and later write it only with `--allow-weak-crypto`. The
accessibility permission is not offered: qpdf ignores `--accessibility=n`
for every method it writes (PDF 2.0 deprecates it). The permissions are
flags a viewer honours, not a protection of the content: anyone who can
open the file can remove them.

An encrypted input needs its password to be read; the result carries the
new encryption only.

## decrypt

```jennifer
def input as pdftools.Input init pdftools.inputFile(
    "locked.pdf",
    pdftools.InputOptions{password: $pw});
pdftools.decrypt($p, $input, pdftools.Target{path: "open.pdf"});
```

Either password opens the file. The other calls on an encrypted input
(`select`, `rotate`, `split`, `linearize`) keep its encryption; `merge`
writes an unencrypted PDF.

## How passwords reach qpdf

No password is ever an argument of a process, where `ps` and
`/proc/<pid>/cmdline` would show it to every user of the machine.

| Password | Reaches qpdf as |
|---|---|
| an input's (`InputOptions.password`) | `--password-file=F`: F holds the password on its first line |
| `encrypt`'s user and owner passwords | `@F`: an argument file, one argument per line, holding the whole `--encrypt ... --` group |
| a merge part's | `@F` holding the `--pages` group, with `--password=` after each file that has one |
| poppler's | never: `text` and `render` of an input with a password run qpdf `--decrypt` into the scratch directory first, and poppler reads that copy |

Each F is created empty in the call's scratch directory (mode 0700), set
to 0600, then written; the directory is removed when the call ends, on
success, error, deadline or cap alike. A password is one line, so a
control character in it is refused (reason `"input"`); qpdf keeps leading
and trailing spaces. qpdf's error output of a run that carried a password
never reaches an error (see [Errors](errors.md)).
