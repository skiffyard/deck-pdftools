# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - info: what a PDF holds, read from `qpdf --json=2`, and its
# structural check, `qpdf --check`. Spliced into pdftools.j via include.

/** The qpdf JSON version `info` reads: 2, qpdf's stable format since 11.0.0. */
export def const JSON_VERSION as int init 2;

# the parts of the JSON `info` asks for
def const JSON_KEYS as list of string init ["pages", "encrypt", "outlines", "attachments", "qpdf"];

# an indirect reference as qpdf writes it
def const REFERENCE as string init '^[1-9][0-9]* [0-9]+ R$';

# how many references or parents `info` follows from one place
def const MAX_HOPS as int init 64;

# the capabilities qpdf reports, in Permissions' order
def const CAPABILITIES as list of string init [
    "accessibility",
    "extract",
    "printlow",
    "printhigh",
    "modify",
    "modifyannotations",
    "modifyassembly",
    "modifyforms",
    "modifyother"
];

# where qpdf writes the user password it recovered with the owner password:
# in the JSON, and on a line of `--check`
def const RECOVERED_JSON as string init '"recovereduserpassword": "';
def const RECOVERED_LINE as string init "\nUser password = ";

# the line `qpdf --check` ends a clean check with
def const CHECK_CLEAN as string init "No syntax or stream encoding errors found";

/**
 * One page.
 *
 * @field number {int} its number, from 1
 * @field width {float} the width of its media box in points (1/72 inch), before rotation
 * @field height {float} the height, the same way
 * @field rotation {int} how far it is turned clockwise when shown: 0, 90, 180 or 270
 */
export def struct Page {
    number as int,
    width as float,
    height as float,
    rotation as int
};

/**
 * What the PDF's encryption grants, as qpdf reports it for the password
 * given. Every field is true for a PDF that is not encrypted, or opened
 * with the owner password.
 *
 * @field accessibility {bool} text may be extracted for accessibility
 * @field extract {bool} text and images may be copied
 * @field printLow {bool} printing at low resolution
 * @field printHigh {bool} printing at full resolution
 * @field modify {bool} any change
 * @field modifyAnnotations {bool} adding and changing annotations
 * @field modifyAssembly {bool} inserting, rotating and deleting pages
 * @field modifyForms {bool} filling in forms
 * @field modifyOther {bool} other changes
 */
export def struct Permissions {
    accessibility as bool,
    extract as bool,
    printLow as bool,
    printHigh as bool,
    modify as bool,
    modifyAnnotations as bool,
    modifyAssembly as bool,
    modifyForms as bool,
    modifyOther as bool
};

/**
 * How a PDF is encrypted.
 *
 * @field method {string} qpdf's name: `"none"`, `"RC4"`, `"AESv2"` (AES-128) or `"AESv3"`
 *   (AES-256)
 * @field bits {int} the key length, 0 when not encrypted
 * @field userPasswordMatched {bool} the password given (or none) is the user password
 * @field ownerPasswordMatched {bool} the password given is the owner password
 * @field permissions {Permissions} what is granted
 */
export def struct Security {
    method as string,
    bits as int,
    userPasswordMatched as bool,
    ownerPasswordMatched as bool,
    permissions as Permissions
};

/**
 * One entry of the outline (bookmarks), in document order.
 *
 * @field title {string} the title
 * @field level {int} 1 for a top entry, 2 for its children, ...
 * @field page {int} the page it leads to, 0 for none (a link elsewhere, an action)
 */
export def struct Outline {
    title as string,
    level as int,
    page as int
};

/**
 * What a PDF holds, from `info`.
 *
 * @field pdfVersion {string} the version in its header, such as `1.7`
 * @field pages {list of Page} the pages, in order
 * @field objects {int} the highest object number (the object count of a file without gaps)
 * @field encrypted {bool} whether it is encrypted
 * @field security {Security} the encryption and what it grants
 * @field linearized {bool} whether it holds a linearization dictionary (fast web view)
 * @field outlines {list of Outline} the outline, flattened in document order
 * @field attachments {list of string} the names of the embedded files
 * @field metadata {map of string to string} the document information entries that are text
 *   (`Title`, `Author`, `Producer`, ...), by name without the `/`
 * @field warnings {list of string} what qpdf warned about while reading it
 */
export def struct Info {
    pdfVersion as string,
    pages as list of Page,
    objects as int,
    encrypted as bool,
    security as Security,
    linearized as bool,
    outlines as list of Outline,
    attachments as list of string,
    metadata as map of string to string,
    warnings as list of string
};

/**
 * What `qpdf --check` found.
 *
 * @field ok {bool} whether qpdf found nothing wrong (exit 0, no warnings)
 * @field pdfVersion {string} the version in the header, `""` when qpdf did not get that far
 * @field encrypted {bool} whether it is encrypted
 * @field linearized {bool} whether qpdf calls it linearized
 * @field warnings {list of string} problems qpdf worked around (exit 3), without `WARNING: `
 * @field errors {list of string} problems that stopped it (exit 2), without `qpdf: `
 */
export def struct Check {
    ok as bool,
    pdfVersion as string,
    encrypted as bool,
    linearized as bool,
    warnings as list of string,
    errors as list of string
};

# --- reading the JSON -------------------------------------------------------------

/**
 * A JSON pointer to a key below another pointer, the key escaped.
 *
 * @param base {string} the pointer
 * @param key {string} the key: a PDF name such as `/MediaBox`, or `obj:3 0 R`
 * @return {string} the pointer
 */
func below(base as string, key as string) {
    return $base + "/" + strings.replace(strings.replace($key, "~", "~0"), "/", "~1");
}

/**
 * Throw the error of JSON that is not qpdf's.
 *
 * @param ptr {string} where
 * @param why {string} what is wrong
 * @throws {PdftoolsError} kind "pdftools" (reason "data"), always
 */
func badJson(ptr as string, why as string) {
    malformed("qpdf", "--json at " + shown($ptr) + ": " + $why);
}

/**
 * Require a node of a type.
 *
 * @param v {json.Value} the document
 * @param ptr {string} the pointer
 * @param type {string} `json.typeOf`'s name
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for anything else
 */
func need(v as json.Value, ptr as string, type as string) {
    def got as string init json.typeOf($v, $ptr);
    if ($got != $type) {
        badJson($ptr, "a " + $got + ", not a " + $type);
    }
}

/**
 * A number node, `int` or `float`.
 *
 * @param v {json.Value} the document
 * @param ptr {string} the pointer
 * @return {float} the number
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for anything else
 */
func number(v as json.Value, ptr as string) {
    def got as string init json.typeOf($v, $ptr);
    if ($got == "int") {
        return convert.toFloat(json.asInt($v, $ptr));
    }
    if ($got != "float") {
        badJson($ptr, "a " + $got + ", not a number");
    }
    return json.asFloat($v, $ptr);
}

/**
 * Follow indirect references (`"12 0 R"`) to the object's value.
 *
 * @param v {json.Value} the document
 * @param ptr {string} the pointer to a node that may be a reference
 * @return {string} the pointer to the node itself
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for a reference to a missing object
 *   or a chain longer than 64
 */
func deref(v as json.Value, ptr as string) {
    def at as string init $ptr;
    for (def i in 0..MAX_HOPS) {
        if (json.typeOf($v, $at) != "string") {
            return $at;
        }
        def s as string init json.asString($v, $at);
        if (not regex.matches(REFERENCE, $s)) {
            return $at;
        }
        def target as string init below("/qpdf/1", "obj:" + $s) + "/value";
        if (not json.has($v, $target)) {
            badJson($at, "a reference to " + $s + ", which has no value");
        }
        $at = $target;
    }
    badJson($ptr, "more than " + convert.toString(MAX_HOPS) + " references in a row");
}

/**
 * A page attribute, from the page or the nearest page tree node above it
 * (`/MediaBox` and `/Rotate` are inherited).
 *
 * @param v {json.Value} the document
 * @param page {string} the pointer to the page dictionary
 * @param key {string} the attribute, such as `/MediaBox`
 * @return {string} the pointer to its value, `""` if no node has it
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for a broken page tree
 */
func inherited(v as json.Value, page as string, key as string) {
    def at as string init $page;
    for (def i in 0..MAX_HOPS) {
        need($v, $at, "map");
        if (json.has($v, below($at, $key))) {
            return deref($v, below($at, $key));
        }
        if (not json.has($v, below($at, "/Parent"))) {
            return "";
        }
        $at = deref($v, below($at, "/Parent"));
    }
    badJson($page, "a page tree deeper than " + convert.toString(MAX_HOPS));
}

/**
 * One page from its entry in `pages` and its object.
 *
 * @param v {json.Value} the document
 * @param i {int} its index
 * @return {Page} the page
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for an entry that is not qpdf's
 */
func pageOf(v as json.Value, i as int) {
    def entry as string init "/pages/" + convert.toString($i);
    need($v, $entry, "map");
    need($v, $entry + "/pageposfrom1", "int");
    if (json.asInt($v, $entry + "/pageposfrom1") != $i + 1) {
        badJson($entry + "/pageposfrom1", "not " + convert.toString($i + 1));
    }
    need($v, $entry + "/object", "string");
    def object as string init json.asString($v, $entry + "/object");
    if (not regex.matches(REFERENCE, $object)) {
        badJson($entry + "/object", shown($object) + " is not a reference");
    }
    def dict as string init below("/qpdf/1", "obj:" + $object) + "/value";
    need($v, $dict, "map");
    def box as string init inherited($v, $dict, "/MediaBox");
    if ($box == "") {
        badJson($dict, "page " + convert.toString($i + 1) + " has no /MediaBox");
    }
    need($v, $box, "list");
    if (json.length($v, $box) != 4) {
        badJson($box, "a media box of " + convert.toString(json.length($v, $box)) + " numbers");
    }
    def c as list of float init [];
    for (def k in 0..4) {
        $c[] = number($v, deref($v, $box + "/" + convert.toString($k)));
    }
    def rotation as int init 0;
    def rot as string init inherited($v, $dict, "/Rotate");
    if ($rot != "") {
        need($v, $rot, "int");
        def r as int init json.asInt($v, $rot);
        if ($r % 90 != 0) {
            badJson($rot, "a rotation of " + convert.toString($r) + ", not a multiple of 90");
        }
        $rotation = $r % 360;
    }
    return Page{
        number: $i + 1,
        width: math.abs($c[2] - $c[0]),
        height: math.abs($c[3] - $c[1]),
        rotation: $rotation
    };
}

/**
 * The encryption from `encrypt`.
 *
 * @param v {json.Value} the document
 * @return {Security} the encryption
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for a part that is not qpdf's
 */
func securityOf(v as json.Value) {
    for (def key in ["userpasswordmatched", "ownerpasswordmatched", "encrypted"]) {
        need($v, "/encrypt/" + $key, "bool");
    }
    need($v, "/encrypt/parameters/method", "string");
    need($v, "/encrypt/parameters/bits", "int");
    def can as list of bool init [];
    for (def key in CAPABILITIES) {
        need($v, "/encrypt/capabilities/" + $key, "bool");
        $can[] = json.asBool($v, "/encrypt/capabilities/" + $key);
    }
    return Security{
        method: json.asString($v, "/encrypt/parameters/method"),
        bits: json.asInt($v, "/encrypt/parameters/bits"),
        userPasswordMatched: json.asBool($v, "/encrypt/userpasswordmatched"),
        ownerPasswordMatched: json.asBool($v, "/encrypt/ownerpasswordmatched"),
        permissions: Permissions{
            accessibility: $can[0],
            extract: $can[1],
            printLow: $can[2],
            printHigh: $can[3],
            modify: $can[4],
            modifyAnnotations: $can[5],
            modifyAssembly: $can[6],
            modifyForms: $can[7],
            modifyOther: $can[8]
        }
    };
}

/**
 * An outline entry `outlinesOf` has still to read.
 *
 * @field at {string} the pointer to it
 * @field level {int} its level, from 1
 */
def struct Pending {
    at as string,
    level as int
};

/**
 * The outline, flattened in document order (an explicit stack, so a deep
 * outline costs no call depth).
 *
 * @param v {json.Value} the document
 * @return {list of Outline} the entries
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for an entry that is not qpdf's
 */
func outlinesOf(v as json.Value) {
    need($v, "/outlines", "list");
    def out as list of Outline init [];
    # entries still to read, the next one last; `depth` of them are in use,
    # so taking one off copies nothing
    def stack as list of Pending init [];
    def depth as int init 0;
    def top as int init json.length($v, "/outlines");
    for (def i in 0..$top) {
        $stack[] = Pending{at: "/outlines/" + convert.toString($top - 1 - $i), level: 1};
    }
    $depth = $top;
    while ($depth > 0) {
        $depth = $depth - 1;
        def at as string init $stack[$depth].at;
        def level as int init $stack[$depth].level;
        need($v, $at, "map");
        need($v, $at + "/title", "string");
        need($v, $at + "/kids", "list");
        def page as int init 0;
        def dest as string init json.typeOf($v, $at + "/destpageposfrom1");
        if ($dest == "int") {
            $page = json.asInt($v, $at + "/destpageposfrom1");
        } elseif ($dest != "null") {
            badJson($at + "/destpageposfrom1", "a " + $dest + ", not a page number or null");
        }
        $out[] = Outline{title: json.asString($v, $at + "/title"), level: $level, page: $page};
        def kids as int init json.length($v, $at + "/kids");
        for (def k in 0..$kids) {
            def kid as Pending init Pending{
                at: $at + "/kids/" + convert.toString($kids - 1 - $k),
                level: $level + 1
            };
            if ($depth < len($stack)) {
                $stack[$depth] = $kid;
            } else {
                $stack[] = $kid;
            }
            $depth = $depth + 1;
        }
    }
    return $out;
}

/**
 * Whether any object is a linearization dictionary.
 *
 * @param v {json.Value} the document
 * @return {bool} whether one is
 */
func linearizedOf(v as json.Value) {
    for (def key in json.keys($v, "/qpdf/1")) {
        if (strings.startsWith($key, "obj:") and
            json.typeOf($v, below("/qpdf/1", $key) + "/value") == "map" and
            json.has($v, below(below("/qpdf/1", $key) + "/value", "/Linearized"))) {
            return true;
        }
    }
    return false;
}

/**
 * The text entries of the document information dictionary.
 *
 * @param v {json.Value} the document
 * @return {map of string to string} the entries
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for a trailer that is not qpdf's
 */
func metadataOf(v as json.Value) {
    def out as map of string to string init {};
    need($v, "/qpdf/1/trailer/value", "map");
    def at as string init below("/qpdf/1/trailer/value", "/Info");
    if (not json.has($v, $at)) {
        return $out;
    }
    def dict as string init deref($v, $at);
    if (json.typeOf($v, $dict) != "map") {
        return $out;
    }
    for (def key in json.keys($v, $dict)) {
        def node as string init deref($v, below($dict, $key));
        if (json.typeOf($v, $node) == "string") {
            def s as string init json.asString($v, $node);
            if (strings.startsWith($s, "u:")) {
                $out[strings.trimPrefix($key, "/")] = $s[2..];
            }
        }
    }
    return $out;
}

/**
 * The Info in what `qpdf --json=2` with the keys `info` asks for prints.
 *
 * @param s {string} its standard output
 * @return {Info} what it says, without warnings
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for output that is not that JSON
 * @throws {Error} kind "limit" for JSON past the decoder's caps
 */
func infoOf(s as string) {
    def v as json.Value init jsonOf($s);
    need($v, "/qpdf/0/jsonversion", "int");
    if (json.asInt($v, "/qpdf/0/jsonversion") != JSON_VERSION) {
        badJson("/qpdf/0/jsonversion", "not " + convert.toString(JSON_VERSION));
    }
    need($v, "/qpdf/0/pdfversion", "string");
    need($v, "/qpdf/0/maxobjectid", "int");
    def pages as list of Page init [];
    for (def i in 0..json.length($v, "/pages")) {
        $pages[] = pageOf($v, $i);
    }
    need($v, "/attachments", "map");
    def names as list of string init json.keys($v, "/attachments");
    for (def name in $names) {
        need($v, below("/attachments", $name), "map");
    }
    def sec as Security init securityOf($v);
    return Info{
        pdfVersion: json.asString($v, "/qpdf/0/pdfversion"),
        pages: $pages,
        objects: json.asInt($v, "/qpdf/0/maxobjectid"),
        encrypted: json.asBool($v, "/encrypt/encrypted"),
        security: $sec,
        linearized: linearizedOf($v),
        outlines: outlinesOf($v),
        attachments: $names,
        metadata: metadataOf($v),
        warnings: []
    };
}

/**
 * qpdf's JSON output, decoded, with the nodes `pageOf` starts from.
 *
 * @param s {string} the output
 * @return {json.Value} the document
 * @throws {PdftoolsError} kind "pdftools" (reason "data") if it is not JSON version 2
 * @throws {Error} kind "limit" past the decoder's caps
 */
func jsonOf(s as string) {
    def v as json.Value;
    try {
        $v = json.decode($s);
    } catch (e) {
        if ($e.kind != "json") {
            throw $e;
        }
        malformed("qpdf", "--json is not JSON: " + cleaned($e.message, 200));
    }
    need($v, "", "map");
    need($v, "/version", "int");
    if (json.asInt($v, "/version") != JSON_VERSION) {
        badJson(
            "/version",
            "JSON version " + convert.toString(json.asInt($v, "/version")) +
                ", not " + convert.toString(JSON_VERSION));
    }
    need($v, "/qpdf", "list");
    if (json.length($v, "/qpdf") != 2) {
        badJson("/qpdf", "a list of " + convert.toString(json.length($v, "/qpdf")) + ", not 2");
    }
    need($v, "/qpdf/1", "map");
    need($v, "/pages", "list");
    return $v;
}

/**
 * Output without the user password qpdf recovered: what follows the marker
 * on its line, up to the JSON string's closing quote. The password is in
 * the PDF's own encoding, so output that holds one need not be UTF-8.
 *
 * @param b {bytes} the output
 * @param marker {string} `RECOVERED_JSON` or `RECOVERED_LINE`
 * @return {bytes} the output, unchanged without the marker
 */
func withoutRecovered(b as bytes, marker as string) {
    def m as bytes init encoding.encode("utf-8", $marker);
    def at as int init binary.indexOf($b, $m);
    if ($at == -1) {
        return $b;
    }
    def start as int init $at + len($m);
    def end as int init binary.indexOf($b, encoding.encode("utf-8", "\n"), $start);
    if ($end == -1) {
        $end = len($b);
    }
    if ($marker == RECOVERED_JSON) {
        while ($end > $start and $b[$end - 1] != 0x22) {
            $end = $end - 1;
        }
        $end = math.max($start, $end - 1);
    }
    return binary.concat($b[..$start], $b[$end..]);
}

/**
 * What a PDF holds: its pages with their sizes and rotation, its
 * encryption and permissions, the outline, the attachments, the document
 * information, whether it is linearized. One `qpdf --json=2` run.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input; an encrypted one needs its password unless the user password
 *   is empty
 * @return {Info} what it holds, with qpdf's warnings
 * @throws {PdftoolsError} kind "pdftools": "input", "start", "password", "exit", "data" for JSON
 *   that is not qpdf's version 2, "version"
 * @throws {Error} kind "timeout" at the deadline, kind "limit" past the cap or the JSON
 *   decoder's caps
 * @example
 *   def i as pdftools.Info init pdftools.info($p, pdftools.inputFile("in.pdf"));
 *   io.printf("%d pages, PDF %s\n", len($i.pages), $i.pdfVersion);
 */
export func info(p as Pdftools, input as Input) as Info {
    def started as time.Time init time.now();
    checkInput($input);
    def ready as Pdftools init withQpdf($p, $started);
    def j as Job init job($started);
    defer fs.removeAll($j.dir);
    def args as list of string init passwordArgs($j, $input);
    $args[] = "--json=" + convert.toString(JSON_VERSION);
    for (def key in JSON_KEYS) {
        $args[] = "--json-key=" + $key;
    }
    $args[] = staged($j, $input);
    def r as Ran init execute($ready, $j, "qpdf", $ready.qpdf, $args);
    $r.secrets = secretsOf([$input.password]);
    def warnings as Tally init qpdfDone($r);
    def out as Info init infoOf(
        utf8(withoutRecovered($r.stdout, RECOVERED_JSON), "qpdf", "JSON output"));
    $out.warnings = told($warnings, "warnings");
    return $out;
}

/**
 * The Check in what `qpdf --check` printed. A `User password = ` line (qpdf
 * shows the user password it recovered with the owner password) is
 * dropped unread; a warning or error line naming the password the run
 * carried is withheld.
 *
 * @param r {Ran} what the run left, exit 0, 2 or 3
 * @return {Check} what it found
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for a clean exit without qpdf's lines
 */
func checkOf(r as Ran) {
    def out as Check init Check{
        ok: false,
        pdfVersion: "",
        encrypted: false,
        linearized: false,
        warnings: [],
        errors: []
    };
    def warnings as list of string init [];
    def errors as list of string init [];
    def printedLines as list of string init [];
    def printed as bytes init withoutRecovered($r.stdout, RECOVERED_LINE);
    for (def line in lines(utf8($printed, "qpdf", "--check output"))) {
        if (not strings.startsWith($line, "User password = ")) {
            $printedLines[] = $line;
        }
    }
    def clean as bool init false;
    def checking as bool init false;
    def linearity as bool init false;
    def cipher as bool init false;
    for (def line in $printedLines) {
        if (strings.startsWith($line, "checking ")) {
            $checking = true;
        } elseif (strings.startsWith($line, "PDF Version: ")) {
            $out.pdfVersion = strings.trimPrefix($line, "PDF Version: ");
        } elseif ($line == "File is not encrypted") {
            $cipher = true;
        } elseif (strings.startsWith($line, "R = ")) {
            $cipher = true;
            $out.encrypted = true;
        } elseif ($line == "File is linearized") {
            $linearity = true;
            $out.linearized = true;
        } elseif ($line == "File is not linearized") {
            $linearity = true;
        } elseif (strings.startsWith($line, CHECK_CLEAN)) {
            $clean = true;
        } elseif (strings.startsWith($line, "WARNING: ")) {
            $warnings[] = $line;
        }
    }
    for (def line in lines($r.stderr)) {
        if (strings.startsWith($line, SUCCEEDED_WITH_WARNINGS)) {
            continue;
        }
        if (strings.startsWith($line, "WARNING: ")) {
            $warnings[] = $line;
        } else {
            $errors[] = strings.trimPrefix($line, "qpdf: ");
        }
    }
    $out.warnings = told(tallied($warnings, $r), "warnings");
    $out.errors = told(tallied($errors, $r), "errors");
    if ($r.exitCode == 0) {
        if (not ($checking and $cipher and $linearity and $clean) or $out.pdfVersion == "") {
            malformed(
                "qpdf",
                "--check exited 0 without its version, encryption, linearization " +
                    "and result lines");
        }
        $out.ok = len($out.warnings) == 0 and len($out.errors) == 0;
    }
    if ($r.exitCode == 3 and len($out.warnings) == 0) {
        $out.warnings[] = "qpdf exited 3 (warnings) without saying which";
    }
    if ($r.exitCode == 2 and len($out.errors) == 0) {
        $out.errors[] = "qpdf exited 2 without saying why";
    }
    return $out;
}

/**
 * Check a PDF's structure with `qpdf --check`: the cross-reference table,
 * the objects, every stream's encoding, the linearization. Problems are
 * the result, not an error: warnings for what qpdf worked around (exit 3),
 * errors for what stopped it (exit 2).
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input; an encrypted one needs its password unless the user password
 *   is empty
 * @return {Check} what qpdf found
 * @throws {PdftoolsError} kind "pdftools": "input", "start", "password" (a wrong or missing
 *   password is not a structural problem), "exit" for another exit code, "data", "version"
 * @throws {Error} kind "timeout" at the deadline, kind "limit" past the cap
 * @example
 *   def c as pdftools.Check init pdftools.check($p, pdftools.inputFile("in.pdf"));
 *   if (not $c.ok) {
 *       io.printf("%s\n", strings.join(lists.concat($c.errors, $c.warnings), "\n"));
 *   }
 */
export func check(p as Pdftools, input as Input) as Check {
    def started as time.Time init time.now();
    checkInput($input);
    def ready as Pdftools init withQpdf($p, $started);
    def j as Job init job($started);
    defer fs.removeAll($j.dir);
    def args as list of string init passwordArgs($j, $input);
    $args = lists.concat($args, ["--check", staged($j, $input)]);
    def r as Ran init execute($ready, $j, "qpdf", $ready.qpdf, $args);
    $r.secrets = secretsOf([$input.password]);
    if (not lists.contains([0, 2, 3], $r.exitCode)) {
        qpdfFailed($r);
    }
    if ($r.exitCode == 2) {
        for (def line in lines($r.stderr)) {
            if (passwordRefused($line)) {
                qpdfFailed($r);
            }
        }
    }
    return checkOf($r);
}
