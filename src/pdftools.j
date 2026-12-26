# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0
# pragma-jennifer-capability: exec

/**
 * Reading and changing existing PDFs through qpdf, and optionally poppler:
 * what a PDF holds (`info`, from `qpdf --json=2`), its structural check,
 * page selection, merge, split, rotation, AES encryption and decryption,
 * linearization; with poppler installed, the text (`pdftotext`) and the
 * pages as PNG images (`pdftoppm`).
 *
 * Every call runs the programs on this machine with one deadline and one
 * cap on everything they write; at either, the process group gets SIGTERM,
 * then SIGKILL. Inputs are files, or bytes written to a private scratch
 * directory (mode 0700) that is removed after the call. Passwords never
 * reach a command line: qpdf reads them from a 0600 file in that directory
 * (`--password-file`, or an `@file` argument file for `encrypt` and
 * `merge`). `detect` reads the qpdf version (11.0.0 up to, not including,
 * 13.0.0) and, when installed, the poppler version (20.09.0 or newer).
 *
 * | topic | covers |
 * | --- | --- |
 * | `core` | `Pdftools`, `qpdfVersion`, `popplerVersion`, `detect`, `PdftoolsError` |
 * | `inputs` | `Input`, `inputFile`, `inputBytes`, `InputOptions`, `Target`, `Result` |
 * | `info` | `Info`, `Page`, `Security`, `Permissions`, `Outline`, `info`, `Check`, `check` |
 * | `qpdf` | `select`, `merge`, `Part`, `split`, `splitRanges`, `rotate`, `setRotation`, `encrypt`, `Encryption`, `encryption`, `decrypt`, `linearize` |
 * | `poppler` | `text`, `textPages`, `TextOptions`, `render`, `renderFiles`, `RenderOptions` |
 *
 * @module pdftools
 * @see https://qpdf.readthedocs.io/en/stable/cli.html
 * @see https://qpdf.readthedocs.io/en/stable/json.html
 * @example
 *   def p as pdftools.Pdftools init pdftools.detect();
 *   def i as pdftools.Info init pdftools.info($p, pdftools.inputFile("in.pdf"));
 *   io.printf("%d pages\n", len($i.pages));
 *   pdftools.rotate($p, pdftools.inputFile("in.pdf"), 90, "1", pdftools.Target{path: "out.pdf"});
 */
use binary;
use convert;
use encoding;
use fs;
use json;
use lists;
use maps;
use math;
use os;
use path;
use regex;
use strings;
use time;

include "topics/core.j";
include "topics/inputs.j";
include "topics/info.j";
include "topics/qpdf.j";
include "topics/poppler.j";
