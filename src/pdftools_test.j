# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

/**
 * White-box tests: jennifer test src/pdftools_test.j (from the deck root)
 *
 * No test needs qpdf or poppler. A fake (POSIX sh, written out as `qpdf`,
 * `pdftotext` and `pdftoppm`) logs each argument list and every password
 * or argument file it is handed, and replays output recorded from the real
 * programs (qpdf 12.2.0, 11.3.0 and 10.1.0, poppler 25.03.0, 22.12.0 and
 * 20.09.0 in the gate images). The fake and the recordings live in
 * `topics/fixtures/`, inside src/, because jvc runs the overlays from a
 * copy of src/ alone. The topic overlays are fragments spliced in here,
 * not standalone suites.
 */
use binary;
use io;
use task;
use testing;

include "topics/core_test.j";
include "topics/inputs_test.j";
include "topics/info_test.j";
include "topics/qpdf_test.j";
include "topics/poppler_test.j";
