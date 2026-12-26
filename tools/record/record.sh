#!/bin/sh
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
#
# Record what the real qpdf, pdftotext and pdftoppm print, for the fixtures
# in src/topics/fixtures/records_test.j: run inside a gate image
# (tools/gate) with the static jennifer and the deck mounted and a writable
# directory at /out, then tools/record/gen.sh.
#
#   docker run --rm -v "$PWD/out:/out" -v "$PWD:/deck:ro" \
#       -v /usr/bin/jennifer:/usr/local/bin/jennifer:ro \
#       -v /usr/share/jennifer/modules:/usr/share/jennifer/modules:ro \
#       jennifer-deck-pdftools:trixie sh /deck/tools/record/record.sh
#
# qpdf 10 (bullseye) has no JSON v2: only its version and the poppler
# recordings are used from there.
set -u
out=/out
cd "$(mktemp -d)"
jennifer run /deck/tools/record/samples.j "$out"
cp "$out/sample.pdf" sample.pdf

# rec NAME PROGRAM ARGS... : stdout, stderr and the exit code of one call
rec() {
    name="$1"
    shift
    "$@" >"$out/$name.stdout" 2>"$out/$name.stderr"
    echo $? >"$out/$name.exit"
}
rec qpdf-version qpdf --version
rec pdftotext-version pdftotext -v
rec pdftoppm-version pdftoppm -v

printf 'user pw\n' >user.pw
printf 'owner pw\n' >owner.pw
printf '%s\n' --encrypt 'user pw' 'owner pw' 256 -- >aes256.args
qpdf sample.pdf @aes256.args aes256.pdf
printf '%s\n' --encrypt '' 'owner pw' 128 --use-aes=y --print=low --modify=none --extract=n -- >aes128.args
qpdf sample.pdf @aes128.args aes128.pdf
qpdf sample.pdf --rotate=+90:1 --rotate=180:3 rotated.pdf
qpdf --linearize sample.pdf linear.pdf
printf 'hello' >note.txt
qpdf sample.pdf --add-attachment note.txt -- attached.pdf
sed 's/startxref/startxreF/' sample.pdf >damaged.pdf
head -c 1700 sample.pdf >truncated.pdf

keys='--json-key=pages --json-key=encrypt --json-key=outlines --json-key=attachments --json-key=qpdf'
# shellcheck disable=SC2086
{
    rec info-sample qpdf --json=2 $keys sample.pdf
    rec info-rotated qpdf --json=2 $keys rotated.pdf
    rec info-aes256 qpdf --password-file=user.pw --json=2 $keys aes256.pdf
    rec info-aes128 qpdf --password-file=owner.pw --json=2 $keys aes128.pdf
    rec info-linear qpdf --json=2 $keys linear.pdf
    rec info-attached qpdf --json=2 $keys attached.pdf
    rec info-damaged qpdf --json=2 $keys damaged.pdf
    rec info-nopassword qpdf --json=2 $keys aes256.pdf
}
rec check-sample qpdf --check sample.pdf
rec check-linear qpdf --check linear.pdf
rec check-aes256 qpdf --password-file=owner.pw --check aes256.pdf
rec check-damaged qpdf --check damaged.pdf
rec check-truncated qpdf --check truncated.pdf
rec range qpdf --empty --pages sample.pdf 1-9 -- range.pdf
rec rotate45 qpdf sample.pdf --rotate=+45 rotate45.pdf
rec text pdftotext -enc UTF-8 sample.pdf "$out/text.txt"
rec text-layout pdftotext -enc UTF-8 -layout -f 2 -l 3 sample.pdf "$out/text-layout.txt"
rec text-password pdftotext -enc UTF-8 aes256.pdf "$out/text-password.txt"
rec text-range pdftotext -enc UTF-8 -f 5 -l 9 sample.pdf "$out/text-range.txt"
mkdir render
rec render pdftoppm -png -r 20 -f 1 -l 1 sample.pdf render/page
cp render/page-1.png "$out/render.png"
rec render-range pdftoppm -png -r 20 -f 7 -l 9 sample.pdf render/none
ls -l "$out"
