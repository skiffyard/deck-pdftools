# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - white-box tests for the poppler topic. Spliced into
# pdftools_test.j via include.

func testTextRunsPdftotext() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    writes($d, "pdftotext.run", record(TEXT));
    testing.assertEqual(text(fake($d), sample($d)), recorded(TEXT));
    def call as list of string init calls($d)[0];
    testing.assertEqual($call[..4], ["pdftotext", "-enc", "UTF-8", $d + "/sample.pdf"]);
    testing.assertTrue(strings.endsWith($call[4], "/out/text.txt"));
    def o as TextOptions init TextOptions{};
    $o.layout = true;
    $o.first = 2;
    $o.last = 3;
    writes($d, "pdftotext.run", record(TEXT_LAYOUT));
    testing.assertEqual(text(fake($d), sample($d), $o), recorded(TEXT_LAYOUT));
    testing.assertEqual(calls($d)[1][3..8], ["-layout", "-f", "2", "-l", "3"]);
}

func testTextPagesSplitsAtTheFormFeeds() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    writes($d, "pdftotext.run", record(TEXT));
    def pages as list of string init textPages(fake($d), sample($d));
    testing.assertEqual(len($pages), 3);
    testing.assertEqual($pages[1], "Page two: Grüße aus Innsbruck\n\n");
    writes($d, "pdftotext.run", encoding.encode("utf-8", "no form feed\n"));
    try {
        textPages(fake($d), sample($d));
        missed("no form feed");
    } catch (e) {
        assertPdftools($e, "data");
    }
    writes($d, "pdftotext.run", encoding.fromText("hex", "ff0c"));
    try {
        text(fake($d), sample($d));
        missed("not UTF-8");
    } catch (e) {
        assertPdftools($e, "data");
    }
}

func testAPasswordReachesPopplerThroughADecryptedCopy() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    writes($d, "qpdf.decrypt", record(SAMPLE_PDF));
    writes($d, "pdftotext.run", record(TEXT));
    text(fake($d), keyed(sample($d), "open sesame"));
    def first as list of string init calls($d)[0];
    testing.assertEqual($first[0], "qpdf");
    testing.assertTrue(strings.startsWith($first[1], "--password-file="));
    testing.assertEqual($first[2..4], [$d + "/sample.pdf", "--decrypt"]);
    testing.assertTrue(regex.matches('/out/plain-[0-9]+\.pdf$', $first[4]));
    testing.assertEqual(calls($d)[1][3], $first[4]);
    testing.assertEqual(secrets($d), [["open sesame"]]);
    testing.assertFalse(strings.contains(fs.readString($d + "/argv.log"), "sesame"));
}

func testPopplerFailuresHaveTheirReasons() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    answer($d, "pdftotext.run", "", recorded(TEXT_PASSWORD_ERR), 1);
    try {
        text(fake($d), sample($d));
        missed("password");
    } catch (e) {
        assertPdftools($e, "password");
        def err as PdftoolsError init $e;
        testing.assertEqual($err.program, "pdftotext");
        testing.assertEqual($err.exitCode, 1);
    }
    answer($d, "pdftotext.run", "", recorded(TEXT_RANGE_ERR), 99);
    try {
        text(fake($d), sample($d));
        missed("range");
    } catch (e) {
        assertPdftools($e, "pages");
    }
    answer($d, "pdftoppm.run", "", recorded(RENDER_RANGE_ERR), 99);
    try {
        render(fake($d), sample($d));
        missed("range");
    } catch (e) {
        assertPdftools($e, "pages");
    }
    answer($d, "pdftoppm.run", "", "I/O Error: x\n", 2);
    try {
        render(fake($d), sample($d));
        missed("exit 2");
    } catch (e) {
        assertPdftools($e, "exit");
    }
}

func testAMissingPopplerIsReasonStart() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    $p.pdftotext = "no-such-pdftotext-for-the-deck";
    $p.popplerVersion = "";
    try {
        text($p, sample($d));
        missed("pdftotext");
    } catch (e) {
        assertPdftools($e, "start");
        def err as PdftoolsError init $e;
        testing.assertEqual($err.program, "pdftotext");
        testing.assertTrue(strings.contains($e.message, "poppler"));
    }
    $p = fake($d);
    $p.pdftoppm = "";
    try {
        render($p, sample($d));
        missed("pdftoppm off");
    } catch (e) {
        assertPdftools($e, "start");
    }
}

func testSpansAreChecked() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    for (def span in [[-1, 0], [0, -2], [5, 3]]) {
        def o as TextOptions init TextOptions{};
        $o.first = $span[0];
        $o.last = $span[1];
        try {
            text(fake($d), sample($d), $o);
            missed("span");
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
    for (def dpi in [0, MIN_DPI - 1, MAX_DPI + 1]) {
        def o as RenderOptions init RenderOptions{};
        $o.dpi = $dpi;
        try {
            render(fake($d), sample($d), $o);
            missed(convert.toString($dpi));
        } catch (e) {
            assertPdftools($e, "input");
        }
    }
    testing.assertEqual(len(calls($d)), 0);
}

func testRenderCollectsThePagesInOrder() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    fs.mkdir($d + "/pdftoppm.run.files");
    for (def name in ["page-02.png", "page-10.png", "page-01.png"]) {
        fs.writeBytes($d + "/pdftoppm.run.files/" + $name, record(RENDER_PNG));
    }
    def o as RenderOptions init RenderOptions{};
    $o.dpi = 300;
    $o.first = 1;
    $o.last = 10;
    $o.gray = true;
    def pages as list of Rendered init render(fake($d), sample($d), $o);
    testing.assertEqual(len($pages), 3);
    testing.assertEqual([$pages[0].page, $pages[1].page, $pages[2].page], [1, 2, 10]);
    testing.assertEqual($pages[2].png, record(RENDER_PNG));
    def call as list of string init calls($d)[0];
    testing.assertEqual(
        $call[..10],
        ["pdftoppm", "-png", "-r", "300", "-gray", "-f", "1", "-l", "10", $d + "/sample.pdf"]);
    testing.assertTrue(strings.endsWith($call[10], "/out/pages/page"));
}

func testRenderRefusesFilesThatAreNotPng() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    fs.mkdir($d + "/pdftoppm.run.files");
    fs.writeString($d + "/pdftoppm.run.files/page-1.png", "not a png");
    try {
        render(fake($d), sample($d));
        missed("not a png");
    } catch (e) {
        assertPdftools($e, "data");
    }
    fs.removeAll($d + "/pdftoppm.run.files");
    try {
        render(fake($d), sample($d));
        missed("no pages");
    } catch (e) {
        assertPdftools($e, "data");
    }
}

func testRenderFilesWritesThePages() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    fs.mkdir($d + "/pdftoppm.run.files");
    fs.writeBytes($d + "/pdftoppm.run.files/page-1.png", record(RENDER_PNG));
    fs.writeBytes($d + "/pdftoppm.run.files/page-2.png", record(RENDER_PNG));
    fs.mkdir($d + "/png");
    def files as list of string init renderFiles(fake($d), sample($d), $d + "/png");
    testing.assertEqual($files, [$d + "/png/page-1.png", $d + "/png/page-2.png"]);
    testing.assertEqual(fs.readBytes($files[1]), record(RENDER_PNG));
    try {
        renderFiles(fake($d), sample($d), $d + "/none");
        missed("no directory");
    } catch (e) {
        assertPdftools($e, "input");
    }
}

func testThePopplerVersionIsReadWhenMissing() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    def p as Pdftools init fake($d);
    $p.popplerVersion = "";
    $p.qpdfVersion = "";
    answer($d, "pdftotext.version", "", recorded(PDFTOTEXT_VERSION_P20), 0);
    answer($d, "pdftoppm.version", "", recorded(PDFTOPPM_VERSION_P20), 0);
    writes($d, "pdftotext.run", record(TEXT));
    text($p, sample($d));
    testing.assertEqual(len(calls($d)), 3);
    testing.assertEqual(calls($d)[2][0], "pdftotext");
}

func testTheCapCountsRenderedPages() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    fs.writeString($d + "/pdftoppm.run.big", "200000");
    def p as Pdftools init fake($d);
    $p.maxOutput = 100000;
    def start as time.Time init time.now();
    try {
        render($p, sample($d));
        missed("pages past the cap");
    } catch (e) {
        testing.assertEqual($e.kind, "limit");
    }
    testing.assertTrue(since($start) < 4000);
}

func testRenderFilesWrapsAFailedWrite() {
    def d as string init fakeDir();
    defer fs.removeAll($d);
    fs.mkdir($d + "/pdftoppm.run.files");
    fs.writeBytes($d + "/pdftoppm.run.files/page-1.png", record(RENDER_PNG));
    fs.mkdir($d + "/ro");
    fs.chmod($d + "/ro", 0o500);
    defer fs.chmod($d + "/ro", 0o700);
    if (writable($d + "/ro")) {
        return;
    }
    try {
        renderFiles(fake($d), sample($d), $d + "/ro");
        missed("a read-only directory");
    } catch (e) {
        assertPdftools($e, "output");
    }
}
