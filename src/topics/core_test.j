# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - white-box tests for the core topic, and the helpers every
# topic's tests share. Spliced into pdftools_test.j via include.

include "fixtures/fake_test.j";
include "fixtures/records_test.j";

/**
 * Mark a call that should have thrown. The error reaches the test's own
 * `catch`, whose assertions on kind and reason then fail.
 *
 * @param what {string} what got through
 * @throws {Error} always, with `kind` `"missed"`
 */
func missed(what as string) {
    throw Error{kind: "missed", message: $what};
}

/**
 * The bytes of a recording.
 *
 * @param chunks {list of string} the constant from records_test.j
 * @return {bytes} the bytes
 */
func record(chunks as list of string) {
    return encoding.fromText("base64", strings.join($chunks, ""));
}

/**
 * The text of a recording.
 *
 * @param chunks {list of string} the constant from records_test.j
 * @return {string} the text
 */
func recorded(chunks as list of string) {
    return encoding.decode("utf-8", record($chunks));
}

/**
 * A fresh directory for the fake, made the one it uses: the fake as
 * `qpdf`, `pdftotext` and `pdftoppm` in its `bin/`, and `sample.pdf`.
 *
 * @return {string} the directory; remove it with `fs.removeAll`
 */
func fakeDir() {
    def d as string init fs.realpath(fs.makeTempDir("", "pdftools-test-"));
    os.setEnv("FAKE_PDFTOOLS_DIR", $d);
    fs.mkdir($d + "/bin");
    for (def name in ["qpdf", "pdftotext", "pdftoppm"]) {
        fs.writeString($d + "/bin/" + $name, FAKE_PROGRAM);
        fs.chmod($d + "/bin/" + $name, 0o755);
    }
    fs.writeBytes($d + "/sample.pdf", record(SAMPLE_PDF));
    return $d;
}

/**
 * Settings that run the fakes by path, with both versions known so no
 * call asks for them.
 *
 * @param d {string} the fake's directory
 * @return {Pdftools} the settings
 */
func fake(d as string) {
    def p as Pdftools init Pdftools{};
    $p.qpdf = $d + "/bin/qpdf";
    $p.pdftotext = $d + "/bin/pdftotext";
    $p.pdftoppm = $d + "/bin/pdftoppm";
    $p.qpdfVersion = "12.2.0";
    $p.popplerVersion = "25.03.0";
    return $p;
}

/**
 * The sample PDF in the fake's directory, as an input.
 *
 * @param d {string} the fake's directory
 * @return {Input} the input
 */
func sample(d as string) {
    return inputFile($d + "/sample.pdf");
}

/**
 * An input with a password, as `InputOptions` sets it.
 *
 * @param input {Input} the input
 * @param password {string} the password
 * @return {Input} the input with the password
 */
func keyed(input as Input, password as string) {
    def out as Input init $input;
    $out.password = $password;
    return $out;
}

/**
 * Whether this user can still write in a directory: root can whatever its
 * mode, so the tests of read-only directories skip then.
 *
 * @param dir {string} the directory
 * @return {bool} whether a file could be made there
 */
func writable(dir as string) {
    try {
        fs.writeString($dir + "/probe", "");
        fs.remove($dir + "/probe");
        return true;
    } catch (e) {
        return false;
    }
}

/**
 * Give the fake its answer for a key.
 *
 * @param d {string} the fake's directory
 * @param key {string} such as `qpdf.json`, `qpdf.run`, `pdftotext.version`
 * @param out {string} its standard output
 * @param err {string} its error output
 * @param code {int} its exit code
 */
func answer(d as string, key as string, out as string, err as string, code as int) {
    fs.writeString($d + "/" + $key + ".out", $out);
    fs.writeString($d + "/" + $key + ".err", $err);
    fs.writeString($d + "/" + $key + ".exit", convert.toString($code));
}

/**
 * Give the fake the file it writes to its last argument for a key.
 *
 * @param d {string} the fake's directory
 * @param key {string} the key
 * @param data {bytes} the file
 */
func writes(d as string, key as string, data as bytes) {
    fs.writeBytes($d + "/" + $key + ".result", $data);
}

/**
 * Every call the fake got, in order: the program's name, then its
 * arguments.
 *
 * @param d {string} the fake's directory
 * @return {list of list of string} each call
 */
func calls(d as string) {
    return blocks($d + "/argv.log");
}

/**
 * The password and argument files the fake read, in order.
 *
 * @param d {string} the fake's directory
 * @return {list of list of string} each file's lines
 */
func secrets(d as string) {
    return blocks($d + "/secrets.log");
}

/**
 * The `----`-separated blocks of a log.
 *
 * @param file {string} the log
 * @return {list of list of string} the blocks
 */
func blocks(file as string) {
    def out as list of list of string init [];
    if (not fs.exists($file)) {
        return $out;
    }
    def current as list of string init [];
    def all as list of string init strings.split(fs.readString($file), "\n");
    for (def i in 0..len($all) - 1) {
        if ($all[$i] == "----") {
            $out[] = $current;
            $current = [];
        } else {
            $current[] = $all[$i];
        }
    }
    return $out;
}

/**
 * Assert that a call threw a pdftools error with a reason.
 *
 * @param e {PdftoolsError} the caught error
 * @param reason {string} the reason expected
 */
func assertPdftools(e as PdftoolsError, reason as string) {
    testing.assertEqual($e.kind, "pdftools");
    testing.assertEqual($e.reason, $reason);
    testing.assertTrue(strings.startsWith($e.message, "pdftools: "));
}

# exits 0 while process $1 runs. `kill` is the shell's own: a slim image has no
# such program. A zombie counts as gone: in a container whose first process
# does not reap, a killed orphan stays one
def const RUNNING as string init 'kill -0 "$1" 2>/dev/null || exit 1
[ -r "/proc/$1/stat" ] || exit 0
read -r stat < "/proc/$1/stat"
case "${stat##*) }" in Z*) exit 1 ;; esac';

/**
 * Whether a process is still running.
 *
 * @param pidFile {string} the file holding its pid
 * @return {bool} whether it runs, a zombie not counted
 */
func alive(pidFile as string) {
    def pid as string init strings.trim(fs.readString($pidFile));
    return os.run(["sh", "-c", RUNNING, "sh", $pid]).exitCode == 0;
}

/**
 * Whether a process ends within two seconds.
 *
 * @param pidFile {string} the file holding its pid
 * @return {bool} whether it ended
 */
func gone(pidFile as string) {
    for (def i in 0..40) {
        if (not alive($pidFile)) {
            return true;
        }
        time.sleep(time.fromMilliseconds(50));
    }
    return false;
}

/**
 * Milliseconds since a start time.
 *
 * @param start {time.Time} the start
 * @return {int} the milliseconds
 */
func since(start as time.Time) {
    return time.milliseconds(time.sub(time.now(), $start));
}

# --- local and the settings -------------------------------------------------

func testLocalDefaults() {
    def p as Pdftools init Pdftools{};
    testing.assertEqual($p.qpdf, "qpdf");
    testing.assertEqual($p.pdftotext, "pdftotext");
    testing.assertEqual($p.pdftoppm, "pdftoppm");
    testing.assertEqual($p.timeoutMs, 0);
    testing.assertEqual($p.maxOutput, 0);
    testing.assertEqual($p.qpdfVersion, "");
    testing.assertEqual($p.popplerVersion, "");
}

/**
 * Settings with one field broken.
 *
 * @param i {int} which one
 * @return {Pdftools} the settings
 */
func badSettings(i as int) {
    def p as Pdftools init Pdftools{};
    match ($i) {
        when 0 { $p.qpdf = ""; }
        when 1 { $p.qpdf = "qp\ndf"; }
        when 2 { $p.pdftotext = "pdf\u0001totext"; }
        when 3 { $p.timeoutMs = -1; }
        when 4 { $p.maxOutput = -1; }
        when 5 { $p.maxOutput = MAX_OUTPUT + 1; }
        when 6 { $p.qpdfVersion = "12"; }
        else { $p.popplerVersion = "25.03"; }
    }
    return $p;
}

func testCheckPdftoolsRefusesEveryBrokenField() {
    for (def i in 0..8) {
        try {
            checkPdftools(badSettings($i));
            missed("settings " + convert.toString($i));
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
    def p as Pdftools init Pdftools{};
    $p.pdftotext = "";
    $p.pdftoppm = "";
    $p.timeoutMs = math.MAX_INT;
    $p.maxOutput = MAX_OUTPUT;
    $p.qpdfVersion = "11.0.0";
    checkPdftools($p);
}

func testAMissingQpdfIsReasonStart() {
    def p as Pdftools init Pdftools{};
    $p.qpdf = "no-such-qpdf-for-the-deck";
    try {
        qpdfVersion($p);
        missed("qpdfVersion");
    } catch (e) {
        assertPdftools($e, "start");
        def err as PdftoolsError init $e;
        testing.assertEqual($err.program, "qpdf");
        testing.assertTrue(strings.contains($e.message, "not found on PATH"));
    }
    $p.qpdf = "/etc/hostname";
    try {
        qpdfVersion($p);
        missed("not executable");
    } catch (e) {
        assertPdftools($e, "start");
    }
}

# --- versions ------------------------------------------------------------------

func testQpdfVersionReadsEachRecording() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q12), "", 0);
    testing.assertEqual(qpdfVersion($p), "12.2.0");
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q11), "", 0);
    testing.assertEqual(qpdfVersion($p), "11.3.0");
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q10), "", 0);
    try {
        qpdfVersion($p);
        missed("10.1.0");
    } catch (e) {
        assertPdftools($e, "version");
        testing.assertTrue(strings.contains($e.message, "qpdf 10.1.0 is not supported"));
    }
    testing.assertEqual(calls($d)[0], ["qpdf", "--version"]);
}

func testQpdfVersionChecksTheSupportedRange() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    for (def v in ["10.6.3", "9.1.1", "13.0.0", "20.0.0"]) {
        answer($d, "qpdf.version", "qpdf version " + $v + "\n", "", 0);
        try {
            qpdfVersion($p);
            missed($v);
        } catch (e) {
            assertPdftools($e, "version");
        }
    }
    for (def v in ["11.0.0", "11.9.1", "12.4.2", "12.99.99"]) {
        answer($d, "qpdf.version", "qpdf version " + $v + "\nRun qpdf --copyright\n", "", 0);
        testing.assertEqual(qpdfVersion($p), $v);
    }
}

func testQpdfVersionRefusesOutputThatIsNotOne() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    for (def out in [
        "",
        "qpdf 12.2.0\n",
        "qpdf version 12.2\n",
        " qpdf version 12.2.0\n",
        "qpdf version 12.2.0 extra\n",
        "Run qpdf --copyright\nqpdf version 12.2.0\n"
    ]) {
        answer($d, "qpdf.version", $out, "", 0);
        try {
            qpdfVersion($p);
            missed($out);
        } catch (e) {
            assertPdftools($e, "data");
        }
    }
}

func testPopplerVersionReadsEachRecording() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    def texts as list of list of string init [
        PDFTOTEXT_VERSION_P25,
        PDFTOTEXT_VERSION_P22,
        PDFTOTEXT_VERSION_P20
    ];
    def ppms as list of list of string init [
        PDFTOPPM_VERSION_P25,
        PDFTOPPM_VERSION_P22,
        PDFTOPPM_VERSION_P20
    ];
    def wants as list of string init ["25.03.0", "22.12.0", "20.09.0"];
    for (def i in 0..3) {
        answer($d, "pdftotext.version", "", recorded($texts[$i]), 0);
        answer($d, "pdftoppm.version", "", recorded($ppms[$i]), 0);
        testing.assertEqual(popplerVersion($p), $wants[$i]);
    }
    testing.assertEqual(calls($d)[0], ["pdftotext", "-v"]);
    testing.assertEqual(calls($d)[1], ["pdftoppm", "-v"]);
}

func testPopplerVersionChecksTheFloorAndAgreement() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    answer($d, "pdftotext.version", "", "pdftotext version 0.86.1\n", 0);
    answer($d, "pdftoppm.version", "", "pdftoppm version 0.86.1\n", 0);
    try {
        popplerVersion($p);
        missed("0.86.1");
    } catch (e) {
        assertPdftools($e, "version");
    }
    answer($d, "pdftoppm.version", "", "pdftoppm version 25.03.0\n", 0);
    answer($d, "pdftotext.version", "", "pdftotext version 22.12.0\n", 0);
    try {
        popplerVersion($p);
        missed("two versions");
    } catch (e) {
        assertPdftools($e, "data");
    }
    answer($d, "pdftotext.version", "", "pdftoppm version 25.03.0\n", 0);
    try {
        popplerVersion($p);
        missed("the wrong program");
    } catch (e) {
        assertPdftools($e, "data");
    }
    answer($d, "pdftotext.version", "pdftotext version 26.11.0\n", "", 0);
    $p.pdftoppm = "";
    testing.assertEqual(popplerVersion($p), "26.11.0");
}

func testANonZeroExitCarriesTheErrorOutput() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    answer($d, "qpdf.version", "", "something\nwent wrong\n", 2);
    try {
        qpdfVersion($p);
        missed("exit 2");
    } catch (e) {
        assertPdftools($e, "exit");
        def err as PdftoolsError init $e;
        testing.assertEqual($err.exitCode, 2);
        testing.assertEqual($err.program, "qpdf");
        testing.assertEqual($err.stderr, "something\nwent wrong\n");
        testing.assertEqual($err.message, "pdftools: qpdf exit 2: went wrong");
    }
}

func testTheErrorOutputIsCut() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    answer($d, "qpdf.version", "", strings.replicate("x", 10000) + "\n\u001b[31mred\n", 1);
    try {
        qpdfVersion($p);
        missed("exit 1");
    } catch (e) {
        def err as PdftoolsError init $e;
        testing.assertEqual(len($err.stderr), MAX_ERROR_TEXT);
        testing.assertTrue(strings.endsWith($err.message, "?[31mred"));
    }
}

func testNonUtf8ErrorOutputIsShownAsLatin1() {
    testing.assertEqual(errorText(encoding.fromText("hex", "ff41")), "ÿA");
    testing.assertEqual(errorText(encoding.encode("utf-8", "Grüße")), "Grüße");
}

# --- detect ------------------------------------------------------------------------

func testDetectFillsBothVersions() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    $p.qpdfVersion = "";
    $p.popplerVersion = "";
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q11), "", 0);
    answer($d, "pdftotext.version", "", recorded(PDFTOTEXT_VERSION_P22), 0);
    answer($d, "pdftoppm.version", "", recorded(PDFTOPPM_VERSION_P22), 0);
    def got as Pdftools init detect($p);
    testing.assertEqual($got.qpdfVersion, "11.3.0");
    testing.assertEqual($got.popplerVersion, "22.12.0");
    testing.assertEqual(len(calls($d)), 3);
}

func testDetectWithoutPopplerLeavesItsVersionEmpty() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    $p.pdftotext = "no-such-pdftotext-for-the-deck";
    $p.popplerVersion = "25.03.0";
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q12), "", 0);
    def got as Pdftools init detect($p);
    testing.assertEqual($got.qpdfVersion, "12.2.0");
    testing.assertEqual($got.popplerVersion, "");
    $p.pdftotext = "";
    $p.pdftoppm = "";
    testing.assertEqual(detect($p).popplerVersion, "");
}

func testDetectRefusesAnOldPoppler() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q12), "", 0);
    answer($d, "pdftotext.version", "", "pdftotext version 0.62.0\n", 0);
    answer($d, "pdftoppm.version", "", "pdftoppm version 0.62.0\n", 0);
    try {
        detect($p);
        missed("0.62.0");
    } catch (e) {
        assertPdftools($e, "version");
    }
}

func testWithQpdfDetectsOnlyWhatIsMissing() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    withQpdf($p, time.now());
    testing.assertEqual(len(calls($d)), 0);
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q12), "", 0);
    $p.qpdfVersion = "";
    testing.assertEqual(withQpdf($p, time.now()).qpdfVersion, "12.2.0");
    testing.assertEqual(len(calls($d)), 1);
    $p.qpdfVersion = "10.1.0";
    try {
        withQpdf($p, time.now());
        missed("10.1.0");
    } catch (e) {
        assertPdftools($e, "version");
    }
}

func testWithPopplerRefusesAProgramTurnedOff() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    $p.pdftoppm = "";
    try {
        withPoppler($p, time.now(), "pdftoppm");
        missed("pdftoppm off");
    } catch (e) {
        assertPdftools($e, "start");
        def err as PdftoolsError init $e;
        testing.assertEqual($err.program, "pdftoppm");
    }
    withPoppler($p, time.now(), "pdftotext");
}

# --- running -------------------------------------------------------------------------

func testTheDeadlineStopsTheProcessGroup() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    $p.timeoutMs = 300;
    fs.writeString($d + "/qpdf.version.sleep", "30");
    def start as time.Time init time.now();
    try {
        qpdfVersion($p);
        missed("the deadline");
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
        testing.assertTrue(strings.startsWith($e.message, "pdftools: "));
    }
    testing.assertTrue(since($start) < 5000);
    testing.assertTrue(gone($d + "/child.pid"));
}

func testTheDeadlineKillsAChildThatIgnoresTerm() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    $p.timeoutMs = 300;
    fs.writeString($d + "/qpdf.version.stubborn", "wait");
    try {
        qpdfVersion($p);
        missed("the deadline");
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
    }
    testing.assertTrue(gone($d + "/child.pid"));
}

func testACancelledCallKillsAChildThatIgnoresTerm() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    fs.writeString($d + "/qpdf.version.stubborn", "wait");
    def t as task of string init spawn {
        return qpdfVersion($p);
    };
    for (def i in 0..200) {
        if (fs.exists($d + "/child.pid")) {
            break;
        }
        time.sleep(time.fromMilliseconds(10));
    }
    testing.assertTrue(fs.exists($d + "/child.pid"));
    time.sleep(time.fromMilliseconds(50));
    task.cancel($t);
    try {
        task.wait($t);
        missed("a cancelled call");
    } catch (e) {
        testing.assertEqual($e.kind, "cancelled");
    }
    testing.assertTrue(gone($d + "/child.pid"));
}

func testABackgroundChildOfANormalExitIsKilled() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q12), "", 0);
    fs.writeString($d + "/qpdf.version.stubborn", "exit");
    def p as Pdftools init fake($d);
    $p.qpdfVersion = "";
    testing.assertEqual(qpdfVersion($p), "12.2.0");
    testing.assertTrue(gone($d + "/child.pid"));
}

func testTheLargestCapIsMaxInt() {
    def p as Pdftools init Pdftools{};
    $p.maxOutput = math.MAX_INT;
    checkPdftools($p);
    testing.assertEqual(capOf($p), MAX_OUTPUT);
    $p.maxOutput = 0;
    testing.assertEqual(capOf($p), DEFAULT_MAX_OUTPUT);
    $p.maxOutput = MAX_OUTPUT + 1;
    try {
        checkPdftools($p);
        missed("past MAX_OUTPUT");
    } catch (e) {
        assertPdftools($e, "input");
    }
}

func testTheOutputCapIsLimit() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    $p.maxOutput = 1000;
    answer($d, "qpdf.version", strings.replicate("y", 5000), "", 0);
    try {
        qpdfVersion($p);
        missed("the cap");
    } catch (e) {
        testing.assertEqual($e.kind, "limit");
        testing.assertTrue(strings.contains($e.message, "1000-byte cap"));
    }
}

func testTheScratchDirectoryIsPrivateAndRemoved() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def saved as string init os.getEnv("TMPDIR");
    def had as bool init os.hasEnv("TMPDIR");
    os.setEnv("TMPDIR", $d + "/tmp");
    fs.mkdir($d + "/tmp");
    def p as Pdftools init fake($d);
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q12), "", 0);
    qpdfVersion($p);
    testing.assertEqual(strings.trim(fs.readString($d + "/cwd.mode")), "700");
    answer($d, "qpdf.version", "", "no\n", 2);
    try {
        qpdfVersion($p);
    } catch (e) {
        assertPdftools($e, "exit");
    }
    def left as list of string init fs.list($d + "/tmp");
    if ($had) {
        os.setEnv("TMPDIR", $saved);
    } else {
        os.unsetEnv("TMPDIR");
    }
    testing.assertEqual(len($left), 0);
}

func testNoScratchDirectoryIsReasonStart() {
    def was as string init os.getEnv("TMPDIR");
    def had as bool init os.hasEnv("TMPDIR");
    os.setEnv("TMPDIR", "/no/such/directory");
    def reason as string init "";
    try {
        job(time.now());
    } catch (e) {
        if ($e.kind == "pdftools") {
            def err as PdftoolsError init $e;
            $reason = $err.reason;
        }
    }
    if ($had) {
        os.setEnv("TMPDIR", $was);
    } else {
        os.unsetEnv("TMPDIR");
    }
    testing.assertEqual($reason, "start");
}

func testVersionQueriesCountAgainstTheDeadline() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    $p.qpdfVersion = "";
    $p.popplerVersion = "";
    $p.timeoutMs = 1000;
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q12), "", 0);
    answer($d, "pdftotext.version", "", recorded(PDFTOTEXT_VERSION_P20), 0);
    answer($d, "pdftoppm.version", "", recorded(PDFTOPPM_VERSION_P20), 0);
    for (def key in ["qpdf.version", "qpdf.run", "pdftotext.version", "pdftotext.run"]) {
        fs.writeString($d + "/" + $key + ".sleep", "0.7");
    }
    writes($d, "qpdf.run", record(SAMPLE_PDF));
    writes($d, "pdftotext.run", record(TEXT));
    def late as int init 0;
    try {
        linearize($p, sample($d));
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
        $late = $late + 1;
    }
    try {
        text($p, sample($d));
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
        $late = $late + 1;
    }
    try {
        detect($p);
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
        $late = $late + 1;
    }
    testing.assertEqual($late, 3);
}

func testARelativeProgramRunsFromTheScratchDirectory() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    answer($d, "qpdf.version", recorded(QPDF_VERSION_Q12), "", 0);
    def p as Pdftools init fake($d);
    # through the current directory's own name to the root and down again: the
    # scratch directory has no such neighbour
    def up as string init "../" + path.base(os.cwd()) + "/";
    for (def part in strings.split(os.cwd(), "/")) {
        if ($part != "") {
            $up = $up + "../";
        }
    }
    $p.qpdf = $up + strings.trimPrefix($d, "/") + "/bin/qpdf";
    testing.assertEqual(qpdfVersion($p), "12.2.0");
    def was as string init os.getEnv("PATH");
    os.setEnv("PATH", $up + strings.trimPrefix($d, "/") + "/bin:" + $was);
    defer os.setEnv("PATH", $was);
    $p.qpdf = "qpdf";
    testing.assertEqual(qpdfVersion($p), "12.2.0");
}

func testAVersionOfManyDigitsIsRefused() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def huge as string init "99999999999999999999.0.0";
    for (def field in ["qpdf", "poppler"]) {
        def p as Pdftools init fake($d);
        if ($field == "qpdf") {
            $p.qpdfVersion = $huge;
        } else {
            $p.popplerVersion = $huge;
        }
        try {
            checkPdftools($p);
            missed($field);
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
    try {
        qpdfVersionOf("qpdf version " + $huge);
        missed("qpdf");
    } catch (e) {
        assertPdftools($e, "data");
    }
    try {
        popplerVersionOf("pdftotext", "pdftotext version " + $huge);
        missed("pdftotext");
    } catch (e) {
        assertPdftools($e, "data");
    }
}

func testTooManyOpenProcessesIsKindLimit() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def held as list of os.Process init [];
    def kind as string init "";
    try {
        while (len($held) < 5000) {
            $held[] = os.spawn(["true"], os.SpawnOptions{});
            os.waitBytes($held[len($held) - 1]);
        }
    } catch (e) {
        $kind = $e.kind;
    }
    testing.assertEqual($kind, "limit");
    $kind = "";
    try {
        qpdfVersion(fake($d));
    } catch (e) {
        $kind = $e.kind;
    }
    for (def proc in $held) {
        os.release($proc);
    }
    testing.assertEqual($kind, "limit");
}

func testLongErrorOutputIsReadInPart() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def file as string init $d + "/long.stderr";
    def line as string init "WARNING: " + strings.replicate("é", 500) + "\n";
    fs.writeString($file, strings.replicate($line, 6000) + "qpdf: the end\n");
    def text as string init errorOutput($file);
    testing.assertTrue(len(encoding.encode("utf-8", $text)) < MAX_ERROR_OUTPUT + ERROR_OUTPUT_END);
    testing.assertTrue(strings.endsWith($text, "\nqpdf: the end\n"));
    for (def got in strings.split(strings.trimSuffix($text, "qpdf: the end\n"), "\n")) {
        testing.assertTrue($got == "" or $got + "\n" == $line);
    }
    fs.writeString($file, "short\n");
    testing.assertEqual(errorOutput($file), "short\n");
}

func testVersionNumbersCompare() {
    testing.assertTrue(older("10.6.3", "11.0.0"));
    testing.assertTrue(older("12.9.9", "13.0.0"));
    testing.assertFalse(older("11.0.0", "11.0.0"));
    testing.assertFalse(older("20.9.0", "9.9.9"));
    testing.assertEqual(numbers("25.03.0"), [25, 3, 0]);
}
