# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - qpdf: running qpdf and reading its exit codes and warnings,
# and the calls that write a PDF: select, merge, split, rotate, encrypt,
# decrypt, linearize. Spliced into pdftools.j via include.

/** The encryption methods `encrypt` takes: AES with a 256-bit key (R6) or a 128-bit key (R4). */
export def const METHODS as list of string init ["aes256", "aes128"];

# what stands for a warning or error line that names a password
def const WITHHELD as string init "(a line naming a password, withheld)";

# what qpdf ends its error output with after warnings (exit code 3)
def const SUCCEEDED_WITH_WARNINGS as string init "qpdf: operation succeeded with warnings";

/** The most warnings a call returns, and errors `check` does; one more entry counts the rest. */
export def const MAX_WARNINGS as int init 1000;

# what `split --pages` and `--rotate` say of a page the document does not have,
# after `qpdf: `
def const RANGE_ERROR as string init
    '^qpdf: (parsing numeric range for |error (at \* )?in numeric range )';

# the most pages `split` puts in one piece, and the most ranges `splitRanges` takes
def const MAX_EVERY as int init 1000000;
def const MAX_RANGES as int init 1000;

# what `--split-pages` names its pieces: `part-3.pdf`, `part-01-10.pdf`
def const PIECE_NAME as string init '^part-([0-9]+)(-([0-9]+))?\.pdf$';

/**
 * How `encrypt` protects a PDF: a literal names the two passwords, the
 * other fields default to AES-256 with every permission granted. Build it
 * with `encryption` to have the passwords checked at once; `encrypt`
 * checks every field again.
 *
 * @field userPassword {string} the password that opens the PDF, `""` for none (anyone opens
 *   it, the permissions still apply); not starting with `-`
 * @field ownerPassword {string} the password that lifts the permissions; required, not the
 *   user password, not starting with `-`
 * @field method {string} `"aes256"` (the default) or `"aes128"`; RC4 is refused
 * @field print {string} `"full"`, `"low"` (low resolution only) or `"none"`
 * @field modify {string} `"all"`, `"annotate"`, `"form"`, `"assembly"` or `"none"`, as qpdf's
 *   `--modify`
 * @field extract {bool} whether text and images may be copied out
 * @field cleartextMetadata {bool} whether the XMP metadata stays unencrypted
 */
export def struct Encryption {
    userPassword as string,
    ownerPassword as string,
    method as string init "aes256",
    print as string init "full",
    modify as string init "all",
    extract as bool init true,
    cleartextMetadata as bool init false
};

/**
 * A part of a merge: an input and the pages taken from it.
 *
 * @field input {Input} the PDF
 * @field pages {string} its pages, as `select` takes them; `""` (the default) for all
 */
export def struct Part {
    input as Input,
    pages as string init ""
};

/**
 * One piece of a split.
 *
 * @field pages {string} the pages of the input it holds: `3`, `4-6`, or the range asked for
 * @field data {bytes} the PDF
 */
export def struct Piece {
    pages as string,
    data as bytes
};

/**
 * What a split produced.
 *
 * @field pieces {list of Piece} the pieces, in page order
 * @field warnings {list of string} what qpdf warned about in all runs, as `Result.warnings`
 */
export def struct Split {
    pieces as list of Piece,
    warnings as list of string
};

/**
 * AES-256 with a user and an owner password, every permission granted,
 * the passwords checked as `encrypt` checks them.
 *
 * @param userPassword {string} the password that opens the PDF, `""` for none
 * @param ownerPassword {string} the password that lifts the permissions
 * @return {Encryption} the settings
 * @throws {PdftoolsError} kind "pdftools" (reason "input") for a refused password
 * @example
 *   def e as pdftools.Encryption init pdftools.encryption("", $owner);
 *   $e.print = "low";
 *   $e.modify = "none";
 */
export func encryption(userPassword as string, ownerPassword as string) as Encryption {
    def e as Encryption init Encryption{userPassword: $userPassword, ownerPassword: $ownerPassword};
    checkEncryption($e);
    return $e;
}

/**
 * Refuse encryption settings qpdf would not write, or would write weakly.
 *
 * @param e {Encryption} the settings
 * @throws {PdftoolsError} kind "pdftools" (reason "input") if they are refused
 */
func checkEncryption(e as Encryption) {
    checkPassword($e.userPassword, "user password");
    checkPassword($e.ownerPassword, "owner password");
    # qpdf reads the passwords of `--encrypt` as positional words, so one
    # starting with `-` would be taken for an option and echoed in its error
    # output; qpdf 11.3 does not take `--user-password=`
    if (strings.startsWith($e.userPassword, "-") or strings.startsWith($e.ownerPassword, "-")) {
        fail("input", "a password of encrypt does not start with -");
    }
    if ($e.ownerPassword == "") {
        fail("input", "the owner password is required");
    }
    if ($e.ownerPassword == $e.userPassword) {
        fail("input", "the owner password is the user password; the permissions would not hold");
    }
    if (strings.startsWith($e.method, "rc4")) {
        fail("input", "RC4 encryption is refused: it is broken; use aes256 or aes128");
    }
    if (not lists.contains(METHODS, $e.method)) {
        fail("input", "the method is \"aes256\" or \"aes128\", got " + shown($e.method));
    }
    if (not lists.contains(["full", "low", "none"], $e.print)) {
        fail("input", "print is \"full\", \"low\" or \"none\", got " + shown($e.print));
    }
    if (not lists.contains(["all", "annotate", "form", "assembly", "none"], $e.modify)) {
        fail(
            "input",
            "modify is \"all\", \"annotate\", \"form\", \"assembly\" or \"none\", got " +
                shown($e.modify));
    }
}

/**
 * The qpdf words that encrypt, passwords among them; they go into an
 * argument file, never on the command line.
 *
 * @param e {Encryption} the settings, checked
 * @return {list of string} `--encrypt USER OWNER BITS [options] --`
 */
func encryptWords(e as Encryption) {
    def bits as string init "256";
    if ($e.method == "aes128") {
        $bits = "128";
    }
    def out as list of string init ["--encrypt", $e.userPassword, $e.ownerPassword, $bits];
    if ($e.method == "aes128") {
        $out[] = "--use-aes=y";
    }
    $out[] = "--print=" + $e.print;
    $out[] = "--modify=" + $e.modify;
    if ($e.extract) {
        $out[] = "--extract=y";
    } else {
        $out[] = "--extract=n";
    }
    if ($e.cleartextMetadata) {
        $out[] = "--cleartext-metadata";
    }
    $out[] = "--";
    return $out;
}

# --- running qpdf --------------------------------------------------------------

/**
 * Warnings or errors read from qpdf's output.
 *
 * @field kept {list of string} the first `MAX_WARNINGS`
 * @field more {int} how many followed
 * @field cut {bool} whether some of the output was not read, so `more` is the least
 */
def struct Tally {
    kept as list of string init [],
    more as int init 0,
    cut as bool init false
};

/**
 * qpdf's warnings in its error output: every line but the closing
 * `operation succeeded with warnings`, without a `WARNING: ` or `qpdf: `
 * prefix; a line naming a password the run carried is withheld.
 *
 * @param r {Ran} what the run left
 * @return {Tally} the warnings
 */
func warningsOf(r as Ran) {
    def found as list of string init [];
    for (def line in lines($r.stderr)) {
        if (not strings.startsWith($line, SUCCEEDED_WITH_WARNINGS)) {
            $found[] = strings.trimPrefix($line, "qpdf: ");
        }
    }
    return tallied($found, $r);
}

/**
 * Lines of a run's output as a tally, the first `MAX_WARNINGS` kept.
 *
 * @param found {list of string} the lines
 * @param r {Ran} the run
 * @return {Tally} the tally
 */
func tallied(found as list of string, r as Ran) {
    def out as Tally init Tally{cut: $r.cut};
    for (def line in $found[..math.min(len($found), MAX_WARNINGS)]) {
        $out.kept[] = said($line, $r.secrets);
    }
    $out.more = len($found) - len($out.kept);
    return $out;
}

/**
 * A line of qpdf's output for a result: without its `WARNING: ` prefix, at
 * most 1000 characters; a line naming a password is withheld.
 *
 * @param line {string} the line
 * @param secrets {list of string} the passwords the run carried
 * @return {string} the text
 */
func said(line as string, secrets as list of string) {
    if (names($line, $secrets)) {
        return WITHHELD;
    }
    return cleaned(strings.trimPrefix($line, "WARNING: "), 1000);
}

/**
 * The warnings of two runs of one call, the first `MAX_WARNINGS` kept.
 *
 * @param a {Tally} the first run's
 * @param b {Tally} the second run's
 * @return {Tally} both
 */
func joined(a as Tally, b as Tally) {
    def room as int init math.min(MAX_WARNINGS - len($a.kept), len($b.kept));
    return Tally{
        kept: lists.concat($a.kept, $b.kept[..$room]),
        more: $a.more + $b.more + len($b.kept) - $room,
        cut: $a.cut or $b.cut
    };
}

/**
 * The entries of a tally as a result returns them: those kept, then, when
 * there were more, one that counts them.
 *
 * @param t {Tally} the tally
 * @param what {string} what they are: `warnings` or `errors`
 * @return {list of string} the entries, at most `MAX_WARNINGS` + 1
 */
func told(t as Tally, what as string) {
    def out as list of string init $t.kept;
    if ($t.more > 0) {
        def count as string init convert.toString($t.more) + " more " + $what;
        if ($t.cut) {
            $count = "at least " + $count;
        }
        $out[] = $count;
    }
    return $out;
}

/**
 * Whether a line holds one of the passwords a run carried.
 *
 * @param line {string} the line
 * @param secrets {list of string} the passwords, none empty
 * @return {bool} whether it holds one
 */
func names(line as string, secrets as list of string) {
    for (def secret in $secrets) {
        if (strings.contains($line, $secret)) {
            return true;
        }
    }
    return false;
}

/**
 * The passwords a run carried, for `Ran.secrets`: the empty ones left
 * out, each once.
 *
 * @param passwords {list of string} the passwords on its password and argument files
 * @return {list of string} the secrets
 */
func secretsOf(passwords as list of string) {
    def out as list of string init [];
    for (def pw in $passwords) {
        if ($pw != "" and not lists.contains($out, $pw)) {
            $out[] = $pw;
        }
    }
    return $out;
}

/**
 * The line of qpdf's error output that says why it failed: the first
 * `qpdf: ` line (qpdf follows a usage error with help lines), else the
 * last line.
 *
 * @param err {string} the error output
 * @return {string} the line, `""` if there is none
 */
func reasonLine(err as string) {
    for (def line in lines($err)) {
        if (strings.startsWith($line, "qpdf: ")) {
            return $line;
        }
    }
    return lastLine($err);
}

/**
 * Whether a line of qpdf's error output says that the password is wrong or
 * missing: `qpdf: FILE: invalid password`.
 *
 * @param line {string} the line
 * @return {bool} whether it does
 */
func passwordRefused(line as string) {
    return strings.startsWith($line, "qpdf: ") and strings.endsWith($line, ": invalid password");
}

/**
 * Throw the error of a qpdf run that failed: reason `"password"` when qpdf
 * says the password is wrong or missing, `"pages"` for a page range the
 * document does not have, else `"exit"`. The message ends with the line
 * that says why (`reasonLine`). The error output of a run that carried a
 * password is withheld: not in the message, `stderr` empty.
 *
 * @param r {Ran} what the run left
 * @throws {PdftoolsError} kind "pdftools" (reason "password", "pages" or "exit"), always
 */
func qpdfFailed(r as Ran) {
    def reason as string init "exit";
    for (def line in lines($r.stderr)) {
        if (passwordRefused($line)) {
            $reason = "password";
        } elseif (regex.matches(RANGE_ERROR, $line)) {
            $reason = "pages";
        }
    }
    def head as string init "qpdf exit " + convert.toString($r.exitCode);
    def kept as string init $r.stderr;
    if ($reason == "password") {
        $head = $head + ": the password is wrong or missing";
    } elseif (len($r.secrets) > 0) {
        $head = $head + ": error output withheld, the run carried a password";
    } else {
        def why as string init reasonLine($r.stderr);
        if ($why != "") {
            $head = $head + ": " + cleaned($why, 300);
        }
    }
    if (len($r.secrets) > 0) {
        $kept = "";
    }
    failWith($reason, "qpdf", $head, $r.exitCode, $kept);
}

/**
 * The warnings of a qpdf run that succeeded: exit 0 (anything it printed
 * all the same) or 3 (it succeeded with warnings). Any other exit throws.
 *
 * @param r {Ran} what the run left
 * @return {Tally} the warnings; never empty after exit 3
 * @throws {PdftoolsError} kind "pdftools", as `qpdfFailed`, for any other exit code
 */
func qpdfDone(r as Ran) {
    if ($r.exitCode != 0 and $r.exitCode != 3) {
        qpdfFailed($r);
    }
    def out as Tally init warningsOf($r);
    if ($r.exitCode == 3 and len($out.kept) == 0) {
        $out.kept[] = "qpdf exited 3 (warnings) without saying which";
    }
    return $out;
}

/**
 * The qpdf words that open an input: its password file and the file. Bytes
 * and password are written to the scratch directory, so a call that runs
 * qpdf several times on one input opens it once.
 *
 * @param j {Job} the call
 * @param input {Input} the input, checked
 * @return {list of string} the words
 */
func opened(j as Job, input as Input) {
    return lists.concat(passwordArgs($j, $input), [staged($j, $input)]);
}

/**
 * One qpdf run on an input, writing `out/result.pdf`: the password file
 * first, the input, the words, an argument file for secret words, the
 * output last.
 *
 * @param p {Pdftools} the settings, with the qpdf version
 * @param j {Job} the call
 * @param source {list of string} the words that open the input (`opened`)
 * @param words {list of string} the options after the input
 * @param secret {list of string} options that carry passwords, `[]` for none
 * @param hidden {list of string} the passwords of the input and among `secret`
 * @param output {string} the output file
 * @return {Tally} qpdf's warnings
 * @throws {PdftoolsError} kind "pdftools", as `qpdfDone`
 * @throws {Error} kind "timeout" and "limit", as `execute`
 */
func qpdfOn(
    p as Pdftools,
    j as Job,
    source as list of string,
    words as list of string,
    secret as list of string,
    hidden as list of string,
    output as string) {
    def args as list of string init lists.concat($source, $words);
    if (len($secret) > 0) {
        $args[] = argumentFile($j, $secret);
    }
    $args[] = $output;
    def r as Ran init execute($p, $j, "qpdf", $p.qpdf, $args);
    $r.secrets = secretsOf($hidden);
    return qpdfDone($r);
}

/**
 * The common path of the calls that turn one input into one PDF.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input
 * @param words {list of string} the options, checked
 * @param secret {list of string} options that carry passwords
 * @param hidden {list of string} the passwords among `secret`
 * @param t {Target} where the result goes
 * @return {Result} the result
 * @throws {PdftoolsError} kind "pdftools", as the calls document
 * @throws {Error} kind "timeout" and "limit"
 */
func transform(
    p as Pdftools,
    input as Input,
    words as list of string,
    secret as list of string,
    hidden as list of string,
    t as Target) {
    def started as time.Time init time.now();
    checkInput($input);
    checkTarget($t);
    def ready as Pdftools init withQpdf($p, $started);
    def j as Job init job($started);
    defer fs.removeAll($j.dir);
    def output as string init $j.dir + "/out/result.pdf";
    def warnings as Tally init qpdfOn(
        $ready,
        $j,
        opened($j, $input),
        $words,
        $secret,
        lists.concat([$input.password], $hidden),
        $output);
    return delivered($output, $t, told($warnings, "warnings"));
}

/**
 * A page range or all pages.
 *
 * @param pages {string} the range, `""` for all
 * @return {string} the range qpdf takes
 * @throws {PdftoolsError} kind "pdftools" (reason "input") for a range that is not one
 */
func rangeOf(pages as string) {
    if ($pages == "") {
        return "1-z";
    }
    checkPages($pages);
    return $pages;
}

# --- the calls -------------------------------------------------------------------

/**
 * A PDF of some pages of an input, in the order given (`3,1-2`). Like
 * every call that changes one input, it keeps the input's encryption,
 * document information and outline (entries for pages left out then lead
 * nowhere).
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input
 * @param pages {string} the pages: `1-3,5`, `r1` (the last), `z`, `1-z:odd`
 * @param t? {Target} where the result goes; left out, returned as bytes
 * @return {Result} the result
 * @throws {PdftoolsError} kind "pdftools": "input" for a refused value, "start" if qpdf is
 *   missing, "password" for a wrong or missing password, "pages" for pages the input does not
 *   have, "exit" for another failure, "data" for a missing or broken output, "output" for a
 *   result that cannot be written to the target, "version"
 * @throws {Error} kind "timeout" at the deadline, kind "limit" past the cap
 * @example
 *   pdftools.select($p, pdftools.inputFile("in.pdf"), "1-3,r1", pdftools.Target{path: "out.pdf"});
 */
export func select(p as Pdftools, input as Input, pages as string, t? as Target) as Result {
    checkPages($pages);
    return transform($p, $input, ["--pages", ".", $pages, "--"], [], [], $t);
}

/**
 * One PDF of pages from several inputs, in order. The result starts from
 * an empty PDF: it is not encrypted and carries no document information
 * or outlines of the inputs.
 *
 * @param p {Pdftools} the settings
 * @param parts {list of Part} the inputs and their pages, 1 to `MAX_PARTS`
 * @param t? {Target} where the result goes; left out, returned as bytes
 * @return {Result} the result
 * @throws {PdftoolsError} kind "pdftools", as `select`
 * @throws {Error} kind "timeout" and "limit", as `select`
 * @example
 *   def r as pdftools.Result init pdftools.merge($p, [
 *       pdftools.Part{input: pdftools.inputFile("a.pdf"), pages: "1-3"},
 *       pdftools.Part{input: pdftools.inputFile("b.pdf")}
 *   ]);
 */
export func merge(p as Pdftools, parts as list of Part, t? as Target) as Result {
    def started as time.Time init time.now();
    if (len($parts) == 0 or len($parts) > MAX_PARTS) {
        fail(
            "input",
            "a merge takes 1 to " + convert.toString(MAX_PARTS) + " parts, got " +
                convert.toString(len($parts)));
    }
    def ranges as list of string init [];
    def secret as bool init false;
    for (def x in $parts) {
        checkInput($x.input);
        $ranges[] = rangeOf($x.pages);
        if ($x.input.password != "") {
            $secret = true;
        }
    }
    checkTarget($t);
    def ready as Pdftools init withQpdf($p, $started);
    def j as Job init job($started);
    defer fs.removeAll($j.dir);
    def words as list of string init [];
    for (def i in 0..len($parts)) {
        $words[] = staged($j, $parts[$i].input);
        if ($parts[$i].input.password != "") {
            $words[] = "--password=" + $parts[$i].input.password;
        }
        $words[] = $ranges[$i];
    }
    def args as list of string init ["--empty", "--pages"];
    if ($secret) {
        $args[] = argumentFile($j, $words);
    } else {
        $args = lists.concat($args, $words);
    }
    def output as string init $j.dir + "/out/result.pdf";
    $args = lists.concat($args, ["--", $output]);
    def passwords as list of string init [];
    for (def x in $parts) {
        $passwords[] = $x.input.password;
    }
    def r as Ran init execute($ready, $j, "qpdf", $ready.qpdf, $args);
    $r.secrets = secretsOf($passwords);
    def warnings as Tally init qpdfDone($r);
    return delivered($output, $t, told($warnings, "warnings"));
}

/**
 * The pieces `--split-pages` wrote, in page order.
 *
 * @param dir {string} the directory
 * @return {list of Piece} the pieces
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for none
 */
func piecesIn(dir as string) {
    def found as map of int to Piece init {};
    for (def name in fs.list($dir)) {
        def m as regex.Match init regex.find(PIECE_NAME, $name);
        if ($m.start == -1) {
            continue;
        }
        def first as int init convert.toInt($m.groups[0]);
        def pages as string init convert.toString($first);
        if ($m.groups[2] != "" and convert.toInt($m.groups[2]) != $first) {
            $pages = $pages + "-" + convert.toString(convert.toInt($m.groups[2]));
        }
        $found[$first] = Piece{pages: $pages, data: fs.readBytes($dir + "/" + $name)};
    }
    if (len($found) == 0) {
        malformed("qpdf", "--split-pages wrote no pieces");
    }
    def out as list of Piece init [];
    for (def first in lists.sort(maps.keys($found))) {
        $out[] = $found[$first];
    }
    return $out;
}

/**
 * The input split into pieces of a number of pages each (the last may be
 * shorter), all returned as bytes. Each piece keeps the input's
 * encryption.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input
 * @param every {int} pages per piece, 1 or more
 * @return {Split} the pieces and qpdf's warnings
 * @throws {PdftoolsError} kind "pdftools", as `select`
 * @throws {Error} kind "timeout" and "limit", as `select`
 * @example
 *   def s as pdftools.Split init pdftools.split($p, pdftools.inputFile("in.pdf"), 1);
 *   for (def piece in $s.pieces) {
 *       fs.writeBytes("page-" + $piece.pages + ".pdf", $piece.data);
 *   }
 */
export func split(p as Pdftools, input as Input, every as int) as Split {
    def started as time.Time init time.now();
    if ($every < 1 or $every > MAX_EVERY) {
        fail(
            "input",
            "every is 1 to " + convert.toString(MAX_EVERY) + " pages, got " +
                convert.toString($every));
    }
    checkInput($input);
    def ready as Pdftools init withQpdf($p, $started);
    def j as Job init job($started);
    defer fs.removeAll($j.dir);
    fs.mkdir($j.dir + "/out/pieces");
    def warnings as Tally init qpdfOn(
        $ready,
        $j,
        opened($j, $input),
        ["--split-pages=" + convert.toString($every)],
        [],
        [$input.password],
        $j.dir + "/out/pieces/part.pdf");
    def pieces as list of Piece init piecesIn($j.dir + "/out/pieces");
    for (def piece in $pieces) {
        if (not pdfHeader($piece.data[..math.min(len($piece.data), HEADER_WINDOW)])) {
            malformed("qpdf", "piece " + $piece.pages + " is not a PDF");
        }
    }
    return Split{pieces: $pieces, warnings: told($warnings, "warnings")};
}

/**
 * The input split into one piece per page range, each returned as bytes;
 * one qpdf run per range, under one deadline and one cap.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input
 * @param ranges {list of string} the page ranges, as `select` takes them; 1 to 1000
 * @return {Split} the pieces, in the order of the ranges, and qpdf's warnings
 * @throws {PdftoolsError} kind "pdftools", as `select`
 * @throws {Error} kind "timeout" and "limit", as `select`
 * @example
 *   def s as pdftools.Split init pdftools.splitRanges($p, $input, ["1-2", "3-z"]);
 */
export func splitRanges(p as Pdftools, input as Input, ranges as list of string) as Split {
    def started as time.Time init time.now();
    if (len($ranges) == 0 or len($ranges) > MAX_RANGES) {
        fail(
            "input",
            "splitRanges takes 1 to " + convert.toString(MAX_RANGES) + " ranges, got " +
                convert.toString(len($ranges)));
    }
    for (def r in $ranges) {
        checkPages($r);
    }
    checkInput($input);
    def ready as Pdftools init withQpdf($p, $started);
    def j as Job init job($started);
    defer fs.removeAll($j.dir);
    def pieces as list of Piece init [];
    def warnings as Tally init Tally{};
    def source as list of string init opened($j, $input);
    for (def i in 0..len($ranges)) {
        def output as string init $j.dir + "/out/range-" + convert.toString($i) + ".pdf";
        def words as list of string init ["--pages", ".", $ranges[$i], "--"];
        $warnings = joined(
            $warnings,
            qpdfOn($ready, $j, $source, $words, [], [$input.password], $output));
        def r as Result init delivered($output, Target{}, []);
        $pieces[] = Piece{pages: $ranges[$i], data: $r.data};
    }
    return Split{pieces: $pieces, warnings: told($warnings, "warnings")};
}

/**
 * Turn pages by a quarter, half or three quarters, added to the rotation
 * they have.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input
 * @param angle {int} clockwise degrees: 90, 180, 270, or -90, -180, -270 counter-clockwise
 * @param pages {string} the pages, as `select` takes them; `""` for all
 * @param t? {Target} where the result goes; left out, returned as bytes
 * @return {Result} the result
 * @throws {PdftoolsError} kind "pdftools", as `select`
 * @throws {Error} kind "timeout" and "limit", as `select`
 * @example
 *   pdftools.rotate($p, $input, 90, "1,3", pdftools.Target{path: "turned.pdf"});
 */
export func rotate(
    p as Pdftools,
    input as Input,
    angle as int,
    pages as string,
    t? as Target) as Result {
    if (not lists.contains([90, 180, 270, -90, -180, -270], $angle)) {
        fail(
            "input",
            "the angle is 90, 180, 270, -90, -180 or -270, got " +
                convert.toString($angle));
    }
    def sign as string init "+";
    if ($angle < 0) {
        $sign = "-";
    }
    def word as string init "--rotate=" + $sign + convert.toString(math.abs($angle)) + ":" +
        rangeOf($pages);
    return transform($p, $input, [$word], [], [], $t);
}

/**
 * Set the rotation of pages, whatever they had.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input
 * @param angle {int} clockwise degrees: 0, 90, 180 or 270
 * @param pages {string} the pages, as `select` takes them; `""` for all
 * @param t? {Target} where the result goes; left out, returned as bytes
 * @return {Result} the result
 * @throws {PdftoolsError} kind "pdftools", as `select`
 * @throws {Error} kind "timeout" and "limit", as `select`
 * @example
 *   pdftools.setRotation($p, $input, 0, "", pdftools.Target{path: "upright.pdf"});
 */
export func setRotation(
    p as Pdftools,
    input as Input,
    angle as int,
    pages as string,
    t? as Target) as Result {
    if (not lists.contains([0, 90, 180, 270], $angle)) {
        fail("input", "the rotation is 0, 90, 180 or 270, got " + convert.toString($angle));
    }
    def word as string init "--rotate=" + convert.toString($angle) + ":" + rangeOf($pages);
    return transform($p, $input, [$word], [], [], $t);
}

/**
 * Encrypt a PDF. The passwords reach qpdf through an argument file (mode
 * 0600, removed after the call), never the command line. An encrypted
 * input needs its own password in the input.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input
 * @param e {Encryption} the passwords, method and permissions
 * @param t? {Target} where the result goes; left out, returned as bytes
 * @return {Result} the result
 * @throws {PdftoolsError} kind "pdftools", as `select`
 * @throws {Error} kind "timeout" and "limit", as `select`
 * @example
 *   def e as pdftools.Encryption init pdftools.encryption($user, $owner);
 *   pdftools.encrypt($p, pdftools.inputFile("in.pdf"), $e, pdftools.Target{path: "locked.pdf"});
 */
export func encrypt(p as Pdftools, input as Input, e as Encryption, t? as Target) as Result {
    checkEncryption($e);
    return transform($p, $input, [], encryptWords($e), [$e.userPassword, $e.ownerPassword], $t);
}

/**
 * Remove the encryption of a PDF. The input carries its password (user or
 * owner); an input that is not encrypted is copied.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input, with its password unless its user password is empty
 * @param t? {Target} where the result goes; left out, returned as bytes
 * @return {Result} the result
 * @throws {PdftoolsError} kind "pdftools", as `select`
 * @throws {Error} kind "timeout" and "limit", as `select`
 * @example
 *   def input as pdftools.Input init pdftools.inputFile(
 *       "locked.pdf",
 *       pdftools.InputOptions{password: $pw});
 *   pdftools.decrypt($p, $input, pdftools.Target{path: "open.pdf"});
 */
export func decrypt(p as Pdftools, input as Input, t? as Target) as Result {
    return transform($p, $input, ["--decrypt"], [], [], $t);
}

/**
 * Linearize a PDF ("fast web view"): the first page readable before the
 * rest has arrived.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input
 * @param t? {Target} where the result goes; left out, returned as bytes
 * @return {Result} the result
 * @throws {PdftoolsError} kind "pdftools", as `select`
 * @throws {Error} kind "timeout" and "limit", as `select`
 * @example
 *   pdftools.linearize($p, pdftools.inputFile("in.pdf"), pdftools.Target{path: "web.pdf"});
 */
export func linearize(p as Pdftools, input as Input, t? as Target) as Result {
    return transform($p, $input, ["--linearize"], [], [], $t);
}
