#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

/**
 * The deck against the real qpdf and poppler: run by tools/check-extra.sh
 * inside a gate image (tools/gate). The test PDFs come from
 * tools/record/samples.j (the core pdf module). Prints one line per check
 * and exits 1 on the first failure. With a qpdf the deck refuses (major 10)
 * it checks the refusal and runs the text checks alone.
 *
 * Usage: jennifer run tools/pdftools-gate.j <qpdf-major> <poppler-major>
 */
use convert;
use encoding;
use fs;
use io;
use lists;
use os;
use strings;

import "../src/pdftools.j" as pdftools;

/**
 * Stop with a failure.
 *
 * @param what {string} the check that failed
 */
func failed(what as string) {
    io.printf("FAIL %s\n", $what);
    exit 1;
}

/**
 * Report a check.
 *
 * @param ok {bool} whether it held
 * @param what {string} the check
 */
func check(ok as bool, what as string) {
    if (not $ok) {
        failed($what);
    }
    io.printf("ok   %s\n", $what);
}

/**
 * Check a caught pdftools error's reason.
 *
 * @param e {pdftools.PdftoolsError} the caught error
 * @param reason {string} the reason expected
 * @param what {string} the check
 */
func refused(e as pdftools.PdftoolsError, reason as string, what as string) {
    check($e.kind == "pdftools" and $e.reason == $reason, $what + " (" + $e.message + ")");
}

/**
 * An input with a password.
 *
 * @param original {pdftools.Input} the input
 * @param password {string} the password
 * @return {pdftools.Input} the input with the password
 */
func keyed(original as pdftools.Input, password as string) {
    def out as pdftools.Input init $original;
    $out.password = $password;
    return $out;
}

/**
 * The page count of a PDF.
 *
 * @param settings {pdftools.Pdftools} the settings
 * @param pdf {pdftools.Input} the PDF
 * @return {int} its pages
 */
func pageCount(settings as pdftools.Pdftools, pdf as pdftools.Input) {
    return len(pdftools.info($settings, $pdf).pages);
}

/**
 * The text checks, which need no qpdf for inputs without a password.
 *
 * @param settings {pdftools.Pdftools} the settings, with the poppler version
 * @param samplePath {string} the sample PDF
 */
func textChecks(settings as pdftools.Pdftools, samplePath as string) {
    def all as string init pdftools.text($settings, pdftools.inputFile($samplePath));
    check(strings.contains($all, "Grüße aus Innsbruck"), "text, UTF-8");
    def pages as list of string init pdftools.textPages($settings, pdftools.inputFile($samplePath));
    check(
        len($pages) == 3 and strings.contains($pages[2], "the end"),
        "textPages: 3 pages, the third ends the text");
    def o as pdftools.TextOptions init pdftools.TextOptions{};
    $o.layout = true;
    $o.first = 2;
    $o.last = 2;
    def two as string init pdftools.text(
        $settings,
        pdftools.inputBytes(fs.readBytes($samplePath)),
        $o);
    check(
        strings.contains($two, "Page two") and not strings.contains($two, "Page one"),
        "text -layout -f 2 -l 2, from bytes");
    $o.first = 5;
    $o.last = 9;
    try {
        pdftools.text($settings, pdftools.inputFile($samplePath), $o);
        failed("pages 5-9 ran");
    } catch (e) {
        refused($e, "pages", "text of pages past the end");
    }
}

/**
 * The render checks; qpdf reads the page sizes.
 *
 * @param settings {pdftools.Pdftools} the settings, with both versions
 * @param samplePath {string} the sample PDF
 */
func renderChecks(settings as pdftools.Pdftools, samplePath as string) {
    def r as pdftools.RenderOptions init pdftools.RenderOptions{};
    $r.dpi = 72;
    def pngs as list of pdftools.Rendered init pdftools.render(
        $settings,
        pdftools.inputFile($samplePath),
        $r);
    check(
        len($pngs) == 3 and $pngs[2].page == 3 and len($pngs[0].png) > 100,
        "render: 3 PNG pages at 72 dpi");
    $r.first = 2;
    $r.last = 2;
    $r.gray = true;
    def one as list of pdftools.Rendered init pdftools.render(
        $settings,
        pdftools.inputFile($samplePath),
        $r);
    check(len($one) == 1 and $one[0].page == 2, "render page 2, gray");
    $r.first = 7;
    $r.last = 9;
    try {
        pdftools.render($settings, pdftools.inputFile($samplePath), $r);
        failed("render 7-9 ran");
    } catch (e) {
        refused($e, "pages", "render of pages past the end");
    }
    $r = pdftools.RenderOptions{dpi: 72, first: 2, last: 99};
    check(
        len(pdftools.render($settings, pdftools.inputFile($samplePath), $r)) == 2,
        "render pages 2-99 of 3");
    def source as string init encoding.decode("iso-8859-1", fs.readBytes($samplePath));
    # a box of the same length, so that the cross-reference table still holds
    def wide as bytes init encoding.encode(
        "iso-8859-1",
        strings.replace($source, "[0 0 612 792]", "[0 0 99999 9]"));
    try {
        pdftools.render($settings, pdftools.inputBytes($wide));
        failed("pages past MAX_PIXELS were drawn");
    } catch (e) {
        check($e.kind == "limit", "render past MAX_PIXELS: " + $e.message);
    }
}

if (len(os.ARGS) != 3) {
    io.printf("usage: pdftools-gate.j <qpdf-major> <poppler-major>\n");
    exit 2;
}
def work as string init fs.makeTempDir("", "pdftools-gate-");
defer fs.removeAll($work);
def made as os.Result init os.run(["jennifer", "run", "/deck/tools/record/samples.j", $work]);
if ($made.exitCode != 0) {
    failed("samples.j: " + $made.stderr);
}
def sample as string init $work + "/sample.pdf";
def onePage as string init $work + "/one.pdf";

if (os.ARGS[1] == "10") {
    try {
        pdftools.detect();
        failed("qpdf 10 was taken");
    } catch (e) {
        refused($e, "version", "qpdf 10 refused");
    }
    def p as pdftools.Pdftools init pdftools.Pdftools{};
    $p.popplerVersion = pdftools.popplerVersion($p);
    check(strings.startsWith($p.popplerVersion, os.ARGS[2] + "."), "poppler " + $p.popplerVersion);
    textChecks($p, $sample);
    try {
        pdftools.render($p, pdftools.inputFile($sample));
        failed("render ran with qpdf 10");
    } catch (e) {
        refused($e, "version", "render needs a supported qpdf");
    }
    io.printf("pdftools gate: poppler %s passed, qpdf refused\n", $p.popplerVersion);
    exit 0;
}

def p as pdftools.Pdftools init pdftools.detect();
check(strings.startsWith($p.qpdfVersion, os.ARGS[1] + "."), "qpdf " + $p.qpdfVersion);
check(strings.startsWith($p.popplerVersion, os.ARGS[2] + "."), "poppler " + $p.popplerVersion);
def input as pdftools.Input init pdftools.inputFile($sample);

def i as pdftools.Info init pdftools.info($p, $input);
check(
    len($i.pages) == 3 and $i.pages[1].width == 595.0 and $i.pages[1].height == 842.0,
    "info: 3 pages, page 2 A4");
check($i.pdfVersion == "1.7" and not $i.encrypted and not $i.linearized, "info: 1.7, plain");
check(len($i.outlines) == 3 and $i.outlines[2].page == 3, "info: 3 bookmarks");
check($i.metadata["Producer"] == "Jennifer pdf", "info: metadata");
check(pdftools.check($p, $input).ok, "check: clean");

def merged as pdftools.Result init pdftools.merge(
    $p,
    [
        pdftools.Part{input: $input, pages: "3"},
        pdftools.Part{input: pdftools.inputFile($onePage), pages: ""},
        pdftools.Part{input: pdftools.inputBytes(fs.readBytes($sample)), pages: "1-2"}
    ],
    pdftools.Target{path: $work + "/merged.pdf"});
def m as pdftools.Info init pdftools.info($p, pdftools.inputFile($merged.path));
check(
    len($m.pages) == 4 and $m.pages[1].width == 420.0 and $m.pages[3].width == 595.0,
    "merge: 3 + one + 1-2 = 4 pages in order, to a file");
def mtext as list of string init pdftools.textPages($p, pdftools.inputFile($merged.path));
check(strings.contains($mtext[0], "Page three"), "merge: the first page is page three");

def every as pdftools.Split init pdftools.split($p, $input, 1);
check(len($every.pieces) == 3 and $every.pieces[2].pages == "3", "split every page: 3 pieces");
def pairs as pdftools.Split init pdftools.split($p, $input, 2);
check(
    len($pairs.pieces) == 2 and $pairs.pieces[0].pages == "1-2" and
        pageCount($p, pdftools.inputBytes($pairs.pieces[1].data)) == 1,
    "split every 2 pages: 1-2, 3");
def ranges as pdftools.Split init pdftools.splitRanges($p, $input, ["2-3", "1"]);
check(
    pageCount($p, pdftools.inputBytes($ranges.pieces[0].data)) == 2,
    "splitRanges: 2-3 holds 2 pages");
def picked as pdftools.Result init pdftools.select($p, $input, "r1,1");
check(pageCount($p, pdftools.inputBytes($picked.data)) == 2, "select r1,1");
try {
    pdftools.select($p, $input, "1-9");
    failed("1-9 ran");
} catch (e) {
    refused($e, "pages", "select past the end");
}

def turned as pdftools.Result init pdftools.rotate($p, $input, 90, "1,3");
def t as pdftools.Info init pdftools.info($p, pdftools.inputBytes($turned.data));
check(
    $t.pages[0].rotation == 90 and $t.pages[1].rotation == 0 and $t.pages[2].rotation == 90,
    "rotate +90 pages 1,3");
def back as pdftools.Result init pdftools.rotate($p, pdftools.inputBytes($turned.data), -180, "");
def b as pdftools.Info init pdftools.info($p, pdftools.inputBytes($back.data));
check($b.pages[0].rotation == 270 and $b.pages[1].rotation == 180, "rotate -180, relative");
def set as pdftools.Result init pdftools.setRotation($p, pdftools.inputBytes($back.data), 90, "");
def s as pdftools.Info init pdftools.info($p, pdftools.inputBytes($set.data));
check($s.pages[0].rotation == 90 and $s.pages[1].rotation == 90, "setRotation 90, absolute");

def enc as pdftools.Encryption init pdftools.encryption("user pw 1", "owner pw 2");
def locked as pdftools.Result init pdftools.encrypt(
    $p,
    $input,
    $enc,
    pdftools.Target{path: $work + "/locked.pdf"});
check(len($locked.warnings) == 0, "encrypt AES-256 to a file");
def lockedIn as pdftools.Input init pdftools.inputFile($work + "/locked.pdf");
try {
    pdftools.info($p, $lockedIn);
    failed("opened without a password");
} catch (x) {
    refused($x, "password", "no password");
}
try {
    pdftools.info($p, keyed($lockedIn, "guess"));
    failed("opened with a wrong password");
} catch (x) {
    refused($x, "password", "a wrong password");
}
def u as pdftools.Info init pdftools.info($p, keyed($lockedIn, "user pw 1"));
check(
    $u.encrypted and $u.security.method == "AESv3" and $u.security.bits == 256 and
        $u.security.userPasswordMatched,
    "info with the user password: AESv3, 256 bits");
def ow as pdftools.Info init pdftools.info($p, keyed($lockedIn, "owner pw 2"));
check($ow.security.ownerPasswordMatched, "info with the owner password");
def c as pdftools.Check init pdftools.check($p, keyed($lockedIn, "owner pw 2"));
check($c.ok and $c.encrypted, "check an encrypted file");
def opened as pdftools.Result init pdftools.decrypt($p, keyed($lockedIn, "user pw 1"));
check(not pdftools.info($p, pdftools.inputBytes($opened.data)).encrypted, "decrypt");
check(
    strings.contains(pdftools.text($p, keyed($lockedIn, "user pw 1")), "quick brown fox"),
    "text of an encrypted file, through a decrypted copy");
def ro as pdftools.RenderOptions init pdftools.RenderOptions{};
$ro.dpi = 50;
check(
    len(pdftools.render($p, keyed($lockedIn, "owner pw 2"), $ro)) == 3,
    "render an encrypted file");
try {
    pdftools.text($p, $lockedIn);
    failed("pdftotext opened it");
} catch (x) {
    refused($x, "password", "pdftotext without the password");
}
def both as pdftools.Result init pdftools.merge(
    $p,
    [
        pdftools.Part{input: keyed($lockedIn, "user pw 1"), pages: "1"},
        pdftools.Part{input: $input, pages: "2"}
    ]);
check(pageCount($p, pdftools.inputBytes($both.data)) == 2, "merge with an encrypted part");
def rotLocked as pdftools.Result init pdftools.rotate($p, keyed($lockedIn, "owner pw 2"), 90, "1");
def stillLocked as pdftools.Input init keyed(pdftools.inputBytes($rotLocked.data), "user pw 1");
check(pdftools.info($p, $stillLocked).encrypted, "rotate keeps the encryption");

def weak as pdftools.Encryption init pdftools.encryption("", "owner");
$weak.method = "aes128";
$weak.print = "low";
$weak.modify = "none";
$weak.extract = false;
def w as pdftools.Result init pdftools.encrypt($p, $input, $weak);
def wi as pdftools.Info init pdftools.info($p, pdftools.inputBytes($w.data));
check(
    $wi.security.method == "AESv2" and $wi.security.bits == 128 and
        not $wi.security.permissions.extract and $wi.security.permissions.printLow and
        not $wi.security.permissions.printHigh and not $wi.security.permissions.modify,
    "encrypt AES-128, empty user password, restricted");
$weak.method = "rc4";
try {
    pdftools.encrypt($p, $input, $weak);
    failed("RC4 ran");
} catch (x) {
    refused($x, "input", "RC4 refused");
}

def web as pdftools.Result init pdftools.linearize($p, $input);
check(pdftools.info($p, pdftools.inputBytes($web.data)).linearized, "linearize: info");
check(pdftools.check($p, pdftools.inputBytes($web.data)).linearized, "linearize: check");

def raw as string init encoding.decode("iso-8859-1", fs.readBytes($sample));
fs.writeBytes(
    $work + "/damaged.pdf",
    encoding.encode("iso-8859-1", strings.replace($raw, "startxref", "startxreF")));
def damaged as pdftools.Check init pdftools.check($p, pdftools.inputFile($work + "/damaged.pdf"));
check(
    not $damaged.ok and len($damaged.warnings) > 0,
    "check a damaged file: " + strings.join($damaged.warnings, "; "));
def repaired as pdftools.Result init pdftools.select(
    $p,
    pdftools.inputFile($work + "/damaged.pdf"),
    "1-z");
check(len($repaired.warnings) > 0, "exit 3: a result with warnings");
fs.writeBytes($work + "/truncated.pdf", fs.readBytes($sample)[..1700]);
def cut as pdftools.Check init pdftools.check($p, pdftools.inputFile($work + "/truncated.pdf"));
check(
    not $cut.ok and len($cut.errors) + len($cut.warnings) > 0,
    "check a truncated file: " + convert.toString(len($cut.errors)) + " errors, " +
        convert.toString(len($cut.warnings)) + " warnings");

textChecks($p, $sample);
renderChecks($p, $sample);

# a shim in front of the real programs logs every argument list, as `ps`
# would show it; no password may be among them
def shim as string init $work + "/shim";
fs.writeString(
    $shim,
    "#!/bin/sh\nprintf '%s\\n' \"$0\" \"$@\" >>" + $work + "/argv.log\n" +
        "exec \"/usr/bin/$(basename \"$0\")\" \"$@\"\n");
fs.chmod($shim, 0o755);
fs.mkdir($work + "/bin");
for (def name in ["qpdf", "pdftotext", "pdftoppm"]) {
    os.run(["ln", "-s", $shim, $work + "/bin/" + $name]);
}
def watched as pdftools.Pdftools init $p;
$watched.qpdf = $work + "/bin/qpdf";
$watched.pdftotext = $work + "/bin/pdftotext";
$watched.pdftoppm = $work + "/bin/pdftoppm";
def secretly as pdftools.Encryption init pdftools.encryption("shim user pw", "shim owner pw");
def shimmed as pdftools.Result init pdftools.encrypt(
    $watched,
    keyed($lockedIn, "user pw 1"),
    $secretly);
def shimIn as pdftools.Input init keyed(pdftools.inputBytes($shimmed.data), "shim owner pw");
pdftools.info($watched, $shimIn);
pdftools.check($watched, $shimIn);
pdftools.decrypt($watched, $shimIn);
pdftools.merge(
    $watched,
    [
        pdftools.Part{input: $shimIn, pages: "1"},
        pdftools.Part{input: keyed($lockedIn, "owner pw 2"), pages: ""}
    ]);
pdftools.text($watched, $shimIn);
pdftools.render($watched, $shimIn, $ro);
def log as string init fs.readString($work + "/argv.log");
check(
    strings.contains($log, "--password-file=") and strings.contains($log, "\n@") and
        strings.contains($log, "pdftoppm"),
    "shim saw qpdf, poppler, password and argument files");
for (def pw in ["user pw 1", "owner pw 2", "shim user pw", "shim owner pw"]) {
    check(not strings.contains($log, $pw), "no argument list holds " + $pw);
}

def quick as pdftools.Pdftools init $p;
$quick.timeoutMs = 1;
try {
    pdftools.linearize($quick, $input);
    failed("no deadline");
} catch (x) {
    check($x.kind == "timeout", "deadline: " + $x.message);
}
def small as pdftools.Pdftools init $p;
$small.maxOutput = 100;
try {
    pdftools.info($small, $input);
    failed("no cap");
} catch (x) {
    check($x.kind == "limit", "cap: " + $x.message);
}
def pieceBytes as int init 0;
for (def piece in $every.pieces) {
    $pieceBytes = $pieceBytes + len($piece.data);
}
def tight as pdftools.Pdftools init $p;
$tight.maxOutput = $pieceBytes // 2;
try {
    pdftools.split($tight, $input, 1);
    failed("split past the cap");
} catch (x) {
    check($x.kind == "limit", "cap on split pieces: " + $x.message);
}
def ro72 as pdftools.RenderOptions init pdftools.RenderOptions{dpi: 72};
def pngBytes as int init 0;
for (def page in pdftools.render($p, $input, $ro72)) {
    $pngBytes = $pngBytes + len($page.png);
}
$tight.maxOutput = $pngBytes // 2;
try {
    pdftools.render($tight, $input, $ro72);
    failed("render past the cap");
} catch (x) {
    check($x.kind == "limit", "cap on rendered pages: " + $x.message);
}
try {
    pdftools.encrypt(
        $p,
        $input,
        pdftools.Encryption{userPassword: "--print=none", ownerPassword: "o2"});
    failed("a password starting with - ran");
} catch (x) {
    refused($x, "input", "a password starting with - refused");
}
check(lists.contains(fs.list($work), "locked.pdf"), "the work directory is intact");
io.printf("pdftools gate: qpdf %s, poppler %s passed\n", $p.qpdfVersion, $p.popplerVersion);
