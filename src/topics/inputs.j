# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - inputs: the PDFs a call reads (a file or bytes, with or
# without a password), where its result goes, page ranges, and the
# password and argument files that keep passwords off the command line.
# Spliced into pdftools.j via include.

/** The longest password the deck passes on, in bytes. */
export def const MAX_PASSWORD as int init 1024;

/** The most parts `merge` takes. */
export def const MAX_PARTS as int init 1000;

# a qpdf page range: comma-separated pages (`3`, `r1` from the end, `z`
# the last) and spans (`1-5`), then optionally `:even` or `:odd`, which takes
# every second page of the whole range and is refused anywhere but at its end
def const PAGE as string init '(z|r?[1-9][0-9]*)';
def const SPAN as string init PAGE + '(-' + PAGE + ')?';
def const PAGES as string init '^' + SPAN + '(,' + SPAN + ')*(:(even|odd))?$';

# the longest page range the deck passes on
def const MAX_PAGES_TEXT as int init 4096;

# how far into a file `%PDF-` may start, as readers allow
def const HEADER_WINDOW as int init 1024;

/**
 * A PDF to read: a file or bytes, and the password that opens it. Build it
 * with `inputFile` or `inputBytes`; exactly one of `path` and `data` is
 * set.
 *
 * @field path {string} the file, `""` for bytes
 * @field data {bytes} the PDF bytes, empty for a file
 * @field password {string} the user or owner password, `""` for none; never put on a command
 *   line
 */
export def struct Input {
    path as string,
    data as bytes,
    password as string
};

/**
 * How an input is opened.
 *
 * @field password {string} the user or owner password, `""` for none; at most `MAX_PASSWORD`
 *   bytes, no control characters
 */
export def struct InputOptions {
    password as string init ""
};

/**
 * Where a result goes: a file, or back to the caller as bytes. The calls
 * that write a PDF take it as their optional last argument; left out, the
 * result is returned as bytes.
 *
 * @field path {string} the file to write (one that exists is replaced), `""` for bytes
 */
export def struct Target {
    path as string init ""
};

/**
 * What a call that writes a PDF produced.
 *
 * @field data {bytes} the PDF, returned as bytes; empty for a file
 * @field path {string} the file written, for a `Target` with a path; `""` for bytes
 * @field size {int} the size of the PDF in bytes
 * @field warnings {list of string} what qpdf warned about (exit code 3), without its
 *   `WARNING: ` prefix; empty for a clean run, at most `MAX_WARNINGS` and one that counts the rest
 */
export def struct Result {
    data as bytes,
    path as string,
    size as int,
    warnings as list of string
};

/**
 * A PDF file, read where it is. A relative path is taken from the current
 * directory.
 *
 * @param p {string} the file
 * @param opts? {InputOptions} the password; left out, none
 * @return {Input} the input
 * @example
 *   def input as pdftools.Input init pdftools.inputFile("report.pdf");
 *   def locked as pdftools.Input init pdftools.inputFile(
 *       "locked.pdf",
 *       pdftools.InputOptions{password: $pw});
 */
export func inputFile(p as string, opts? as InputOptions) as Input {
    def none as bytes;
    return Input{path: $p, data: $none, password: $opts.password};
}

/**
 * PDF bytes, written to a file in a private scratch directory for the call
 * and removed after it.
 *
 * @param data {bytes} the PDF
 * @param opts? {InputOptions} the password; left out, none
 * @return {Input} the input
 * @example
 *   def input as pdftools.Input init pdftools.inputBytes(fs.readBytes("report.pdf"));
 */
export func inputBytes(data as bytes, opts? as InputOptions) as Input {
    return Input{path: "", data: $data, password: $opts.password};
}

/**
 * Refuse a password qpdf would not read back from a line of a file.
 *
 * @param password {string} the password
 * @param what {string} which one, for the message
 * @throws {PdftoolsError} kind "pdftools" (reason "input") for a control character or one
 *   longer than `MAX_PASSWORD` bytes
 */
func checkPassword(password as string, what as string) {
    if (len(encoding.encode("utf-8", $password)) > MAX_PASSWORD) {
        fail(
            "input",
            "the " + $what + " is longer than " + convert.toString(MAX_PASSWORD) + " bytes");
    }
    if (regex.matches(CONTROL, $password)) {
        fail("input", "the " + $what + " holds a control character");
    }
}

/**
 * Whether the first bytes of a file hold `%PDF-` within the first 1024.
 *
 * @param head {bytes} the first bytes
 * @return {bool} whether they do
 */
func pdfHeader(head as bytes) {
    return binary.contains($head, encoding.encode("utf-8", "%PDF-"));
}

/**
 * Refuse an input that is not exactly one of a file and bytes, a file that
 * is missing, content that is not a PDF, or a refused password.
 *
 * @param input {Input} the input
 * @throws {PdftoolsError} kind "pdftools" (reason "input") if it is refused
 */
func checkInput(input as Input) {
    if (($input.path == "") == (len($input.data) == 0)) {
        fail("input", "an input is a file or bytes, exactly one of them");
    }
    checkPassword($input.password, "password");
    if ($input.path == "") {
        if (not pdfHeader($input.data[..math.min(len($input.data), HEADER_WINDOW)])) {
            fail("input", "the input bytes are not a PDF: no %PDF- in the first 1024 bytes");
        }
        return;
    }
    if (regex.matches(CONTROL, $input.path)) {
        fail("input", "the input path holds a control character: " + shown($input.path));
    }
    if (not fs.isFile($input.path)) {
        fail("input", "the input " + shown($input.path) + " is not a file");
    }
    def head as bytes;
    try {
        def f as fs.File init fs.open($input.path, "read");
        defer fs.close($f);
        $head = fs.readBytes($f, HEADER_WINDOW);
    } catch (e) {
        if ($e.kind == "cancelled") {
            throw $e;
        }
        fail(
            "input",
            "cannot read the input " + shown($input.path) + ": " + cleaned($e.message, 200));
    }
    if (not pdfHeader($head)) {
        fail(
            "input",
            "the input " + shown($input.path) + " is not a PDF: no %PDF- in the first 1024 bytes");
    }
}

/**
 * Refuse a target path with a control character, or in a directory that
 * does not exist or this user cannot write in: a file is made there and
 * removed again, before any program runs.
 *
 * @param t {Target} the target
 * @throws {PdftoolsError} kind "pdftools" (reason "input") if it is refused
 */
func checkTarget(t as Target) {
    if ($t.path == "") {
        return;
    }
    if (regex.matches(CONTROL, $t.path)) {
        fail("input", "the target path holds a control character: " + shown($t.path));
    }
    if (fs.isDir($t.path)) {
        fail("input", "the target " + shown($t.path) + " is a directory");
    }
    def parent as string init path.dir(absolute($t.path));
    if (not fs.isDir($parent)) {
        fail("input", "the target's directory " + shown($parent) + " does not exist");
    }
    try {
        fs.remove(fs.makeTempFile($parent, ".pdftools-"));
    } catch (e) {
        if ($e.kind == "cancelled") {
            throw $e;
        }
        fail(
            "input",
            "cannot write in the target's directory " + shown($parent) + ": " +
                cleaned($e.message, 200));
    }
}

/**
 * Refuse a page range qpdf would read as something else.
 *
 * @param pages {string} the range: `1-3,5`, `r1` (the last), `z`, `1-z:odd`
 * @throws {PdftoolsError} kind "pdftools" (reason "input") if it is not one
 */
func checkPages(pages as string) {
    if (len($pages) > MAX_PAGES_TEXT or not regex.matches(PAGES, $pages)) {
        fail(
            "input",
            "a page range is pages and spans such as 1-3,5,r1,z or 1-z:odd, got " + shown($pages));
    }
}

/**
 * A path made absolute against the current directory, so that no program
 * reads it as an option or a `@file` argument.
 *
 * @param p {string} the path
 * @return {string} the absolute path
 */
func absolute(p as string) {
    if (path.isAbs($p)) {
        return $p;
    }
    return path.join(os.cwd(), $p);
}

/**
 * The file a program reads for an input: the caller's, as an absolute
 * path, or the bytes written to `in/<n>.pdf` in the scratch directory.
 *
 * @param j {Job} the call
 * @param input {Input} the input, checked
 * @return {string} the file
 */
func staged(j as Job, input as Input) {
    if ($input.path != "") {
        return absolute($input.path);
    }
    def file as string init $j.dir + "/in/" + convert.toString(len(fs.list($j.dir + "/in"))) +
        ".pdf";
    fs.writeNew($file, $input.data);
    return $file;
}

/**
 * A file only this user can read, in the scratch directory, holding
 * secret text: a password file or a qpdf argument file. It is created
 * empty, set to 0600, then filled.
 *
 * @param j {Job} the call
 * @param text {string} the content
 * @return {string} the file
 */
func secretFile(j as Job, text as string) {
    def n as int init 0;
    while (fs.exists($j.dir + "/secret-" + convert.toString($n))) {
        $n = $n + 1;
    }
    def file as string init $j.dir + "/secret-" + convert.toString($n);
    fs.writeNew($file, "");
    fs.chmod($file, 0o600);
    fs.writeString($file, $text);
    return $file;
}

/**
 * The qpdf words that open an input: `--password-file=F` with the password
 * on the first line of a 0600 file, or nothing without a password.
 *
 * @param j {Job} the call
 * @param input {Input} the input, checked
 * @return {list of string} the words, before the input file
 */
func passwordArgs(j as Job, input as Input) {
    if ($input.password == "") {
        return [];
    }
    return ["--password-file=" + secretFile($j, $input.password + "\n")];
}

/**
 * A qpdf argument file (`@file`, one argument per line, mode 0600) holding
 * words that may carry passwords, so that none reaches the command line.
 *
 * @param j {Job} the call
 * @param words {list of string} the arguments, checked to hold no newline
 * @return {string} the `@file` word
 */
func argumentFile(j as Job, words as list of string) {
    return "@" + secretFile($j, strings.join($words, "\n") + "\n");
}

/**
 * Hand a result over: the bytes, or the file moved (or copied) to the
 * target.
 *
 * @param file {string} the result in the scratch directory
 * @param t {Target} the target, checked
 * @param warnings {list of string} qpdf's warnings
 * @return {Result} the result
 * @throws {PdftoolsError} kind "pdftools": "data" if the file is missing or not a PDF, "output"
 *   if it cannot be written to the target
 * @throws {Error} kind "limit" for bytes past `MAX_READ`
 */
func delivered(file as string, t as Target, warnings as list of string) {
    if (not fs.isFile($file)) {
        malformed("qpdf", "no output file was written");
    }
    def size as int init fs.stat($file).size;
    def none as bytes;
    if ($t.path != "") {
        checkWritten($file);
        try {
            place($file, absolute($t.path));
        } catch (e) {
            if ($e.kind == "cancelled") {
                throw $e;
            }
            fail(
                "output",
                "cannot write the result to " + shown($t.path) + ": " + cleaned($e.message, 200));
        }
        return Result{data: $none, path: $t.path, size: $size, warnings: $warnings};
    }
    if ($size > MAX_READ) {
        throw Error{
            kind: "limit",
            message: "pdftools: the result is " + convert.toString($size) + " bytes, more than " +
                convert.toString(MAX_READ) + " to return; write it to a file"
        };
    }
    def data as bytes init fs.readBytes($file);
    if (not pdfHeader($data[..math.min(len($data), HEADER_WINDOW)])) {
        malformed("qpdf", "the output file is not a PDF");
    }
    return Result{data: $data, path: "", size: $size, warnings: $warnings};
}

/**
 * Refuse a written file that does not start like a PDF.
 *
 * @param file {string} the file
 * @throws {PdftoolsError} kind "pdftools" (reason "data") if it does not
 */
func checkWritten(file as string) {
    def f as fs.File init fs.open($file, "read");
    defer fs.close($f);
    if (not pdfHeader(fs.readBytes($f, HEADER_WINDOW))) {
        malformed("qpdf", "the output file is not a PDF");
    }
}

/**
 * Move a file to its destination: a rename, or, across file systems, a
 * copy to a temporary name next to it and a rename, so the destination
 * never holds half a file.
 *
 * @param src {string} the file
 * @param dest {string} where it goes
 */
func place(src as string, dest as string) {
    try {
        fs.rename($src, $dest);
        return;
    } catch (e) {
        if ($e.kind == "cancelled") {
            throw $e;
        }
    }
    def tmp as string init fs.makeTempFile(path.dir($dest), ".pdftools-");
    errdefer fs.remove($tmp);
    def source as fs.File init fs.open($src, "read");
    defer fs.close($source);
    def dst as fs.File init fs.open($tmp, "write");
    defer fs.close($dst);
    def done as bool init false;
    while (not $done) {
        def chunk as bytes init fs.readBytes($source, 1048576);
        if (len($chunk) == 0) {
            $done = true;
        } else {
            fs.writeBytes($dst, $chunk);
        }
    }
    fs.sync($dst);
    fs.chmod($tmp, fs.stat($src).mode & 0o777);
    fs.rename($tmp, $dest);
}
