# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - core: the programs and their settings, the errors, one way to
# run a program with a deadline and a cap, the versions and `detect`.
# Spliced into pdftools.j via include.

/** How long one call may take by default, in milliseconds: five minutes. */
export def const DEFAULT_TIMEOUT_MS as int init 300000;

/** The most one call's runs may write by default, all files together: 256 MiB. */
export def const DEFAULT_MAX_OUTPUT as int init 268435456;

/** The largest output cap: 1 GiB. A single file read into memory stays under 256 MiB. */
export def const MAX_OUTPUT as int init 1073741824;

/** The most a result read into memory may hold: 256 MiB, what `fs.readBytes` reads. */
export def const MAX_READ as int init 268435456;

/** The oldest supported qpdf: JSON version 2 and `--json-key=qpdf` came with 11.0.0. */
export def const QPDF_MIN_VERSION as string init "11.0.0";

/** The first unsupported qpdf: a new major may change the JSON or the exit codes. */
export def const QPDF_BELOW_VERSION as string init "13.0.0";

/** The oldest supported poppler: the oldest tested (Debian bullseye). */
export def const POPPLER_MIN_VERSION as string init "20.09.0";

# what `qpdf --version` prints on its first line
def const QPDF_VERSION_LINE as string init '^qpdf version ([0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6})$';

# what `pdftotext -v` and `pdftoppm -v` print on their first line
def const POPPLER_VERSION_LINE as string init
    '^(pdftotext|pdftoppm) version ([0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6})$';

# a version as the settings hold it
def const VERSION_FORMAT as string init '^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$';

# control characters (C0, DEL, C1)
def const CONTROL as string init '[\x00-\x1f\x7f-\x9f]';

# what an error message never shows: control characters and the bidi marks,
# embeddings, overrides and isolates that reorder a terminal line
def const UNSHOWN as string init '[\x00-\x1f\x7f-\x9f\x{200e}\x{200f}' +
    '\x{202a}-\x{202e}\x{2066}-\x{2069}]';

# the most of a stream an error keeps in its `stderr` field
def const MAX_ERROR_TEXT as int init 4096;

# the most of a run's error output that is read: this much from its start and,
# past it, the last lines, which say why a run failed
def const MAX_ERROR_OUTPUT as int init 4194304;
def const ERROR_OUTPUT_END as int init 65536;

# how long a stopped process gets after SIGTERM before SIGKILL
def const STOP_GRACE_MS as int init 1000;

# the longest pause between two looks at a running process, in milliseconds
def const MAX_PAUSE_MS as int init 64;

/**
 * The programs and how to run them. `Pdftools{}` is qpdf, pdftotext and
 * pdftoppm on `PATH` with the default deadline and cap; `detect` fills in
 * the versions. Every call checks the fields again, so they may be set
 * directly.
 *
 * @field qpdf {string} qpdf: a name looked up on `PATH`, or a path holding a `/`
 * @field pdftotext {string} poppler's pdftotext, the same way; `""` turns `text` off
 * @field pdftoppm {string} poppler's pdftoppm, the same way; `""` turns `render` off
 * @field timeoutMs {int} the deadline of one call, all its runs together; 0 for
 *   `DEFAULT_TIMEOUT_MS`, `math.MAX_INT` for none
 * @field maxOutput {int} the cap on what one call's runs write, every file and stream together;
 *   0 for `DEFAULT_MAX_OUTPUT`, `math.MAX_INT` for the largest, `MAX_OUTPUT`
 * @field qpdfVersion {string} the qpdf version `detect` read, such as `12.2.0`; `""` before
 * @field popplerVersion {string} the poppler version `detect` read; `""` before, or when poppler is
 *   not installed or turned off
 */
export def struct Pdftools {
    qpdf as string init "qpdf",
    pdftotext as string init "pdftotext",
    pdftoppm as string init "pdftoppm",
    timeoutMs as int init 0,
    maxOutput as int init 0,
    qpdfVersion as string init "",
    popplerVersion as string init ""
};

/**
 * A failed call. Every error of kind `"pdftools"` is one, so its fields are
 * safe to read once the kind matches. The deadline is kind `"timeout"`,
 * the output cap kind `"limit"`.
 *
 * @field kind {string} always `"pdftools"`
 * @field message {string} `pdftools: ` and what went wrong
 * @field reason {string} `"input"` (a value refused before anything ran), `"start"` (a program
 *   is missing or cannot start), `"password"` (the PDF is encrypted and no password, or a wrong
 *   one, was given), `"pages"` (a page range the document does not have), `"exit"` (a failed
 *   run), `"data"` (output that is not what the program writes), `"output"` (the result could not
 *   be written to the caller's file or directory) or `"version"` (outside the supported range)
 * @field program {string} the program the error is about (`"qpdf"`, `"pdftotext"`, `"pdftoppm"`),
 *   `""` for an input refused before any run
 * @field exitCode {int} the exit code for `"exit"`, `"password"` and `"pages"` from a run, 0
 *   otherwise
 * @field stderr {string} the error output, cut to 4096 characters; `""` if none, and for a run
 *   that carried a password
 */
export def struct PdftoolsError {
    kind as string,
    message as string,
    reason as string,
    program as string,
    exitCode as int,
    stderr as string
};

/**
 * Throw a pdftools error without a program, exit code or output.
 *
 * @param reason {string} the reason, as `PdftoolsError` lists them
 * @param message {string} what went wrong, without the `pdftools: ` prefix
 * @throws {PdftoolsError} kind "pdftools", always
 */
func fail(reason as string, message as string) {
    failWith($reason, "", $message, 0, "");
}

/**
 * Throw a pdftools error.
 *
 * @param reason {string} the reason, as `PdftoolsError` lists them
 * @param program {string} the program, `""` for none
 * @param message {string} what went wrong, without the `pdftools: ` prefix
 * @param exitCode {int} the exit code, 0 for none
 * @param stderr {string} the error output, `""` for none
 * @throws {PdftoolsError} kind "pdftools", always
 */
func failWith(
    reason as string,
    program as string,
    message as string,
    exitCode as int,
    stderr as string) {
    def kept as string init $stderr;
    if (len($kept) > MAX_ERROR_TEXT) {
        $kept = $kept[..MAX_ERROR_TEXT];
    }
    throw PdftoolsError{
        kind: "pdftools",
        message: "pdftools: " + $message,
        reason: $reason,
        program: $program,
        exitCode: $exitCode,
        stderr: $kept
    };
}

/**
 * Throw the error of output that is not what a program writes.
 *
 * @param program {string} the program
 * @param why {string} what is wrong with it
 * @throws {PdftoolsError} kind "pdftools" (reason "data"), always
 */
func malformed(program as string, why as string) {
    failWith("data", $program, $program + ": unexpected output: " + $why, 0, "");
}

/**
 * The lines of a text that hold more than white space, trimmed.
 *
 * @param s {string} the text
 * @return {list of string} the lines
 */
func lines(s as string) {
    def out as list of string init [];
    for (def line in strings.split($s, "\n")) {
        def t as string init strings.trim($line);
        if ($t != "") {
            $out[] = $t;
        }
    }
    return $out;
}

/**
 * The last line of a text that holds more than white space.
 *
 * @param s {string} the text
 * @return {string} the line, trimmed; `""` if there is none
 */
func lastLine(s as string) {
    def all as list of string init lines($s);
    if (len($all) == 0) {
        return "";
    }
    return $all[len($all) - 1];
}

/**
 * Text quoted for an error message: at most 200 characters, control and
 * bidi characters as `?`.
 *
 * @param s {string} the text
 * @return {string} the text in double quotes
 */
func shown(s as string) {
    return "\"" + cleaned($s, 200) + "\"";
}

/**
 * Text cut to a length, with control and bidi characters as `?`.
 *
 * @param s {string} the text
 * @param most {int} the longest result, before the `...`
 * @return {string} the cleaned text
 */
func cleaned(s as string, most as int) {
    def t as string init $s;
    if (len($t) > $most) {
        $t = $t[..$most] + "...";
    }
    return regex.replace(UNSHOWN, $t, "?");
}

/**
 * A setting or its default when it is 0.
 *
 * @param value {int} the setting
 * @param fallback {int} the default
 * @return {int} the value to use
 */
func orDefault(value as int, fallback as int) {
    if ($value == 0) {
        return $fallback;
    }
    return $value;
}

/**
 * Error output as text for a message. The programs write file names and
 * messages unchecked, so bytes that are not UTF-8 are read as ISO 8859-1
 * here; the output the deck parses is held to UTF-8.
 *
 * @param b {bytes} the bytes
 * @return {string} the text
 */
func errorText(b as bytes) {
    try {
        return encoding.decode("utf-8", $b);
    } catch (e) {
        return encoding.decode("iso-8859-1", $b);
    }
}

/**
 * Output bytes as UTF-8 text.
 *
 * @param b {bytes} the bytes
 * @param program {string} the program that wrote them
 * @param what {string} the output, for the message
 * @return {string} the text
 * @throws {PdftoolsError} kind "pdftools" (reason "data") if they are not UTF-8
 */
func utf8(b as bytes, program as string, what as string) {
    try {
        return encoding.decode("utf-8", $b);
    } catch (e) {
        if ($e.kind != "encoding") {
            throw $e;
        }
        malformed($program, "the " + $what + " is not UTF-8");
    }
}

# --- the programs ------------------------------------------------------------

/**
 * Refuse a program field that is not a name or a path.
 *
 * @param field {string} the field, for the message
 * @param value {string} its value
 * @param optional {bool} whether `""` (off) is allowed
 * @throws {PdftoolsError} kind "pdftools" (reason "input") if it is refused
 */
func checkProgram(field as string, value as string, optional as bool) {
    if ($value == "" and $optional) {
        return;
    }
    if ($value == "" or regex.matches(CONTROL, $value)) {
        fail(
            "input",
            "the " + $field + " program is a name or a path without control characters, got " +
                shown($value));
    }
}

/**
 * Refuse a version field that is neither `""` nor three numbers.
 *
 * @param field {string} the field, for the message
 * @param value {string} its value
 * @throws {PdftoolsError} kind "pdftools" (reason "input") if it is refused
 */
func checkVersionField(field as string, value as string) {
    if ($value != "" and not regex.matches(VERSION_FORMAT, $value)) {
        fail("input", "the " + $field + " is a version such as 12.2.0, got " + shown($value));
    }
}

/**
 * Refuse settings whose fields do not hold one of their documented values.
 *
 * @param p {Pdftools} the settings
 * @throws {PdftoolsError} kind "pdftools" (reason "input") for a refused field
 */
func checkPdftools(p as Pdftools) {
    checkProgram("qpdf", $p.qpdf, false);
    checkProgram("pdftotext", $p.pdftotext, true);
    checkProgram("pdftoppm", $p.pdftoppm, true);
    if ($p.timeoutMs < 0) {
        fail("input", "the deadline is negative");
    }
    if ($p.maxOutput < 0 or ($p.maxOutput > MAX_OUTPUT and $p.maxOutput != math.MAX_INT)) {
        fail(
            "input",
            "the output cap is 0 (the default) to " + convert.toString(MAX_OUTPUT) +
                ", or math.MAX_INT for the largest, got " + convert.toString($p.maxOutput));
    }
    checkVersionField("qpdf version", $p.qpdfVersion);
    checkVersionField("poppler version", $p.popplerVersion);
}

/**
 * The program to start, as an absolute path (it runs in the scratch
 * directory): a path as given, or a name found on `PATH`.
 *
 * @param label {string} the program's role, for the error: `qpdf`, `pdftotext`, `pdftoppm`
 * @param name {string} the program
 * @return {string} its path
 * @throws {PdftoolsError} kind "pdftools" (reason "start") if there is no executable file
 */
func programPath(label as string, name as string) {
    def package as string init "qpdf";
    if ($label != "qpdf") {
        $package = "poppler (poppler-utils)";
    }
    if (strings.contains($name, "/")) {
        if (fs.isFile($name) and (fs.stat($name).mode & 0o111) != 0) {
            return absolute($name);
        }
        failWith(
            "start",
            $label,
            "cannot run " + $label + " " + shown($name) + ": not an executable file; " +
                $package + " is needed",
            0,
            "");
    }
    for (def dir in strings.split(os.getEnv("PATH"), ":")) {
        if ($dir == "") {
            continue;
        }
        def candidate as string init $dir + "/" + $name;
        if (fs.isFile($candidate) and (fs.stat($candidate).mode & 0o111) != 0) {
            return absolute($candidate);
        }
    }
    failWith(
        "start",
        $label,
        "cannot run " + $label + " " + shown($name) + ": not found on PATH; " + $package +
            " is needed",
        0,
        "");
}

# --- running them ------------------------------------------------------------

/**
 * One call: its scratch directory and when it started.
 *
 * @field dir {string} the scratch directory (0700), with `in/` for inputs and `out/` for what
 *   the programs write
 * @field started {time.Time} when the call started, for its deadline
 */
def struct Job {
    dir as string,
    started as time.Time
};

/**
 * What one run left.
 *
 * @field exitCode {int} the exit code
 * @field stdout {bytes} the standard output
 * @field stderr {string} the error output, as text for messages; past `MAX_ERROR_OUTPUT` bytes
 *   its start and its last lines
 * @field cut {bool} whether error output was left out of `stderr`
 * @field secrets {list of string} the passwords the run carried (`secretsOf`); its error output
 *   then stays out of every error, and lines naming one out of every result
 */
def struct Ran {
    exitCode as int,
    stdout as bytes,
    stderr as string,
    cut as bool init false,
    secrets as list of string init []
};

/**
 * A private scratch directory (mode 0700) for one call, with empty `in`
 * and `out` directories.
 *
 * @param started {time.Time} when the call started
 * @return {Job} the call; the caller removes `dir`
 * @throws {PdftoolsError} kind "pdftools" (reason "start") if it cannot be made
 */
func job(started as time.Time) {
    try {
        def d as string init fs.makeTempDir("", "jennifer-pdftools-");
        if ((fs.stat($d).mode & 0o777) != 0o700) {
            fs.chmod($d, 0o700);
        }
        fs.mkdir($d + "/in");
        fs.mkdir($d + "/out");
        return Job{dir: $d, started: $started};
    } catch (e) {
        if ($e.kind == "cancelled") {
            throw $e;
        }
        fail("start", "cannot make a scratch directory: " + cleaned($e.message, 200));
    }
}

/**
 * Milliseconds since a moment.
 *
 * @param since {time.Time} the moment
 * @return {int} the milliseconds
 */
func elapsed(since as time.Time) {
    return time.milliseconds(time.sub(time.now(), $since));
}

/**
 * Run a program with its streams in `out/<n>.stdout` and `.stderr`, as a
 * process group leader in the scratch directory, waiting in growing slices
 * (1 to 64 ms) until it ends, the call's deadline passes or everything in
 * `out/` together, subdirectories included, grows past the cap. At the
 * deadline, the cap or any error (a cancelled task too) the group is
 * stopped (`halt`); after a normal exit what is left of the group gets
 * SIGKILL (`reap`).
 *
 * @param p {Pdftools} the settings, checked
 * @param j {Job} the call
 * @param label {string} `qpdf`, `pdftotext` or `pdftoppm`
 * @param program {string} the program's field
 * @param args {list of string} the arguments after the program
 * @return {Ran} the exit code and both streams
 * @throws {PdftoolsError} kind "pdftools" (reason "start") if the program cannot start
 * @throws {Error} kind "timeout" at the deadline, kind "limit" past the cap or for too many open
 *   processes
 */
func execute(p as Pdftools, j as Job, label as string, program as string, args as list of string) {
    def path as string init programPath($label, $program);
    def argv as list of string init lists.concat([$path], $args);
    def out as string init $j.dir + "/out";
    def stem as string init $out + "/" + convert.toString(runsIn($out)) + "." + $label;
    def most as int init capOf($p);
    def deadline as int init orDefault($p.timeoutMs, DEFAULT_TIMEOUT_MS);
    checkDeadline($j, $deadline);
    def proc as os.Process;
    try {
        $proc = os.spawn(
            $argv,
            os.SpawnOptions{
                stdout: $stem + ".stdout",
                stderr: $stem + ".stderr",
                dir: $j.dir,
                group: true
            });
    } catch (e) {
        if ($e.kind != "runtime") {
            throw $e;
        }
        failWith(
            "start",
            $label,
            "cannot run " + shown($path) + ": " + cleaned($e.message, 200),
            0,
            "");
    }
    errdefer halt($proc);
    def pause as int init 1;
    def r as os.BytesResult;
    def done as bool init false;
    while (not $done) {
        overCap($out, $most);
        def slice as int init $pause;
        if ($deadline != math.MAX_INT) {
            def left as int init checkDeadline($j, $deadline);
            if ($left < $slice) {
                $slice = $left;
            }
        }
        try {
            $r = os.waitBytesTimeout($proc, $slice);
            $done = true;
        } catch (e) {
            if ($e.kind != "timeout") {
                throw $e;
            }
        }
        if ($pause < MAX_PAUSE_MS) {
            $pause = $pause * 2;
        }
    }
    reap($proc);
    overCap($out, $most);
    return Ran{
        exitCode: $r.exitCode,
        stdout: fs.readBytes($stem + ".stdout"),
        stderr: errorOutput($stem + ".stderr"),
        cut: fs.stat($stem + ".stderr").size > MAX_ERROR_OUTPUT
    };
}

/**
 * The error output of a run as text: all of it, or, past
 * `MAX_ERROR_OUTPUT` bytes, the whole lines at its start and those in its
 * last `ERROR_OUTPUT_END` bytes.
 *
 * @param file {string} the file it went to
 * @return {string} the text
 */
func errorOutput(file as string) {
    def size as int init fs.stat($file).size;
    def f as fs.File init fs.open($file, "read");
    defer fs.close($f);
    def head as bytes init fs.readBytes($f, MAX_ERROR_OUTPUT);
    if ($size <= MAX_ERROR_OUTPUT) {
        return errorText($head);
    }
    fs.seek($f, math.max(MAX_ERROR_OUTPUT, $size - ERROR_OUTPUT_END));
    def tail as bytes init fs.readBytes($f, ERROR_OUTPUT_END);
    # cut between lines, so that no character is cut in two
    def upTo as int init len($head);
    while ($upTo > 0 and $head[$upTo - 1] != 0x0a) {
        $upTo = $upTo - 1;
    }
    def after as int init binary.indexOf($tail, encoding.encode("utf-8", "\n")) + 1;
    return errorText($head[..$upTo]) + errorText($tail[$after..]);
}

/**
 * The output cap of the settings: the default for 0, `MAX_OUTPUT` for
 * `math.MAX_INT`.
 *
 * @param p {Pdftools} the settings, checked
 * @return {int} the cap in bytes
 */
func capOf(p as Pdftools) {
    if ($p.maxOutput == math.MAX_INT) {
        return MAX_OUTPUT;
    }
    return orDefault($p.maxOutput, DEFAULT_MAX_OUTPUT);
}

/**
 * How many runs a call has made: the error output files in its `out/`.
 *
 * @param out {string} the directory
 * @return {int} the count
 */
func runsIn(out as string) {
    def n as int init 0;
    for (def name in fs.list($out)) {
        if (strings.endsWith($name, ".stderr")) {
            $n = $n + 1;
        }
    }
    return $n;
}

/**
 * Throw `"timeout"` once a call's deadline has passed.
 *
 * @param j {Job} the call
 * @param deadline {int} its deadline in milliseconds, `math.MAX_INT` for none
 * @return {int} the milliseconds left
 * @throws {Error} kind "timeout" when none are left
 */
func checkDeadline(j as Job, deadline as int) {
    if ($deadline == math.MAX_INT) {
        return math.MAX_INT;
    }
    def left as int init $deadline - elapsed($j.started);
    if ($left <= 0) {
        throw Error{
            kind: "timeout",
            message: "pdftools: no result after " + convert.toString($deadline) + " ms, stopped"
        };
    }
    return $left;
}

/**
 * Throw `"limit"` when the files the programs wrote have grown past the
 * cap, all together, those in subdirectories (`split`'s pieces,
 * `render`'s pages) too.
 *
 * @param out {string} the directory they write to
 * @param most {int} the cap
 * @throws {Error} kind "limit" if they are larger
 */
func overCap(out as string, most as int) {
    def total as int init 0;
    for (def entry in fs.walk($out)) {
        if (not $entry.isDir) {
            $total = $total + $entry.size;
        }
    }
    if ($total > $most) {
        throw Error{
            kind: "limit",
            message: "pdftools: the output passed the " + convert.toString($most) +
                "-byte cap, stopped"
        };
    }
}

/**
 * Stop a process group that may still run: SIGTERM, a grace period of
 * `STOP_GRACE_MS` for the leader, then SIGKILL to the whole group
 * (`reap`). In a cancelled task the timed wait throws: there the grace
 * period is cut short and SIGKILL follows SIGTERM at once. Never throws, so it can run as an
 * `errdefer` behind any error.
 *
 * @param proc {os.Process} the process
 */
func halt(proc as os.Process) {
    try {
        if (not os.poll($proc)) {
            os.signal($proc, "term");
            ended($proc);
        }
    } catch (e) {
        reap($proc);
        return;
    }
    reap($proc);
}

/**
 * SIGKILL to the whole process group, always: a member may ignore SIGTERM
 * or outlive the leader (a background child of a normal exit too). Then
 * wait for the leader and release it. Never throws.
 *
 * @param proc {os.Process} the process
 */
func reap(proc as os.Process) {
    try {
        os.signal($proc, "kill");
    } catch (e) {
        collect($proc);
        return;
    }
    collect($proc);
}

/**
 * Wait for a process that has been sent SIGKILL and release it. Never
 * throws.
 *
 * @param proc {os.Process} the process
 */
func collect(proc as os.Process) {
    try {
        os.waitBytes($proc);
        os.release($proc);
    } catch (e) {
        return;
    }
}

/**
 * Wait up to `STOP_GRACE_MS` for a process to end; in a cancelled task it
 * returns at once.
 *
 * @param proc {os.Process} the process
 * @return {bool} whether it ended in time
 */
func ended(proc as os.Process) {
    try {
        os.waitBytesTimeout($proc, STOP_GRACE_MS);
        return true;
    } catch (e) {
        return os.poll($proc);
    }
}

# --- versions ----------------------------------------------------------------

/**
 * The numbers of a version.
 *
 * @param v {string} the version, such as `12.2.0`
 * @return {list of int} major, minor and patch
 */
func numbers(v as string) {
    def m as regex.Match init regex.find('^([0-9]+)\.([0-9]+)\.([0-9]+)', $v);
    return [convert.toInt($m.groups[0]), convert.toInt($m.groups[1]), convert.toInt($m.groups[2])];
}

/**
 * Whether one version comes before another, by major, minor and patch.
 *
 * @param a {string} the one
 * @param b {string} the other
 * @return {bool} whether `a` is older
 */
func older(a as string, b as string) {
    def x as list of int init numbers($a);
    def y as list of int init numbers($b);
    for (def i in 0..3) {
        if ($x[$i] != $y[$i]) {
            return $x[$i] < $y[$i];
        }
    }
    return false;
}

/**
 * Refuse a qpdf version outside the supported range.
 *
 * @param v {string} the version
 * @throws {PdftoolsError} kind "pdftools" (reason "version") if it is older than
 *   `QPDF_MIN_VERSION` or not older than `QPDF_BELOW_VERSION`
 */
func checkQpdfVersion(v as string) {
    if (older($v, QPDF_MIN_VERSION) or not older($v, QPDF_BELOW_VERSION)) {
        failWith(
            "version",
            "qpdf",
            "qpdf " + cleaned($v, 80) + " is not supported: the deck needs " + QPDF_MIN_VERSION +
                " or newer, older than " + QPDF_BELOW_VERSION,
            0,
            "");
    }
}

/**
 * Refuse a poppler version older than the oldest supported.
 *
 * @param v {string} the version
 * @throws {PdftoolsError} kind "pdftools" (reason "version") if it is older than
 *   `POPPLER_MIN_VERSION`
 */
func checkPopplerVersion(v as string) {
    if (older($v, POPPLER_MIN_VERSION)) {
        failWith(
            "version",
            "pdftotext",
            "poppler " + cleaned($v, 80) + " is not supported: the deck needs " +
                POPPLER_MIN_VERSION + " or newer",
            0,
            "");
    }
}

/**
 * The version in what `qpdf --version` prints: the first line,
 * `qpdf version 12.2.0`.
 *
 * @param s {string} its standard output
 * @return {string} the version
 * @throws {PdftoolsError} kind "pdftools" (reason "data") if the first line is not one
 */
func qpdfVersionOf(s as string) {
    def first as string init strings.split($s, "\n")[0];
    def m as regex.Match init regex.find(QPDF_VERSION_LINE, $first);
    if ($m.start == -1) {
        malformed(
            "qpdf",
            "--version starts with " + shown($first) + ", not qpdf version and a version");
    }
    return $m.groups[0];
}

/**
 * The version in what `pdftotext -v` or `pdftoppm -v` prints: the first
 * line, `pdftotext version 25.03.0`, on the error output.
 *
 * @param label {string} `pdftotext` or `pdftoppm`
 * @param s {string} its output
 * @return {string} the version
 * @throws {PdftoolsError} kind "pdftools" (reason "data") if the first line is not that
 *   program's
 */
func popplerVersionOf(label as string, s as string) {
    def first as string init strings.split($s, "\n")[0];
    def m as regex.Match init regex.find(POPPLER_VERSION_LINE, $first);
    if ($m.start == -1 or $m.groups[0] != $label) {
        malformed($label, "-v starts with " + shown($first) + ", not " + $label + " version");
    }
    return $m.groups[1];
}

/**
 * Run one program once in a scratch directory of its own and return what
 * it left.
 *
 * @param p {Pdftools} the settings, checked
 * @param started {time.Time} when the call it belongs to started
 * @param label {string} `qpdf`, `pdftotext` or `pdftoppm`
 * @param program {string} the program's field
 * @param args {list of string} the arguments
 * @return {Ran} what the run left
 * @throws {PdftoolsError} kind "pdftools" (reason "start") if the program cannot start
 * @throws {Error} kind "timeout" and "limit", as `execute`
 */
func query(
    p as Pdftools,
    started as time.Time,
    label as string,
    program as string,
    args as list of string) {
    def j as Job init job($started);
    defer fs.removeAll($j.dir);
    return execute($p, $j, $label, $program, $args);
}

/**
 * Throw the error of a version query that exited non-zero.
 *
 * @param label {string} the program
 * @param r {Ran} what the run left
 * @throws {PdftoolsError} kind "pdftools" (reason "exit"), always
 */
func queryFailed(label as string, r as Ran) {
    failWith(
        "exit",
        $label,
        $label + " exit " + convert.toString($r.exitCode) + ": " +
            cleaned(lastLine($r.stderr), 300),
        $r.exitCode,
        $r.stderr);
}

/**
 * Run `qpdf --version` and check the version against the supported range,
 * `QPDF_MIN_VERSION` up to, not including, `QPDF_BELOW_VERSION`.
 *
 * @param p? {Pdftools} the settings; left out, `Pdftools{}`
 * @return {string} the version, such as `12.2.0`
 * @throws {PdftoolsError} kind "pdftools": "input" for refused settings, "start" if qpdf is
 *   missing, "exit" for a non-zero exit, "data" for output that is not a version, "version"
 *   outside the range
 * @throws {Error} kind "timeout" at the deadline, kind "limit" past the cap
 * @example
 *   io.printf("qpdf %s\n", pdftools.qpdfVersion());
 */
export func qpdfVersion(p? as Pdftools) as string {
    return qpdfVersionFrom($p, time.now());
}

/**
 * `qpdfVersion` as part of a call.
 *
 * @param p {Pdftools} the settings
 * @param started {time.Time} when the call started
 * @return {string} the version
 * @throws {PdftoolsError} kind "pdftools", as `qpdfVersion`
 * @throws {Error} kind "timeout" and "limit", as `qpdfVersion`
 */
func qpdfVersionFrom(p as Pdftools, started as time.Time) {
    checkPdftools($p);
    def r as Ran init query($p, $started, "qpdf", $p.qpdf, ["--version"]);
    if ($r.exitCode != 0) {
        queryFailed("qpdf", $r);
    }
    def v as string init qpdfVersionOf(utf8($r.stdout, "qpdf", "standard output"));
    checkQpdfVersion($v);
    return $v;
}

/**
 * The version one poppler program reports with `-v`.
 *
 * @param p {Pdftools} the settings, checked
 * @param started {time.Time} when the call started
 * @param label {string} `pdftotext` or `pdftoppm`
 * @param program {string} the program's field
 * @return {string} the version
 * @throws {PdftoolsError} kind "pdftools": "start", "exit", "data"
 * @throws {Error} kind "timeout" and "limit", as `execute`
 */
func popplerProgramVersion(
    p as Pdftools,
    started as time.Time,
    label as string,
    program as string) {
    def r as Ran init query($p, $started, $label, $program, ["-v"]);
    if ($r.exitCode != 0) {
        queryFailed($label, $r);
    }
    def said as string init $r.stderr;
    if (strings.trim($said) == "") {
        $said = utf8($r.stdout, $label, "standard output");
    }
    return popplerVersionOf($label, $said);
}

/**
 * Run `pdftotext -v` and `pdftoppm -v` (each one that is not turned off),
 * check that they agree and that the version is not older than
 * `POPPLER_MIN_VERSION`.
 *
 * @param p? {Pdftools} the settings; left out, `Pdftools{}`
 * @return {string} the version, such as `25.03.0`
 * @throws {PdftoolsError} kind "pdftools": "input" for refused settings or both programs off,
 *   "start" if one is missing, "exit", "data" for output that is not a version or two versions,
 *   "version" for an older one
 * @throws {Error} kind "timeout" at the deadline, kind "limit" past the cap
 * @example
 *   io.printf("poppler %s\n", pdftools.popplerVersion());
 */
export func popplerVersion(p? as Pdftools) as string {
    return popplerVersionFrom($p, time.now());
}

/**
 * `popplerVersion` as part of a call.
 *
 * @param p {Pdftools} the settings
 * @param started {time.Time} when the call started
 * @return {string} the version
 * @throws {PdftoolsError} kind "pdftools", as `popplerVersion`
 * @throws {Error} kind "timeout" and "limit", as `popplerVersion`
 */
func popplerVersionFrom(p as Pdftools, started as time.Time) {
    checkPdftools($p);
    if ($p.pdftotext == "" and $p.pdftoppm == "") {
        fail("input", "pdftotext and pdftoppm are both turned off");
    }
    def v as string init "";
    if ($p.pdftotext != "") {
        $v = popplerProgramVersion($p, $started, "pdftotext", $p.pdftotext);
    }
    if ($p.pdftoppm != "") {
        def w as string init popplerProgramVersion($p, $started, "pdftoppm", $p.pdftoppm);
        if ($v != "" and $w != $v) {
            malformed("pdftoppm", "pdftoppm is poppler " + $w + ", pdftotext " + $v);
        }
        $v = $w;
    }
    checkPopplerVersion($v);
    return $v;
}

/**
 * Whether a poppler error means it is not there, rather than broken.
 *
 * @param e {PdftoolsError} the error
 * @return {bool} whether it is reason "start"
 */
func absent(e as PdftoolsError) {
    return $e.reason == "start";
}

/**
 * Read the qpdf version (checked against the supported range) and, when
 * poppler is installed, its version, and keep them in the settings. Call it
 * once and keep the result: a call on settings without a version it needs
 * runs that part again.
 *
 * @param p? {Pdftools} the settings; left out, `Pdftools{}`
 * @return {Pdftools} the settings with `qpdfVersion` filled in, and `popplerVersion` when
 *   poppler is installed (`""` when it is not, or turned off)
 * @throws {PdftoolsError} kind "pdftools", as `qpdfVersion`; as `popplerVersion` for a poppler
 *   that is installed but refused
 * @throws {Error} kind "timeout" and "limit", as `qpdfVersion`
 * @example
 *   def p as pdftools.Pdftools init pdftools.detect();
 *   io.printf("qpdf %s, poppler %s\n", $p.qpdfVersion, $p.popplerVersion);
 */
export func detect(p? as Pdftools) as Pdftools {
    def started as time.Time init time.now();
    def out as Pdftools init $p;
    $out.qpdfVersion = qpdfVersionFrom($p, $started);
    $out.popplerVersion = "";
    if ($p.pdftotext == "" and $p.pdftoppm == "") {
        return $out;
    }
    try {
        $out.popplerVersion = popplerVersionFrom($p, $started);
    } catch (e) {
        if ($e.kind != "pdftools") {
            throw $e;
        }
        def err as PdftoolsError init $e;
        if (not absent($err)) {
            throw $e;
        }
    }
    return $out;
}

/**
 * The settings with the qpdf version known, reading it only when missing.
 *
 * @param p {Pdftools} the settings
 * @param started {time.Time} when the call started
 * @return {Pdftools} the settings to use
 * @throws {PdftoolsError} kind "pdftools", as `qpdfVersion`
 */
func withQpdf(p as Pdftools, started as time.Time) {
    checkPdftools($p);
    def out as Pdftools init $p;
    if ($p.qpdfVersion == "") {
        $out.qpdfVersion = qpdfVersionFrom($p, $started);
    } else {
        checkQpdfVersion($p.qpdfVersion);
    }
    return $out;
}

/**
 * The settings with the poppler version known, reading it only when
 * missing; a poppler program that is needed and turned off is refused.
 *
 * @param p {Pdftools} the settings
 * @param started {time.Time} when the call started
 * @param label {string} the program needed: `pdftotext` or `pdftoppm`
 * @return {Pdftools} the settings to use
 * @throws {PdftoolsError} kind "pdftools": "start" when it is turned off, as `popplerVersion`
 *   otherwise
 */
func withPoppler(p as Pdftools, started as time.Time, label as string) {
    checkPdftools($p);
    if (($label == "pdftotext" and $p.pdftotext == "") or
        ($label == "pdftoppm" and $p.pdftoppm == "")) {
        failWith("start", $label, $label + " is turned off in the settings", 0, "");
    }
    def out as Pdftools init $p;
    if ($p.popplerVersion == "") {
        $out.popplerVersion = popplerVersionFrom($p, $started);
    } else {
        checkPopplerVersion($p.popplerVersion);
    }
    return $out;
}
