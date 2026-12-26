#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
#
# The deck's own check: run the deck against the real qpdf and poppler
# (tools/pdftools-gate.j) in throwaway containers built from tools/gate:
#
#   debian:trixie-slim    qpdf 12.2, poppler 25.03
#   debian:bookworm-slim  qpdf 11.3, poppler 22.12
#   debian:bullseye-slim  qpdf 10.1 (refused), poppler 20.09 (archive.debian.org)
#
# The local interpreter ($JENNIFER, default `jennifer`) and its module
# directory are mounted into the container, so the interpreter must be
# statically linked; tools/record/samples.j makes the test PDFs inside with
# the core pdf module.
#
# Optional: it runs only with PDFTOOLS_GATE=1 and a working Docker, and
# skips otherwise, so CI passes without it.
#
# Usage: PDFTOOLS_GATE=1 tools/check-extra.sh
set -euo pipefail
cd "$(dirname "$0")/.."

JENNIFER="${JENNIFER:-jennifer}"

if [[ "${PDFTOOLS_GATE:-}" != 1 ]]; then
    echo "pdftools gate: skipped (set PDFTOOLS_GATE=1 to run it against qpdf and poppler containers)"
    exit 0
fi
if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    echo "pdftools gate: skipped (no working docker)"
    exit 0
fi
binary="$(command -v "$JENNIFER")"
modules="${JENNIFER_SYSMODDIR:-$("$JENNIFER" version -v | sed -n 's/^system module dir: \([^ ]*\).*/\1/p' | head -1)}"
[[ -d "$modules" ]] || modules=/usr/share/jennifer/modules
echo "pdftools gate: $("$JENNIFER" version), modules $modules"

for spec in trixie:12:25 bookworm:11:22 bullseye:10:20; do
    IFS=: read -r base qpdf poppler <<<"$spec"
    docker build -q --build-arg BASE="debian:${base}-slim" -t "jennifer-deck-pdftools:${base}" \
        tools/gate >/dev/null
    echo "--- debian ${base}: $(docker run --rm "jennifer-deck-pdftools:${base}" qpdf --version \
        | head -1), $(docker run --rm "jennifer-deck-pdftools:${base}" pdftotext -v 2>&1 | head -1)"
    docker run --rm --network none -v "$PWD:/deck:ro" -v "$binary:/usr/local/bin/jennifer:ro" \
        -v "$modules:/usr/share/jennifer/modules:ro" \
        "jennifer-deck-pdftools:${base}" jennifer run /deck/tools/pdftools-gate.j "$qpdf" "$poppler"
done
echo "pdftools gate: passed"
