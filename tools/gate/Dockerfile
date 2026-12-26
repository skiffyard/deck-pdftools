# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
#
# qpdf and poppler-utils for tools/check-extra.sh. BASE debian:trixie-slim
# gives qpdf 12 and poppler 25, debian:bookworm-slim qpdf 11 and poppler 22,
# debian:bullseye-slim qpdf 10 (refused by the deck) and poppler 20.
ARG BASE=debian:trixie-slim
FROM ${BASE}
# bullseye left the mirrors for archive.debian.org when its LTS ended
RUN if grep -q bullseye /etc/os-release; then \
      echo 'deb http://archive.debian.org/debian bullseye main' > /etc/apt/sources.list; fi
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      qpdf poppler-utils >/dev/null \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -m -s /bin/sh ada
USER ada
WORKDIR /home/ada
