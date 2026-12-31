# pdftools cheatsheet

Every export of `@skiffyard/pdftools`. Guides are listed in
[the introduction](index.md).

```jennifer
import "@skiffyard/pdftools/" as pdftools;
```

A `p` argument is a `Pdftools`, `input` an `Input`, `t` a `Target`. A
parameter marked `?` is an optional options struct, last: left out, it is
the struct with its declared defaults (`Pdftools{}`, `Target{}`, ...). Every
failure is a `PdftoolsError` (kind `"pdftools"`), except a deadline (kind
`"timeout"`) and the output cap (kind `"limit"`). See [Errors](errors.md).

## Constants

| Constant | Value | Meaning |
|---|---|---|
| `DEFAULT_TIMEOUT_MS` | `300000` | deadline of one call (5 min) |
| `DEFAULT_MAX_OUTPUT` | `268435456` | cap on what one call's runs write, together (256 MiB) |
| `MAX_OUTPUT` | `1073741824` | largest output cap (1 GiB) |
| `MAX_READ` | `268435456` | largest result returned as bytes (256 MiB) |
| `QPDF_MIN_VERSION` | `"11.0.0"` | oldest supported qpdf |
| `QPDF_BELOW_VERSION` | `"13.0.0"` | first unsupported qpdf |
| `POPPLER_MIN_VERSION` | `"20.09.0"` | oldest supported poppler |
| `MAX_PASSWORD` | `1024` | longest password, in bytes |
| `MAX_PARTS` | `1000` | most parts of a merge |
| `MAX_WARNINGS` | `1000` | most warnings, or errors of `check`, a call returns; one more entry counts the rest |
| `JSON_VERSION` | `2` | the qpdf JSON version `info` reads |
| `METHODS` | `["aes256", "aes128"]` | the methods `encrypt` takes |
| `DEFAULT_DPI` | `150` | `render`'s default resolution |
| `MIN_DPI` | `36` | lowest resolution |
| `MAX_DPI` | `1200` | highest resolution |
| `MAX_PIXELS` | `200000000` | most pixels `render` draws for a page: the widest by the tallest asked for |

## The programs

| Function | Returns | Does |
|---|---|---|
| `qpdfVersion(p?)` | `string` | `qpdf --version`, checked against the supported range |
| `popplerVersion(p?)` | `string` | `pdftotext -v` and `pdftoppm -v`, checked to agree and against the floor |
| `detect(p?)` | `Pdftools` | `p` (`Pdftools{}`: the programs on `PATH`) with `qpdfVersion` and, when installed, `popplerVersion` |

## Inputs and targets

| Function | Returns | Does |
|---|---|---|
| `inputFile(p, opts?)` | `Input` | a PDF file, read where it is; `InputOptions{password: ...}` opens it |
| `inputBytes(data, opts?)` | `Input` | PDF bytes, written to a 0700 scratch directory for the call |

A call that writes a PDF takes a `Target` last: `Target{path: "out.pdf"}`
writes the file, left out (`Target{}`) the result comes back in
`Result.data`.

## Reading

| Function | Returns | Does |
|---|---|---|
| `info(p, input)` | `Info` | pages, sizes, rotation, encryption, outline, attachments, metadata, linearization |
| `check(p, input)` | `Check` | `qpdf --check`; problems are the result |

## Changing

| Function | Returns | Does |
|---|---|---|
| `select(p, input, pages, t?)` | `Result` | the pages given, in that order |
| `merge(p, parts, t?)` | `Result` | pages of several inputs (`Part{input: ..., pages: "1-3"}`) into one PDF |
| `split(p, input, every)` | `Split` | pieces of `every` pages |
| `splitRanges(p, input, ranges)` | `Split` | one piece per page range |
| `rotate(p, input, angle, pages, t?)` | `Result` | add a quarter, half or three-quarter turn |
| `setRotation(p, input, angle, pages, t?)` | `Result` | set the rotation |
| `encryption(userPassword, ownerPassword)` | `Encryption` | AES-256, every permission, the passwords checked |
| `encrypt(p, input, e, t?)` | `Result` | encrypt with AES-256 or AES-128 |
| `decrypt(p, input, t?)` | `Result` | remove the encryption |
| `linearize(p, input, t?)` | `Result` | fast web view |

## Text and images (poppler)

| Function | Returns | Does |
|---|---|---|
| `text(p, input, o?)` | `string` | `pdftotext -enc UTF-8`; pages end with a form feed |
| `textPages(p, input, o?)` | `list of string` | the text, one string per page |
| `render(p, input, o?)` | `list of Rendered` | `pdftoppm -png`: the pages as PNG bytes; qpdf reads their sizes first |
| `renderFiles(p, input, dir, o?)` | `list of string` | the pages as `page-<n>.png` files in `dir` |

## Types

### `Pdftools`

| Field | Meaning |
|---|---|
| `qpdf as string` | a name on `PATH` or a path with `/`; default `"qpdf"` |
| `pdftotext as string` | the same, `""` turns `text` off; default `"pdftotext"` |
| `pdftoppm as string` | the same, `""` turns `render` off; default `"pdftoppm"` |
| `timeoutMs as int` | deadline of one call, 0 for the default, `math.MAX_INT` for none |
| `maxOutput as int` | cap on what one call's runs write, 0 for the default, `math.MAX_INT` for `MAX_OUTPUT` |
| `qpdfVersion as string` | what `detect` read |
| `popplerVersion as string` | what `detect` read, `""` without poppler |

### `PdftoolsError`

| Field | Meaning |
|---|---|
| `kind as string` | always `"pdftools"` |
| `message as string` | `pdftools: ` and what went wrong |
| `reason as string` | `"input"`, `"start"`, `"password"`, `"pages"`, `"exit"`, `"data"`, `"output"` or `"version"` |
| `program as string` | `"qpdf"`, `"pdftotext"`, `"pdftoppm"`, or `""` |
| `exitCode as int` | the exit code of a failed run, else 0 |
| `stderr as string` | the error output, at most 4096 characters; `""` for a run that carried a password |

### `Input`

| Field | Meaning |
|---|---|
| `path as string` | the file, `""` for bytes |
| `data as bytes` | the bytes, empty for a file |
| `password as string` | the user or owner password, `""` for none |

### `InputOptions`

| Field | Meaning |
|---|---|
| `password as string` | the user or owner password; default `""`, none |

### `Target`

| Field | Meaning |
|---|---|
| `path as string` | the file to write; default `""`, bytes |

### `Result`

| Field | Meaning |
|---|---|
| `data as bytes` | the PDF returned as bytes, else empty |
| `path as string` | the file written, else `""` |
| `size as int` | the PDF's size in bytes |
| `warnings as list of string` | qpdf's warnings (exit code 3) |

### `Info`

| Field | Meaning |
|---|---|
| `pdfVersion as string` | `1.7` |
| `pages as list of Page` | in order |
| `objects as int` | the highest object number |
| `encrypted as bool` | whether it is encrypted |
| `security as Security` | method, key length, permissions |
| `linearized as bool` | holds a linearization dictionary |
| `outlines as list of Outline` | the bookmarks, flattened |
| `attachments as list of string` | embedded file names |
| `metadata as map of string to string` | the text entries of the document information |
| `warnings as list of string` | qpdf's warnings |

### `Page`

| Field | Meaning |
|---|---|
| `number as int` | from 1 |
| `width as float` | media box width in points |
| `height as float` | media box height in points |
| `rotation as int` | 0, 90, 180 or 270 |

### `Security`

| Field | Meaning |
|---|---|
| `method as string` | `"none"`, `"RC4"`, `"AESv2"`, `"AESv3"` |
| `bits as int` | key length, 0 when not encrypted |
| `userPasswordMatched as bool` | opened as the user |
| `ownerPasswordMatched as bool` | opened as the owner |
| `permissions as Permissions` | what is granted |

### `Permissions`

| Field | Meaning |
|---|---|
| `accessibility as bool` | extraction for accessibility |
| `extract as bool` | copying text and images |
| `printLow as bool` | printing at low resolution |
| `printHigh as bool` | printing at full resolution |
| `modify as bool` | any change |
| `modifyAnnotations as bool` | annotations |
| `modifyAssembly as bool` | inserting, rotating, deleting pages |
| `modifyForms as bool` | filling in forms |
| `modifyOther as bool` | other changes |

### `Outline`

| Field | Meaning |
|---|---|
| `title as string` | the title |
| `level as int` | 1 for a top entry |
| `page as int` | the target page, 0 for none |

### `Check`

| Field | Meaning |
|---|---|
| `ok as bool` | exit 0 and no warnings |
| `pdfVersion as string` | the header version, `""` if qpdf did not get that far |
| `encrypted as bool` | whether it is encrypted |
| `linearized as bool` | whether qpdf calls it linearized |
| `warnings as list of string` | what qpdf worked around |
| `errors as list of string` | what stopped it |

### `Encryption`

| Field | Meaning |
|---|---|
| `userPassword as string` | opens the PDF, `""` for none; not starting with `-` |
| `ownerPassword as string` | lifts the permissions; required, not starting with `-` |
| `method as string` | `"aes256"` (default) or `"aes128"` |
| `print as string` | `"full"` (default), `"low"`, `"none"` |
| `modify as string` | `"all"` (default), `"annotate"`, `"form"`, `"assembly"`, `"none"` |
| `extract as bool` | copying allowed; default `true` |
| `cleartextMetadata as bool` | XMP metadata left unencrypted; default `false` |

### `Part`

| Field | Meaning |
|---|---|
| `input as Input` | the PDF |
| `pages as string` | its pages; default `""`, all |

### `Piece`

| Field | Meaning |
|---|---|
| `pages as string` | the input pages it holds |
| `data as bytes` | the PDF |

### `Split`

| Field | Meaning |
|---|---|
| `pieces as list of Piece` | in order |
| `warnings as list of string` | qpdf's warnings |

### `TextOptions`

| Field | Meaning |
|---|---|
| `layout as bool` | `-layout`; default `false` |
| `first as int` | first page, 0 for the first |
| `last as int` | last page, 0 for the last |

### `RenderOptions`

| Field | Meaning |
|---|---|
| `dpi as int` | `MIN_DPI` to `MAX_DPI`; default `DEFAULT_DPI` |
| `first as int` | first page, 0 for the first |
| `last as int` | last page, 0 for the last |
| `gray as bool` | grayscale |

### `Rendered`

| Field | Meaning |
|---|---|
| `page as int` | the page number |
| `png as bytes` | the PNG image |

## Page ranges

`select`, `Part.pages`, `splitRanges`, `rotate` and `setRotation` take
qpdf's page ranges, checked before the run:

| Range | Pages |
|---|---|
| `3` | page 3 |
| `1-3,5` | 1, 2, 3, 5 |
| `r1` | the last |
| `z` | the last |
| `3-1` | 3, 2, 1 |
| `1-z:odd` | the odd pages; `:odd` / `:even` only at the end, for every second page of the whole range |
