# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - the test fake, kept in src/ because jvc runs the overlays from
# a copy of src/ alone: one stand-in (POSIX sh) written out by `fakeDir` as
# `qpdf`, `pdftotext` and `pdftoppm`.

/**
 * The stand-in for qpdf, pdftotext and pdftoppm; it acts as the program it
 * is called as. It appends its name and arguments, one per line and then a
 * `----` line, to `$FAKE_PDFTOOLS_DIR/argv.log`: what `ps` would show. For
 * a `--password-file=F` or `@F` argument it appends F's content and a
 * `----` line to `secrets.log` and F's mode to `secrets.mode`; the mode of
 * its working directory goes to `cwd.mode`.
 *
 * The key is `<name>.version` for `--version` or `-v`, `<name>.json` for
 * `--json=...`, `<name>.check` for `--check`, `<name>.decrypt` for
 * `--decrypt`, `<name>.npages` for `--show-npages`, else `<name>.run`. For
 * key K it sleeps `K.sleep` seconds when that file exists (with a child `sleep` whose pid goes to
 * `child.pid`). With `K.stubborn` it starts a child `sleep 30` that ignores
 * SIGTERM, its pid in `child.pid`, and waits for it when the file says
 * `wait`, or goes on and leaves it running when it says `exit`. It
 * copies every file in the directory `K.files` next to its
 * last argument, or the file `K.result` to its last argument; with `K.big`
 * writes that many bytes to its last argument and waits; then prints
 * `K.out` and `K.err` and exits with `K.exit` (0 without one).
 */
def const FAKE_PROGRAM as string init '#!/bin/sh
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# A stand-in for qpdf, pdftotext and pdftoppm in the tests of @skiffyard/pdftools.
dir="${FAKE_PDFTOOLS_DIR:?FAKE_PDFTOOLS_DIR is not set}"
name="$(basename "$0")"
{ printf "%s\n" "$name"; for a in "$@"; do printf "%s\n" "$a"; done; printf -- "----\n"; } >>"$dir/argv.log"
stat -c %a "$PWD" >"$dir/cwd.mode"
key="$name.run"
for a in "$@"; do
    case "$a" in
        --version|-v) key="$name.version" ;;
        --json=*) key="$name.json" ;;
        --check) key="$name.check" ;;
        --decrypt) key="$name.decrypt" ;;
        --show-npages) key="$name.npages" ;;
    esac
    secret=""
    case "$a" in
        --password-file=*) secret="${a#--password-file=}" ;;
        @*) secret="${a#@}" ;;
    esac
    if [ -n "$secret" ]; then
        { cat "$secret"; printf -- "----\n"; } >>"$dir/secrets.log"
        stat -c %a "$secret" >>"$dir/secrets.mode"
    fi
done
eval "last=\"\${$#}\""
if [ -e "$dir/$key.sleep" ]; then
    sleep "$(cat "$dir/$key.sleep")" &
    echo $! >"$dir/child.pid"
    wait
fi
if [ -e "$dir/$key.stubborn" ]; then
    ( trap "" TERM; exec sleep 30 ) &
    echo $! >"$dir/child.pid"
    if [ "$(cat "$dir/$key.stubborn")" = wait ]; then wait; fi
fi
if [ -d "$dir/$key.files" ]; then
    cp "$dir/$key.files/"* "$(dirname "$last")/"
elif [ -e "$dir/$key.result" ]; then
    cp "$dir/$key.result" "$last"
fi
if [ -e "$dir/$key.big" ]; then
    head -c "$(cat "$dir/$key.big")" /dev/zero >"$last"
    sleep 5
fi
if [ -e "$dir/$key.out" ]; then cat "$dir/$key.out"; fi
if [ -e "$dir/$key.err" ]; then cat "$dir/$key.err" >&2; fi
if [ -e "$dir/$key.exit" ]; then exit "$(cat "$dir/$key.exit")"; fi
exit 0
';
