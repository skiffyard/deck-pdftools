#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

/**
 * Prepare a scanned PDF for OCR and file the result:
 * jennifer run examples/scan.j <scan.pdf> <out-dir> <owner-password>
 *
 * Renders every page to a 300 dpi grayscale PNG (the input for
 * @skiffyard/tesseract), turns the even pages upright when the scanner
 * fed them upside down, and writes a linearized, AES-256 encrypted copy
 * that anyone may open and print but not change. Needs qpdf 11 or 12 and
 * poppler's pdftoppm on PATH.
 */
use io;
use os;

import "../src/pdftools.j" as pdftools;

if (len(os.ARGS) != 4) {
    io.eprintf("usage: scan.j <scan.pdf> <out-dir> <owner-password>\n");
    exit 2;
}
def p as pdftools.Pdftools init pdftools.detect();
if ($p.popplerVersion == "") {
    io.eprintf("scan.j: poppler (pdftoppm) is not installed\n");
    exit 1;
}
def dir as string init os.ARGS[2];
def upright as pdftools.Result init pdftools.rotate(
    $p,
    pdftools.inputFile(os.ARGS[1]),
    180,
    "1-z:even");
def files as list of string init pdftools.renderFiles(
    $p,
    pdftools.inputBytes($upright.data),
    $dir,
    pdftools.RenderOptions{dpi: 300, gray: true});
io.printf("%d pages rendered for OCR\n", len($files));

def e as pdftools.Encryption init pdftools.encryption("", os.ARGS[3]);
$e.modify = "none";
def locked as pdftools.Result init pdftools.encrypt($p, pdftools.inputBytes($upright.data), $e);
def web as pdftools.Result init pdftools.linearize(
    $p,
    pdftools.inputBytes($locked.data),
    pdftools.Target{path: $dir + "/filed.pdf"});
io.printf("wrote %s (%d bytes)\n", $web.path, $web.size);
for (def w in $web.warnings) {
    io.printf("qpdf warned: %s\n", $w);
}
