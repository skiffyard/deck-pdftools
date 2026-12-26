#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

/**
 * Print what a PDF holds and whether qpdf finds it sound:
 * jennifer run examples/inspect.j <file.pdf> [password]
 *
 * Needs qpdf 11 or 12 on PATH.
 */
use io;
use os;
use strings;

import "../src/pdftools.j" as pdftools;

if (len(os.ARGS) < 2 or len(os.ARGS) > 3) {
    io.eprintf("usage: inspect.j <file.pdf> [password]\n");
    exit 2;
}
def p as pdftools.Pdftools init pdftools.detect();
def password as string init "";
if (len(os.ARGS) == 3) {
    $password = os.ARGS[2];
}
def input as pdftools.Input init pdftools.inputFile(
    os.ARGS[1],
    pdftools.InputOptions{password: $password});
def i as pdftools.Info init pdftools.info($p, $input);
io.printf("PDF %s, %d pages, %d objects\n", $i.pdfVersion, len($i.pages), $i.objects);
for (def page in $i.pages) {
    io.printf(
        "  page %d: %f|prec=1 x %f|prec=1 pt, rotated %d\n",
        $page.number,
        $page.width,
        $page.height,
        $page.rotation);
}
if ($i.encrypted) {
    io.printf("encrypted: %s, %d bits\n", $i.security.method, $i.security.bits);
}
io.printf("linearized: %t\n", $i.linearized);
for (def o in $i.outlines) {
    io.printf("%s%s -> page %d\n", strings.replicate("  ", $o.level), $o.title, $o.page);
}
for (def name in $i.attachments) {
    io.printf("attachment: %s\n", $name);
}
def c as pdftools.Check init pdftools.check($p, $input);
io.printf("check: %t\n", $c.ok);
for (def line in $c.errors) {
    io.printf("  error: %s\n", $line);
}
for (def line in $c.warnings) {
    io.printf("  warning: %s\n", $line);
}
