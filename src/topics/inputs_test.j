# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - white-box tests for the inputs topic. Spliced into
# pdftools_test.j via include.

func testInputsAndTargets() {
    def a as Input init inputFile("x.pdf");
    testing.assertEqual($a.path, "x.pdf");
    testing.assertEqual(len($a.data), 0);
    testing.assertEqual($a.password, "");
    def b as Input init keyed(inputBytes(record(SAMPLE_PDF)), "pw");
    testing.assertEqual($b.path, "");
    testing.assertEqual($b.password, "pw");
    testing.assertEqual(Target{path: "o.pdf"}.path, "o.pdf");
    testing.assertEqual(Target{}.path, "");
}

func testCheckInputRefusesWhatIsNotAPdf() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    fs.writeString($d + "/text.txt", "hello\n");
    def none as bytes;
    def bad as list of Input init [
        Input{path: "", data: $none, password: ""},
        Input{path: $d + "/sample.pdf", data: record(SAMPLE_PDF), password: ""},
        inputFile($d + "/missing.pdf"),
        inputFile($d),
        inputFile($d + "/text.txt"),
        inputFile($d + "/a\nb.pdf"),
        inputBytes(encoding.encode("utf-8", "not a pdf")),
        keyed(sample($d), "line\nbreak"),
        keyed(sample($d), strings.replicate("p", MAX_PASSWORD + 1))
    ];
    for (def i in 0..len($bad)) {
        try {
            checkInput($bad[$i]);
            missed("input " + convert.toString($i));
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
    checkInput(sample($d));
    checkInput(keyed(inputBytes(record(SAMPLE_PDF)), "Grüße und mehr"));
    def junk as bytes init encoding.encode("utf-8", strings.replicate(" ", 1000));
    checkInput(inputBytes(binary.join([$junk, record(SAMPLE_PDF)])));
}

func testCheckTargetRefusesAMissingDirectory() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    for (def t in [
        Target{path: $d + "/no/such/out.pdf"},
        Target{path: $d},
        Target{path: $d + "/a\u0007.pdf"}
    ]) {
        try {
            checkTarget($t);
            missed($t.path);
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
    checkTarget(Target{path: $d + "/out.pdf"});
    checkTarget(Target{});
}

func testPageRangesAreStrict() {
    for (def ok in ["1", "1-3", "1-3,5", "r1", "z", "1-z", "r3-r1", "1-z:odd", "2-8,10:even"]) {
        checkPages($ok);
    }
    for (def bad in [
        "",
        "0",
        "01",
        "1-",
        "-1",
        "1,,2",
        "1 - 3",
        "1-3;",
        "x",
        "--decrypt",
        "@args",
        "1:odd:even",
        "2-8:even,10",
        strings.replicate("1,", 3000) + "1"
    ]) {
        try {
            checkPages($bad);
            missed($bad);
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
}

func testSecretFilesAreOwnerOnly() {
    def j as Job init job(time.now());
    defer fs.removeAll($j.dir);
    def file as string init secretFile($j, "pw\n");
    testing.assertEqual(fs.stat($file).mode & 0o777, 0o600);
    testing.assertEqual(fs.readString($file), "pw\n");
    testing.assertTrue(secretFile($j, "x") != $file);
    testing.assertEqual(argumentFile($j, ["a", "b c"])[..1], "@");
    testing.assertEqual(passwordArgs($j, inputFile("x.pdf")), []);
}

func testRelativePathsAreMadeAbsolute() {
    testing.assertEqual(absolute("/a/b.pdf"), "/a/b.pdf");
    testing.assertEqual(absolute("@b.pdf"), path.join(os.cwd(), "@b.pdf"));
    testing.assertEqual(absolute("-b.pdf"), path.join(os.cwd(), "-b.pdf"));
}

func testBytesAreStagedInTheScratchDirectory() {
    def j as Job init job(time.now());
    defer fs.removeAll($j.dir);
    def a as string init staged($j, inputBytes(record(SAMPLE_PDF)));
    def b as string init staged($j, inputBytes(record(ONE_PDF)));
    testing.assertEqual($a, $j.dir + "/in/0.pdf");
    testing.assertEqual($b, $j.dir + "/in/1.pdf");
    testing.assertEqual(fs.readBytes($b), record(ONE_PDF));
}

func testDeliveredWritesOrReturns() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def j as Job init job(time.now());
    defer fs.removeAll($j.dir);
    fs.writeBytes($j.dir + "/out/result.pdf", record(SAMPLE_PDF));
    def r as Result init delivered($j.dir + "/out/result.pdf", Target{}, ["w"]);
    testing.assertEqual($r.data, record(SAMPLE_PDF));
    testing.assertEqual($r.size, len(record(SAMPLE_PDF)));
    testing.assertEqual($r.warnings, ["w"]);
    def w as Result init delivered($j.dir + "/out/result.pdf", Target{path: $d + "/out.pdf"}, []);
    testing.assertEqual($w.path, $d + "/out.pdf");
    testing.assertEqual(len($w.data), 0);
    testing.assertEqual(fs.readBytes($d + "/out.pdf"), record(SAMPLE_PDF));
    fs.writeString($j.dir + "/out/bad.pdf", "nope");
    for (def t in [Target{}, Target{path: $d + "/bad.pdf"}]) {
        try {
            delivered($j.dir + "/out/bad.pdf", $t, []);
            missed("not a PDF");
        } catch (e) {
            assertPdftools($e, "data");
        }
    }
    testing.assertFalse(fs.exists($d + "/bad.pdf"));
    try {
        delivered($j.dir + "/out/none.pdf", Target{}, []);
        missed("no file");
    } catch (e) {
        assertPdftools($e, "data");
    }
}

func testPlaceCopiesAcrossFileSystems() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    fs.writeString($d + "/a.pdf", "%PDF-1.7 a");
    fs.chmod($d + "/a.pdf", 0o640);
    place($d + "/a.pdf", $d + "/b.pdf");
    testing.assertEqual(fs.readString($d + "/b.pdf"), "%PDF-1.7 a");
    def shm as string init "/dev/shm";
    if (fs.isDir($shm)) {
        def f as string init fs.makeTempFile($shm, "pdftools-test-");
        defer fs.remove($f);
        fs.writeString($f, "%PDF-1.7 c");
        fs.chmod($f, 0o640);
        place($f, $d + "/c.pdf");
        testing.assertEqual(fs.readString($d + "/c.pdf"), "%PDF-1.7 c");
        testing.assertEqual(fs.stat($d + "/c.pdf").mode & 0o777, 0o640);
        for (def name in fs.list($d)) {
            testing.assertFalse(strings.startsWith($name, ".pdftools-"));
        }
    }
}

func testPlaceClosesWhatItOpenedWhenTheCopyFails() {
    if (not fs.isDir("/proc/self/fd")) {
        return;
    }
    def d as string init fakeDir();
    defer fs.removeAll($d);
    # a directory is neither renamed over a file nor read
    fs.mkdir($d + "/dir");
    fs.writeString($d + "/b.pdf", "old");
    def before as int init len(fs.list("/proc/self/fd"));
    for (def i in 0..5) {
        try {
            place($d + "/dir", $d + "/b.pdf");
            missed("a directory");
        } catch (e) {
            testing.assertEqual($e.kind, "runtime");
        }
    }
    testing.assertEqual(len(fs.list("/proc/self/fd")), $before);
    testing.assertEqual(fs.readString($d + "/b.pdf"), "old");
    for (def name in fs.list($d)) {
        testing.assertFalse(strings.startsWith($name, ".pdftools-"));
    }
}

func testThePdfHeaderIsSearchedInTheBytes() {
    testing.assertTrue(pdfHeader(encoding.encode("utf-8", "junk%PDF-1.7")));
    # bytes 02 55 04 44 62 d0 are "0255044462d0" in hex: %PDF- across byte borders
    testing.assertFalse(pdfHeader(encoding.fromText("hex", "0255044462d0")));
}

func testAnUnreadableInputIsReasonInput() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    fs.chmod($d + "/sample.pdf", 0o000);
    defer fs.chmod($d + "/sample.pdf", 0o600);
    if (writable($d) and os.run(["test", "-r", $d + "/sample.pdf"]).exitCode == 0) {
        return;
    }
    try {
        checkInput(sample($d));
        missed("an unreadable input");
    } catch (e) {
        assertPdftools($e, "input");
    }
}

func testAResultThatCannotBePlacedIsReasonOutput() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def j as Job init job(time.now());
    defer fs.removeAll($j.dir);
    fs.writeBytes($j.dir + "/out/result.pdf", record(SAMPLE_PDF));
    fs.mkdir($d + "/ro");
    fs.chmod($d + "/ro", 0o500);
    defer fs.chmod($d + "/ro", 0o700);
    if (writable($d + "/ro")) {
        return;
    }
    try {
        delivered($j.dir + "/out/result.pdf", Target{path: $d + "/ro/out.pdf"}, []);
        missed("a read-only directory");
    } catch (e) {
        assertPdftools($e, "output");
    }
}
