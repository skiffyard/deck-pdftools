#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

/**
 * Write the test PDFs into a directory with the core `pdf` module:
 * `sample.pdf`, three pages (US Letter, A4, US Letter) with one line of
 * text each and a bookmark per page, and `one.pdf`, one A5 page. Used by
 * tools/record/record.sh and tools/pdftools-gate.j.
 *
 * Usage: jennifer run tools/record/samples.j <dir>
 */
use fs;
use io;
use os;

import "pdf.j" as pdf;

/**
 * A page with one line of text.
 *
 * @param width {int} the width in points
 * @param height {int} the height in points
 * @param line {string} the text
 * @return {pdf.Page} the page
 */
func textPage(width as int, height as int, line as string) {
    return pdf.text(pdf.page($width, $height), 72, $height - 100, "Helvetica", 18, $line);
}

if (len(os.ARGS) != 2) {
    io.eprintf("usage: samples.j <dir>\n");
    exit 2;
}
def dir as string init os.ARGS[1];
def doc as pdf.Document init pdf.document();
$doc = pdf.addPage($doc, textPage(612, 792, "Page one: the quick brown fox"));
$doc = pdf.addPage($doc, textPage(595, 842, "Page two: Grüße aus Innsbruck"));
$doc = pdf.addPage($doc, textPage(612, 792, "Page three: the end"));
$doc = pdf.bookmark($doc, 0, 692, "One", 1);
$doc = pdf.bookmark($doc, 1, 742, "Two", 1);
$doc = pdf.bookmark($doc, 2, 692, "Three", 1);
fs.writeBytes($dir + "/sample.pdf", pdf.render($doc));
def one as pdf.Document init pdf.addPage(pdf.document(), textPage(420, 595, "A single A5 page"));
fs.writeBytes($dir + "/one.pdf", pdf.render($one));
