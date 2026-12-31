# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - white-box tests for the qpdf topic. Spliced into
# pdftools_test.j via include.

/**
 * The fake's directory with qpdf answering `run` and `decrypt` calls by
 * writing the sample PDF to its output.
 *
 * @return {string} the directory
 */
func qpdfDir() {
    def d as string init fakeDir();
    writes($d, "qpdf.run", record(SAMPLE_PDF));
    writes($d, "qpdf.decrypt", record(SAMPLE_PDF));
    return $d;
}

/**
 * Assert that no argument list the fake got holds a password.
 *
 * @param d {string} the fake's directory
 * @param passwords {list of string} the passwords
 */
func assertOffTheCommandLine(d as string, passwords as list of string) {
    def log as string init fs.readString($d + "/argv.log");
    for (def pw in $passwords) {
        testing.assertFalse(strings.contains($log, $pw));
    }
    for (def mode in lines(fs.readString($d + "/secrets.mode"))) {
        testing.assertEqual($mode, "600");
    }
}

func testSelectRunsPagesOnThePrimaryInput() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    def r as Result init select(fake($d), sample($d), "3,1-2");
    testing.assertEqual($r.data, record(SAMPLE_PDF));
    testing.assertEqual(len($r.warnings), 0);
    def call as list of string init calls($d)[0];
    testing.assertEqual($call[..6], ["qpdf", $d + "/sample.pdf", "--pages", ".", "3,1-2", "--"]);
    testing.assertTrue(strings.endsWith($call[6], "/out/result.pdf"));
    testing.assertEqual(len($call), 7);
    try {
        select(fake($d), sample($d), "");
        missed("no pages");
    } catch (e) {
        assertPdftools($e, "input");
    }
}

func testAResultGoesToAFile() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    def r as Result init linearize(fake($d), sample($d), Target{path: $d + "/web.pdf"});
    testing.assertEqual($r.path, $d + "/web.pdf");
    testing.assertEqual(len($r.data), 0);
    testing.assertEqual($r.size, len(record(SAMPLE_PDF)));
    testing.assertEqual(fs.readBytes($d + "/web.pdf"), record(SAMPLE_PDF));
    testing.assertEqual(calls($d)[0][2], "--linearize");
}

func testExitThreeIsAResultWithWarnings() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    answer(
        $d,
        "qpdf.run",
        "",
        "WARNING: x.pdf: file is damaged\nqpdf: operation succeeded with warnings; resulting " +
            "file may have some problems\n",
        3);
    def r as Result init rotate(fake($d), sample($d), 90, "");
    testing.assertEqual($r.warnings, ["x.pdf: file is damaged"]);
    answer($d, "qpdf.decrypt", "", "", 3);
    testing.assertEqual(len(decrypt(fake($d), sample($d)).warnings), 1);
}

func testQpdfFailuresHaveTheirReasons() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    for (def rec in [RANGE_ERR, RANGE_ERR_Q11]) {
        answer($d, "qpdf.run", "", recorded($rec), 2);
        try {
            select(fake($d), sample($d), "1-9");
            missed("1-9");
        } catch (e) {
            assertPdftools($e, "pages");
        }
    }
    answer($d, "qpdf.run", "", recorded(PASSWORD_ERR), 2);
    try {
        linearize(fake($d), sample($d));
        missed("password");
    } catch (e) {
        assertPdftools($e, "password");
    }
    answer($d, "qpdf.run", "", "qpdf: something else\n", 2);
    try {
        linearize(fake($d), sample($d));
        missed("exit 2");
    } catch (e) {
        assertPdftools($e, "exit");
        testing.assertEqual($e.message, "pdftools: qpdf exit 2: qpdf: something else");
    }
    answer($d, "qpdf.run", "", "", 0);
    fs.remove($d + "/qpdf.run.result");
    try {
        linearize(fake($d), sample($d));
        missed("no output");
    } catch (e) {
        assertPdftools($e, "data");
    }
}

func testMergeTakesEveryPartInOrder() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    def parts as list of Part init [
        Part{input: sample($d), pages: "3"},
        Part{input: inputBytes(record(ONE_PDF)), pages: ""},
        Part{input: sample($d), pages: "1-2"}
    ];
    merge(fake($d), $parts);
    def call as list of string init calls($d)[0];
    testing.assertEqual($call[..3], ["qpdf", "--empty", "--pages"]);
    testing.assertEqual($call[3], $d + "/sample.pdf");
    testing.assertEqual($call[4], "3");
    testing.assertTrue(strings.endsWith($call[5], "/in/0.pdf"));
    testing.assertEqual($call[6..9], ["1-z", $d + "/sample.pdf", "1-2"]);
    testing.assertEqual($call[9], "--");
    for (def bad in [[], [Part{input: sample($d), pages: "x"}]]) {
        try {
            merge(fake($d), $bad);
            missed("parts");
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
}

func testMergePasswordsGoIntoAnArgumentFile() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    def parts as list of Part init [
        Part{input: keyed(sample($d), "first secret"), pages: "1"},
        Part{input: sample($d), pages: "2"}
    ];
    merge(fake($d), $parts);
    def call as list of string init calls($d)[0];
    testing.assertEqual($call[..3], ["qpdf", "--empty", "--pages"]);
    testing.assertTrue(strings.startsWith($call[3], "@"));
    testing.assertEqual($call[4], "--");
    testing.assertEqual(
        secrets($d)[0],
        [$d + "/sample.pdf", "--password=first secret", "1", $d + "/sample.pdf", "2"]);
    assertOffTheCommandLine($d, ["first secret"]);
}

func testSplitCollectsThePiecesInPageOrder() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    fs.mkdir($d + "/qpdf.run.files");
    for (def name in ["part-01-02.pdf", "part-03-04.pdf", "part-11-11.pdf", "part-05-10.pdf"]) {
        fs.writeBytes($d + "/qpdf.run.files/" + $name, record(SAMPLE_PDF));
    }
    def s as Split init split(fake($d), sample($d), 2);
    def got as list of string init [];
    for (def piece in $s.pieces) {
        $got[] = $piece.pages;
        testing.assertEqual($piece.data, record(SAMPLE_PDF));
    }
    testing.assertEqual($got, ["1-2", "3-4", "5-10", "11"]);
    def call as list of string init calls($d)[0];
    testing.assertEqual($call[2], "--split-pages=2");
    testing.assertTrue(strings.endsWith($call[3], "/out/pieces/part.pdf"));
    for (def n in [0, -1, MAX_EVERY + 1]) {
        try {
            split(fake($d), sample($d), $n);
            missed(convert.toString($n));
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
}

func testSplitRefusesPiecesThatAreNotPdf() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    fs.mkdir($d + "/qpdf.run.files");
    fs.writeString($d + "/qpdf.run.files/part-1.pdf", "not a pdf");
    try {
        split(fake($d), sample($d), 1);
        missed("not a pdf");
    } catch (e) {
        assertPdftools($e, "data");
    }
    fs.removeAll($d + "/qpdf.run.files");
    fs.remove($d + "/qpdf.run.result");
    try {
        split(fake($d), sample($d), 1);
        missed("no pieces");
    } catch (e) {
        assertPdftools($e, "data");
    }
}

func testSplitRangesRunsOncePerRange() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    def s as Split init splitRanges(fake($d), keyed(sample($d), "pw 1"), ["1-2", "3-z"]);
    testing.assertEqual(len($s.pieces), 2);
    testing.assertEqual($s.pieces[1].pages, "3-z");
    testing.assertEqual(len(calls($d)), 2);
    testing.assertEqual(calls($d)[1][3..7], ["--pages", ".", "3-z", "--"]);
    testing.assertEqual(secrets($d), [["pw 1"], ["pw 1"]]);
    testing.assertEqual(calls($d)[0][1], calls($d)[1][1]);
    assertOffTheCommandLine($d, ["pw 1"]);
    for (def bad in [[], ["1", "0"]]) {
        try {
            splitRanges(fake($d), sample($d), $bad);
            missed("ranges");
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
}

func testSplitRangesWritesABytesInputOnce() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    def input as Input init inputBytes(record(SAMPLE_PDF));
    splitRanges(fake($d), $input, ["1", "2", "3"]);
    def seen as list of list of string init calls($d);
    testing.assertEqual(len($seen), 3);
    for (def call in $seen) {
        testing.assertTrue(strings.endsWith($call[1], "/in/0.pdf"));
        testing.assertEqual($call[1], $seen[0][1]);
    }
}

func testWarningsAreCappedAndCounted() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    def many as string init "";
    for (def i in 0..MAX_WARNINGS + 5) {
        $many = $many + "WARNING: w" + convert.toString($i) + "\n";
    }
    def end as string init "qpdf: operation succeeded with warnings\n";
    answer($d, "qpdf.run", "", $many + $end, 3);
    def got as list of string init linearize(fake($d), sample($d)).warnings;
    testing.assertEqual(len($got), MAX_WARNINGS + 1);
    testing.assertEqual($got[MAX_WARNINGS - 1], "w999");
    testing.assertEqual($got[MAX_WARNINGS], "5 more warnings");
    $got = splitRanges(fake($d), sample($d), ["1", "2"]).warnings;
    testing.assertEqual(len($got), MAX_WARNINGS + 1);
    testing.assertEqual($got[MAX_WARNINGS], "1010 more warnings");
    answer($d, "qpdf.run", "", strings.replicate($many, 500) + $end, 3);
    $got = linearize(fake($d), sample($d)).warnings;
    testing.assertEqual(len($got), MAX_WARNINGS + 1);
    testing.assertTrue(regex.matches("^at least [0-9]+ more warnings$", $got[MAX_WARNINGS]));
    def errors as string init strings.replace($many, "WARNING: ", "qpdf: ");
    answer($d, "qpdf.check", "", $errors + $many, 2);
    def c as Check init check(fake($d), sample($d));
    testing.assertEqual(len($c.errors), MAX_WARNINGS + 1);
    testing.assertEqual($c.errors[MAX_WARNINGS], "5 more errors");
    testing.assertEqual($c.warnings[MAX_WARNINGS], "5 more warnings");
}

func testReasonsAreReadFromTheirOwnLines() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    for (def said in [
        "qpdf: /tmp/numeric range.pdf: unable to find trailer dictionary",
        "WARNING: /tmp/in numeric range 1.pdf: file is damaged",
        "WARNING: /tmp/a.pdf: invalid password"
    ]) {
        answer($d, "qpdf.run", "", $said + "\n", 2);
        try {
            select(fake($d), sample($d), "1");
            missed($said);
        } catch (e) {
            assertPdftools($e, "exit");
        }
    }
    # `--rotate` names no file
    for (def said in ["error at * in numeric range *1-9", "error in numeric range 1-9"]) {
        answer($d, "qpdf.run", "", "qpdf: " + $said + ": number 9 out of range\n", 2);
        try {
            rotate(fake($d), sample($d), 90, "1-9");
            missed($said);
        } catch (e) {
            assertPdftools($e, "pages");
        }
    }
}

func testRotateAndSetRotation() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    rotate(fake($d), sample($d), 90, "1,3");
    rotate(fake($d), sample($d), -270, "");
    setRotation(fake($d), sample($d), 0, "r1");
    testing.assertEqual(calls($d)[0][2], "--rotate=+90:1,3");
    testing.assertEqual(calls($d)[1][2], "--rotate=-270:1-z");
    testing.assertEqual(calls($d)[2][2], "--rotate=0:r1");
    for (def angle in [0, 45, 360, -360]) {
        try {
            rotate(fake($d), sample($d), $angle, "");
            missed(convert.toString($angle));
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
    for (def angle in [-90, 45, 360]) {
        try {
            setRotation(fake($d), sample($d), $angle, "");
            missed(convert.toString($angle));
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
}

func testEncryptKeepsEveryPasswordOffTheCommandLine() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    def e as Encryption init encryption("user secret", "owner secret");
    $e.print = "low";
    $e.modify = "none";
    $e.extract = false;
    $e.cleartextMetadata = true;
    encrypt(fake($d), keyed(sample($d), "input secret"), $e);
    def call as list of string init calls($d)[0];
    testing.assertTrue(strings.startsWith($call[1], "--password-file="));
    testing.assertEqual($call[2], $d + "/sample.pdf");
    testing.assertTrue(strings.startsWith($call[3], "@"));
    testing.assertTrue(strings.endsWith($call[4], "/out/result.pdf"));
    testing.assertEqual(len($call), 5);
    testing.assertEqual(
        secrets($d),
        [
            ["input secret"],
            [
                "--encrypt",
                "user secret",
                "owner secret",
                "256",
                "--print=low",
                "--modify=none",
                "--extract=n",
                "--cleartext-metadata",
                "--"
            ]
        ]);
    assertOffTheCommandLine($d, ["user secret", "owner secret", "input secret"]);
    testing.assertFalse(fs.exists(path.dir(path.dir($call[4]))));
}

func testEncryptWithAes128AndAnEmptyUserPassword() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    def e as Encryption init encryption("", "owner");
    $e.method = "aes128";
    encrypt(fake($d), sample($d), $e);
    testing.assertEqual(
        secrets($d)[0],
        [
            "--encrypt",
            "",
            "owner",
            "128",
            "--use-aes=y",
            "--print=full",
            "--modify=all",
            "--extract=y",
            "--"
        ]);
    testing.assertEqual(len(calls($d)[0]), 4);
}

func testEncryptRefusesWeakOrBrokenSettings() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    def bad as list of Encryption init [];
    for (def i in 0..9) {
        def e as Encryption init encryption("user", "owner");
        match ($i) {
            when 0 { $e.ownerPassword = ""; }
            when 1 { $e.ownerPassword = "user"; }
            when 2 { $e.method = "rc4"; }
            when 3 { $e.method = "rc4-40"; }
            when 4 { $e.method = "aes512"; }
            when 5 { $e.print = "high"; }
            when 6 { $e.modify = "some"; }
            when 7 { $e.userPassword = "two\nlines"; }
            else { $e.ownerPassword = strings.replicate("o", MAX_PASSWORD + 1); }
        }
        $bad[] = $e;
    }
    for (def i in 0..len($bad)) {
        try {
            encrypt(fake($d), sample($d), $bad[$i]);
            missed("encryption " + convert.toString($i));
        } catch (e) {
            assertPdftools($e, "input");
            if ($i == 2 or $i == 3) {
                testing.assertTrue(strings.contains($e.message, "RC4 encryption is refused"));
            }
        }
    }
    testing.assertEqual(len(calls($d)), 0);
}

func testDecryptUsesThePasswordFile() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    decrypt(fake($d), keyed(inputBytes(record(SAMPLE_PDF)), " spaced pw "));
    def call as list of string init calls($d)[0];
    testing.assertTrue(strings.startsWith($call[1], "--password-file="));
    testing.assertTrue(strings.endsWith($call[2], "/in/0.pdf"));
    testing.assertEqual($call[3], "--decrypt");
    testing.assertEqual(fs.readString($d + "/secrets.log"), " spaced pw \n----\n");
    assertOffTheCommandLine($d, ["spaced pw"]);
}

func testTheCapCountsSplitPieces() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    fs.mkdir($d + "/qpdf.run.files");
    for (def n in 1..21) {
        fs.writeBytes(
            $d + "/qpdf.run.files/part-" + convert.toString($n) + ".pdf",
            record(SAMPLE_PDF));
    }
    def p as Pdftools init fake($d);
    $p.maxOutput = len(record(SAMPLE_PDF)) * 10;
    try {
        split($p, sample($d), 1);
        missed("pieces past the cap");
    } catch (e) {
        testing.assertEqual($e.kind, "limit");
    }
}

func testTheCapStopsARunWritingIntoASubdirectory() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    fs.writeString($d + "/qpdf.run.big", "200000");
    def p as Pdftools init fake($d);
    $p.maxOutput = 100000;
    def start as time.Time init time.now();
    try {
        split($p, sample($d), 1);
        missed("a piece past the cap");
    } catch (e) {
        testing.assertEqual($e.kind, "limit");
    }
    testing.assertTrue(since($start) < 4000);
}

func testEncryptRefusesAPasswordStartingWithADash() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    for (def pair in [["--print=none", "o2"], ["u", "-o"], ["", "--"]]) {
        try {
            encryption($pair[0], $pair[1]);
            missed($pair[0] + " " + $pair[1]);
        } catch (e) {
            assertPdftools($e, "input");
            testing.assertFalse(strings.contains($e.message, $pair[0] + $pair[1]));
        }
        try {
            encrypt(
                fake($d),
                sample($d),
                Encryption{userPassword: $pair[0], ownerPassword: $pair[1]});
            missed("encrypt " + $pair[0] + " " + $pair[1]);
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
    testing.assertEqual(len(calls($d)), 0);
}

func testARunWithAPasswordWithholdsItsErrorOutput() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    answer(
        $d,
        "qpdf.run",
        "",
        "\nqpdf: unrecognized argument top-s3cret (encryption options must be " +
            "terminated with --)\n",
        2);
    for (def i in 0..2) {
        try {
            if ($i == 0) {
                encrypt(fake($d), sample($d), encryption("top-s3cret", "owner"));
            } else {
                linearize(fake($d), keyed(sample($d), "top-s3cret"));
            }
            missed("exit 2");
        } catch (e) {
            assertPdftools($e, "exit");
            def err as PdftoolsError init $e;
            testing.assertEqual($err.stderr, "");
            testing.assertFalse(strings.contains($err.message, "s3cret"));
            testing.assertTrue(strings.contains($err.message, "withheld"));
        }
    }
    answer(
        $d,
        "qpdf.run",
        "",
        "WARNING: object 3: top-s3cret\nWARNING: xref damaged\n" + SUCCEEDED_WITH_WARNINGS + "\n",
        3);
    def r as Result init linearize(fake($d), keyed(sample($d), "top-s3cret"));
    testing.assertEqual($r.warnings, [WITHHELD, "xref damaged"]);
}

func testAUsageErrorShowsTheQpdfLine() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    answer(
        $d,
        "qpdf.run",
        "",
        "\nqpdf: unrecognized argument --bogus\n\nFor help:\n  qpdf --help=usage       usage " +
            "information\n  qpdf --help             general help and a topic list\n\n",
        2);
    try {
        linearize(fake($d), sample($d));
        missed("exit 2");
    } catch (e) {
        assertPdftools($e, "exit");
        testing.assertEqual(
            $e.message,
            "pdftools: qpdf exit 2: qpdf: unrecognized argument --bogus");
    }
}

func testATargetInAReadOnlyDirectoryIsRefusedBeforeQpdfRuns() {
    def d as string init qpdfDir();
    defer fs.removeAll($d);
    fs.mkdir($d + "/ro");
    fs.chmod($d + "/ro", 0o500);
    defer fs.chmod($d + "/ro", 0o700);
    if (writable($d + "/ro")) {
        return;
    }
    try {
        linearize(fake($d), sample($d), Target{path: $d + "/ro/out.pdf"});
        missed("a read-only directory");
    } catch (e) {
        assertPdftools($e, "input");
    }
    testing.assertEqual(len(calls($d)), 0);
}
