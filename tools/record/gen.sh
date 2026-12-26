#!/bin/sh
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
#
# Turn the recordings of record.sh (one directory per gate image) into
# src/topics/fixtures/records_test.j: each file as base64 in 76-character
# chunks, so the constants hold the exact bytes the programs wrote. qpdf
# 11.3 and 12.2 write the same JSON shapes, so most recordings come from
# trixie; bookworm adds what differs, bullseye its versions.
#
# Usage: tools/record/gen.sh <trixie> <bookworm> <bullseye> > src/topics/fixtures/records_test.j
#        jennifer fmt -w src/topics/fixtures/records_test.j
set -eu
[ $# -eq 3 ] || { echo "usage: $0 <trixie> <bookworm> <bullseye>" >&2; exit 2; }
t="$1"
b="$2"
o="$3"

# emit NAME FILE DESCRIPTION
emit() {
    printf '\n/** %s */\n' "$3"
    printf 'def const %s as list of string init [\n' "$1"
    base64 -w 76 "$2" | sed -e 's/^/    "/' -e 's/$/",/' | sed '$ s/,$//'
    if [ ! -s "$2" ]; then printf '    ""\n'; fi
    printf '];\n'
}

cat <<'HEAD'
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - output recorded from the real qpdf and poppler in the gate
# images (tools/gate: Debian trixie qpdf 12.2.0 / poppler 25.03.0, bookworm
# 11.3.0 / 22.12.0, bullseye 10.1.0 / 20.09.0) by tools/record/record.sh,
# written out by tools/record/gen.sh. Each constant is a file's bytes in
# base64 chunks; `record(name)` decodes one. The input was sample.pdf from
# tools/record/samples.j (the core pdf module): three pages, US Letter, A4
# and US Letter, one line of text and one bookmark each.
HEAD
emit SAMPLE_PDF "$t/sample.pdf" "The sample PDF (three pages, 1924 bytes)."
emit ONE_PDF "$t/one.pdf" "A one-page PDF (A5)."
for v in Q12:"$t" Q11:"$b" Q10:"$o"; do
    emit "QPDF_VERSION_${v%%:*}" "${v#*:}/qpdf-version.stdout" "\`qpdf --version\`, standard output."
done
for v in P25:"$t" P22:"$b" P20:"$o"; do
    emit "PDFTOTEXT_VERSION_${v%%:*}" "${v#*:}/pdftotext-version.stderr" "\`pdftotext -v\`, error output."
    emit "PDFTOPPM_VERSION_${v%%:*}" "${v#*:}/pdftoppm-version.stderr" "\`pdftoppm -v\`, error output."
done
emit INFO_SAMPLE "$t/info-sample.stdout" "\`qpdf --json=2\` of sample.pdf, 12.2.0."
emit INFO_SAMPLE_Q11 "$b/info-sample.stdout" "\`qpdf --json=2\` of sample.pdf, 11.3.0."
emit INFO_ROTATED "$t/info-rotated.stdout" "The JSON after \`--rotate=+90:1 --rotate=180:3\`."
emit INFO_AES256 "$t/info-aes256.stdout" "The JSON of an AES-256 file opened with the user password."
emit INFO_AES128 "$t/info-aes128.stdout" "The JSON of an AES-128 file (print low, no modify, no extract) opened with the owner password."
emit INFO_LINEAR "$t/info-linear.stdout" "The JSON of a linearized file."
emit INFO_ATTACHED "$t/info-attached.stdout" "The JSON of a file with one attachment, note.txt."
emit INFO_DAMAGED "$t/info-damaged.stdout" "The JSON of a file without startxref (exit 3)."
emit INFO_DAMAGED_ERR "$t/info-damaged.stderr" "Its error output."
emit PASSWORD_ERR "$t/info-nopassword.stderr" "Error output of an encrypted file without its password (exit 2), 12.2.0."
emit PASSWORD_ERR_Q11 "$b/info-nopassword.stderr" "The same, 11.3.0."
emit CHECK_SAMPLE "$t/check-sample.stdout" "\`qpdf --check\` of sample.pdf (exit 0)."
emit CHECK_LINEAR "$t/check-linear.stdout" "\`qpdf --check\` of a linearized file."
emit CHECK_AES256 "$t/check-aes256.stdout" "\`qpdf --check\` of the AES-256 file with the owner password."
emit CHECK_DAMAGED "$t/check-damaged.stdout" "\`qpdf --check\` of a file without startxref (exit 3)."
emit CHECK_DAMAGED_ERR "$t/check-damaged.stderr" "Its error output."
emit CHECK_TRUNCATED "$t/check-truncated.stdout" "\`qpdf --check\` of a truncated file, 12.2.0 (exit 3)."
emit CHECK_TRUNCATED_ERR "$t/check-truncated.stderr" "Its error output."
emit CHECK_TRUNCATED_Q11 "$b/check-truncated.stdout" "The same, 11.3.0 (exit 2)."
emit CHECK_TRUNCATED_ERR_Q11 "$b/check-truncated.stderr" "Its error output."
emit RANGE_ERR "$t/range.stderr" "Error output of \`--pages sample.pdf 1-9\` (exit 2), 12.2.0."
emit RANGE_ERR_Q11 "$b/range.stderr" "The same, 11.3.0."
emit TEXT "$t/text.txt" "\`pdftotext -enc UTF-8\` of sample.pdf (the same from 20.09.0 to 25.03.0)."
emit TEXT_LAYOUT "$t/text-layout.txt" "\`pdftotext -enc UTF-8 -layout -f 2 -l 3\`."
emit TEXT_PASSWORD_ERR "$t/text-password.stderr" "Error output of pdftotext on the AES-256 file (exit 1)."
emit TEXT_RANGE_ERR "$t/text-range.stderr" "Error output of \`pdftotext -f 5 -l 9\` (exit 99)."
emit RENDER_PNG "$t/render.png" "Page 1 by \`pdftoppm -png -r 20\`."
emit RENDER_RANGE_ERR "$t/render-range.stderr" "Error output of \`pdftoppm -f 7 -l 9\` (exit 99)."
