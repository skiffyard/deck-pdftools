# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - white-box tests for the info topic. Spliced into
# pdftools_test.j via include.

/**
 * The sample's JSON with one change.
 *
 * @param ptr {string} where
 * @param value {json.Value} the new node
 * @return {string} the JSON text
 */
func changed(ptr as string, value as json.Value) {
    return json.encode(json.set(json.decode(recorded(INFO_SAMPLE)), $ptr, $value));
}

/**
 * The sample's JSON with one node removed.
 *
 * @param ptr {string} where
 * @return {string} the JSON text
 */
func without(ptr as string) {
    return json.encode(json.remove(json.decode(recorded(INFO_SAMPLE)), $ptr));
}

/**
 * Assert that a text is refused as qpdf JSON.
 *
 * @param s {string} the text
 * @param what {string} the case
 */
func refusedJson(s as string, what as string) {
    try {
        infoOf($s);
        missed($what);
    } catch (e) {
        if ($e.kind == "missed") {
            throw $e;
        }
        assertPdftools($e, "data");
    }
}

func testInfoReadsTheSample() {
    for (def rec in [INFO_SAMPLE, INFO_SAMPLE_Q11]) {
        def i as Info init infoOf(recorded($rec));
        testing.assertEqual($i.pdfVersion, "1.7");
        testing.assertEqual(len($i.pages), 3);
        testing.assertEqual($i.pages[1], Page{number: 2, width: 595.0, height: 842.0, rotation: 0});
        testing.assertEqual($i.pages[2].width, 612.0);
        testing.assertEqual($i.objects, 14);
        testing.assertFalse($i.encrypted);
        testing.assertEqual($i.security.method, "none");
        testing.assertTrue($i.security.permissions.modifyOther);
        testing.assertFalse($i.linearized);
        testing.assertEqual(
            $i.outlines,
            [
                Outline{title: "One", level: 1, page: 1},
                Outline{title: "Two", level: 1, page: 2},
                Outline{title: "Three", level: 1, page: 3}
            ]);
        testing.assertEqual(len($i.attachments), 0);
        testing.assertEqual($i.metadata, {"Producer": "Jennifer pdf"});
    }
}

func testInfoReadsRotationEncryptionLinearizationAttachments() {
    def r as Info init infoOf(recorded(INFO_ROTATED));
    testing.assertEqual(
        [$r.pages[0].rotation, $r.pages[1].rotation, $r.pages[2].rotation],
        [90, 0, 180]);
    def a as Info init infoOf(recorded(INFO_AES256));
    testing.assertTrue($a.encrypted);
    testing.assertEqual($a.security.method, "AESv3");
    testing.assertEqual($a.security.bits, 256);
    testing.assertTrue($a.security.userPasswordMatched);
    testing.assertFalse($a.security.ownerPasswordMatched);
    testing.assertEqual(len($a.pages), 3);
    def b as Info init infoOf(recorded(INFO_AES128));
    testing.assertEqual($b.security.method, "AESv2");
    testing.assertEqual($b.security.bits, 128);
    testing.assertTrue($b.security.ownerPasswordMatched);
    testing.assertFalse($b.security.permissions.extract);
    testing.assertTrue($b.security.permissions.printLow);
    testing.assertFalse($b.security.permissions.printHigh);
    testing.assertFalse($b.security.permissions.modify);
    testing.assertTrue(infoOf(recorded(INFO_LINEAR)).linearized);
    testing.assertEqual(infoOf(recorded(INFO_ATTACHED)).attachments, ["note.txt"]);
}

func testInfoRunsQpdfWithTheKeysAndThePasswordFile() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    answer($d, "qpdf.json", recorded(INFO_AES256), "", 0);
    def i as Info init info($p, keyed(sample($d), "user pw"));
    testing.assertTrue($i.encrypted);
    testing.assertEqual(len($i.warnings), 0);
    def call as list of string init calls($d)[0];
    testing.assertEqual($call[0], "qpdf");
    testing.assertTrue(strings.startsWith($call[1], "--password-file="));
    testing.assertEqual(
        $call[2..],
        [
            "--json=2",
            "--json-key=pages",
            "--json-key=encrypt",
            "--json-key=outlines",
            "--json-key=attachments",
            "--json-key=qpdf",
            $d + "/sample.pdf"
        ]);
    testing.assertEqual(secrets($d), [["user pw"]]);
    testing.assertEqual(strings.trim(fs.readString($d + "/secrets.mode")), "600");
    testing.assertFalse(strings.contains(fs.readString($d + "/argv.log"), "user pw"));
}

func testInfoKeepsTheWarningsOfExitThree() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    answer($d, "qpdf.json", recorded(INFO_DAMAGED), recorded(INFO_DAMAGED_ERR), 3);
    def i as Info init info($p, sample($d));
    testing.assertEqual(len($i.pages), 3);
    testing.assertEqual(
        $i.warnings,
        [
            "damaged.pdf: file is damaged",
            "damaged.pdf: can't find startxref",
            "damaged.pdf: Attempting to reconstruct cross-reference table"
        ]);
}

func testAWrongPasswordIsReasonPassword() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    for (def rec in [PASSWORD_ERR, PASSWORD_ERR_Q11]) {
        answer($d, "qpdf.json", "", recorded($rec), 2);
        try {
            info($p, keyed(sample($d), "s3cr3t guess"));
            missed("a wrong password");
        } catch (e) {
            assertPdftools($e, "password");
            def err as PdftoolsError init $e;
            testing.assertEqual($err.exitCode, 2);
            testing.assertFalse(strings.contains(io.sprintf("%v", $e), "s3cr3t"));
        }
    }
}

func testInfoRefusesJsonThatIsNotQpdfs() {
    refusedJson("", "empty");
    refusedJson('{', "not JSON");
    refusedJson("[]", "a list");
    refusedJson(changed("/version", json.scalar(1)), "version 1");
    refusedJson(changed("/qpdf/0/jsonversion", json.scalar(3)), "jsonversion 3");
    refusedJson(changed("/qpdf/0/maxobjectid", json.scalar("14")), "maxobjectid a string");
    refusedJson(changed("/pages", json.map()), "pages a map");
    refusedJson(changed("/pages/0/pageposfrom1", json.scalar(2)), "pageposfrom1 2");
    refusedJson(changed("/pages/0/object", json.scalar("3 0")), "object not a reference");
    refusedJson(changed("/pages/0/object", json.scalar("99 0 R")), "object missing");
    refusedJson(without("/qpdf/1/obj:3 0 R/value/~1MediaBox"), "no media box");
    refusedJson(
        changed("/qpdf/1/obj:3 0 R/value/~1MediaBox", json.list([0, 0, 612])),
        "three numbers");
    refusedJson(
        changed("/qpdf/1/obj:3 0 R/value/~1MediaBox/2", json.scalar("612")),
        "a string in the box");
    refusedJson(changed("/qpdf/1/obj:3 0 R/value/~1Rotate", json.scalar(45)), "rotate 45");
    refusedJson(changed("/qpdf/1/obj:3 0 R/value/~1Rotate", json.scalar("90")), "rotate a string");
    refusedJson(changed("/encrypt/encrypted", json.scalar("false")), "encrypted a string");
    refusedJson(without("/encrypt/capabilities/extract"), "a capability missing");
    refusedJson(changed("/attachments", json.list()), "attachments a list");
    refusedJson(changed("/outlines/0/title", json.scalar(1)), "an outline title");
    refusedJson(changed("/outlines/0/destpageposfrom1", json.scalar("1")), "an outline page");
    refusedJson(without("/qpdf/1/trailer"), "no trailer");
    refusedJson(
        changed("/qpdf/1/obj:3 0 R/value/~1Parent", json.scalar("3 0 R")),
        "a page that is its own parent");
}

func testPageAttributesAreInheritedAndReferencesFollowed() {
    def v as json.Value init json.decode(recorded(INFO_SAMPLE));
    $v = json.remove($v, "/qpdf/1/obj:3 0 R/value/~1MediaBox");
    $v = json.set($v, "/qpdf/1/obj:2 0 R/value/~1MediaBox", json.scalar("20 0 R"));
    $v = json.set($v, "/qpdf/1/obj:20 0 R", json.map({"value": json.list([0, 0, 100.5, 200])}));
    $v = json.set($v, "/qpdf/1/obj:2 0 R/value/~1Rotate", json.scalar(-90));
    def i as Info init infoOf(json.encode($v));
    testing.assertEqual($i.pages[0], Page{number: 1, width: 100.5, height: 200.0, rotation: 270});
    testing.assertEqual($i.pages[1].rotation, 270);
    testing.assertEqual($i.pages[1].width, 595.0);
}

func testNestedOutlinesAreFlattenedInOrder() {
    def v as json.Value init json.decode(recorded(INFO_SAMPLE));
    def deepest as json.Value init json.decode(
        '{"title": "Deepest", "destpageposfrom1": null, "kids": []}');
    def inner as json.Value init json.decode(
        '{"title": "Inner", "destpageposfrom1": 2, "kids": []}');
    $inner = json.append($inner, "/kids", $deepest);
    $v = json.append($v, "/outlines/0/kids", $inner);
    def titles as list of string init [];
    def levels as list of int init [];
    def pages as list of int init [];
    for (def o in infoOf(json.encode($v)).outlines) {
        $titles[] = $o.title;
        $levels[] = $o.level;
        $pages[] = $o.page;
    }
    testing.assertEqual($titles, ["One", "Inner", "Deepest", "Two", "Three"]);
    testing.assertEqual($levels, [1, 2, 3, 1, 1]);
    testing.assertEqual($pages, [1, 2, 0, 2, 3]);
}

# Reading an outline costs what its entries cost, not their number squared.
func testALargeOutlineIsRead() {
    def parts as list of string init [];
    for (def i in 0..20000) {
        $parts[] = '{"title": "x", "destpageposfrom1": 1, "kids": []}';
    }
    def v as json.Value init json.decode('{"outlines": [' + strings.join($parts, ",") + "]\}");
    def started as time.Time init time.now();
    testing.assertEqual(len(outlinesOf($v)), 20000);
    testing.assertTrue(elapsed($started) < 4000);
}

func testMetadataKeepsOnlyText() {
    def v as json.Value init json.decode(recorded(INFO_SAMPLE));
    $v = json.set($v, "/qpdf/1/obj:10 0 R/value/~1Title", json.scalar("u:Grüße"));
    $v = json.set($v, "/qpdf/1/obj:10 0 R/value/~1Author", json.scalar("b:ff00"));
    $v = json.set($v, "/qpdf/1/obj:10 0 R/value/~1Trapped", json.scalar("/False"));
    testing.assertEqual(
        infoOf(json.encode($v)).metadata,
        {"Producer": "Jennifer pdf", "Title": "Grüße"});
}

# --- check ---------------------------------------------------------------------

func testCheckReadsEachRecording() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    answer($d, "qpdf.check", recorded(CHECK_SAMPLE), "", 0);
    testing.assertEqual(
        check($p, sample($d)),
        Check{
            ok: true,
            pdfVersion: "1.7",
            encrypted: false,
            linearized: false,
            warnings: [],
            errors: []
        });
    testing.assertEqual(calls($d)[0], ["qpdf", "--check", $d + "/sample.pdf"]);
    answer($d, "qpdf.check", recorded(CHECK_LINEAR), "", 0);
    testing.assertTrue(check($p, sample($d)).linearized);
    answer($d, "qpdf.check", recorded(CHECK_AES256), "", 0);
    def a as Check init check($p, keyed(sample($d), "owner pw"));
    testing.assertTrue($a.ok and $a.encrypted);
    testing.assertEqual($a.pdfVersion, "1.7 extension level 8");
}

func testCheckReportsProblemsAsTheResult() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    answer($d, "qpdf.check", recorded(CHECK_DAMAGED), recorded(CHECK_DAMAGED_ERR), 3);
    def c as Check init check($p, sample($d));
    testing.assertFalse($c.ok);
    testing.assertEqual(len($c.warnings), 3);
    testing.assertEqual(len($c.errors), 0);
    answer($d, "qpdf.check", recorded(CHECK_TRUNCATED), recorded(CHECK_TRUNCATED_ERR), 3);
    $c = check($p, sample($d));
    testing.assertFalse($c.ok);
    testing.assertEqual(
        $c.warnings[3],
        "truncated.pdf: unable to find trailer dictionary while recovering damaged file");
    answer($d, "qpdf.check", recorded(CHECK_TRUNCATED_Q11), recorded(CHECK_TRUNCATED_ERR_Q11), 2);
    $c = check($p, sample($d));
    testing.assertFalse($c.ok);
    testing.assertEqual(len($c.warnings), 3);
    testing.assertEqual(
        $c.errors,
        ["truncated.pdf: unable to find trailer dictionary while recovering damaged file"]);
}

func testCheckThrowsForAPasswordAndStrangeExits() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    answer($d, "qpdf.check", "", recorded(PASSWORD_ERR), 2);
    try {
        check($p, sample($d));
        missed("no password");
    } catch (e) {
        assertPdftools($e, "password");
    }
    answer($d, "qpdf.check", "", "crash\n", 1);
    try {
        check($p, sample($d));
        missed("exit 1");
    } catch (e) {
        assertPdftools($e, "exit");
    }
    answer($d, "qpdf.check", "checking x\nFile is not linearized\n", "", 0);
    try {
        check($p, sample($d));
        missed("lines missing");
    } catch (e) {
        assertPdftools($e, "data");
    }
}

func testCheckNeverKeepsARecoveredUserPassword() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    def out as string init strings.replace(
        recorded(CHECK_AES256),
        "User password = \n",
        "User password = hunter2\n");
    testing.assertTrue(strings.contains($out, "hunter2"));
    answer($d, "qpdf.check", $out, "", 0);
    def c as Check init check($p, keyed(sample($d), "owner pw"));
    testing.assertFalse(strings.contains(io.sprintf("%v", $c), "hunter2"));
    answer($d, "qpdf.check", strings.replace($out, "No syntax", "Syntax"), "", 0);
    try {
        check($p, keyed(sample($d), "owner pw"));
        missed("lines missing");
    } catch (e) {
        testing.assertFalse(strings.contains(io.sprintf("%v", $e), "hunter2"));
    }
}

# qpdf writes the user password it recovers from an RC4 or AES-128 file in the
# file's own encoding, not UTF-8.
func testARecoveredUserPasswordMayBeAnyBytes() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    def latin as bytes init encoding.encode("iso-8859-1", "Gr\u00fc\u00dfe");
    def parts as list of bytes init [
        encoding.encode("utf-8", '"recovereduserpassword": "'),
        $latin,
        encoding.encode("utf-8", '",')
    ];
    def json2 as bytes init binary.join(
        binary.split(
            encoding.encode("utf-8", recorded(INFO_AES128)),
            encoding.encode("utf-8", '"recovereduserpassword": "",')),
        binary.join($parts, encoding.encode("utf-8", "")));
    testing.assertTrue(binary.contains($json2, $latin));
    answer($d, "qpdf.json", "", "", 0);
    fs.writeBytes($d + "/qpdf.json.out", $json2);
    def i as Info init info($p, keyed(sample($d), "owner pw"));
    testing.assertEqual($i.security.method, "AESv2");
    answer($d, "qpdf.check", "", "", 0);
    fs.writeBytes(
        $d + "/qpdf.check.out",
        binary.join(
            binary.split(
                encoding.encode("utf-8", recorded(CHECK_AES256)),
                encoding.encode("utf-8", "User password = \n")),
            encoding.encode("iso-8859-1", "User password = Gr\u00fc\u00dfe\n")));
    testing.assertTrue(check($p, keyed(sample($d), "owner pw")).ok);
}

func testCheckWithholdsLinesNamingThePassword() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    answer(
        $d,
        "qpdf.check",
        recorded(CHECK_DAMAGED),
        "WARNING: dict key top-s3cret\nqpdf: top-s3cret: broken\nqpdf: other\n",
        3);
    def c as Check init check(fake($d), keyed(sample($d), "top-s3cret"));
    testing.assertEqual($c.warnings[len($c.warnings) - 1], WITHHELD);
    testing.assertEqual($c.errors, [WITHHELD, "other"]);
}
