# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# pdftools - poppler: the text of a PDF (pdftotext) and its pages as PNG
# images (pdftoppm), both optional. Spliced into pdftools.j via include.

/** The resolution `render` uses by default, in dots per inch. */
export def const DEFAULT_DPI as int init 150;

/** The lowest resolution `render` takes. */
export def const MIN_DPI as int init 36;

/** The highest resolution `render` takes: an A4 page is then 9921 x 14031 pixels. */
export def const MAX_DPI as int init 1200;

/**
 * The most pixels `render` draws for a page, counted as the widest by the tallest of the pages
 * asked for: an A4 page at `MAX_DPI` is 139 million.
 */
export def const MAX_PIXELS as int init 200000000;

# what pdftoppm names a page: `page-3.png`, `page-03.png`
def const PNG_NAME as string init '^page-([0-9]+)\.png$';

# the first bytes of every PNG file, in hex
def const PNG_SIGNATURE as string init "89504e470d0a1a0a";

# the signature and the IHDR chunk up to the width and height
def const PNG_HEAD as int init 24;

/**
 * How `text` extracts; `TextOptions{}` is reading order, every page.
 *
 * @field layout {bool} keep the physical layout (`-layout`): columns and indentation as on the
 *   page, instead of reading order
 * @field first {int} the first page, from 1; 0 for the first
 * @field last {int} the last page; 0 for the last
 */
export def struct TextOptions {
    layout as bool init false,
    first as int init 0,
    last as int init 0
};

/**
 * How `render` draws; `RenderOptions{}` is colour at `DEFAULT_DPI`, every
 * page.
 *
 * @field dpi {int} the resolution, `MIN_DPI` to `MAX_DPI`; `DEFAULT_DPI` by default
 * @field first {int} the first page, from 1; 0 for the first
 * @field last {int} the last page; 0 for the last
 * @field gray {bool} grayscale instead of colour
 */
export def struct RenderOptions {
    dpi as int init DEFAULT_DPI,
    first as int init 0,
    last as int init 0,
    gray as bool init false
};

/**
 * One rendered page.
 *
 * @field page {int} its number, from 1
 * @field png {bytes} the PNG image
 */
export def struct Rendered {
    page as int,
    png as bytes
};

/**
 * Refuse a page span that is not one.
 *
 * @param first {int} the first page, 0 for the first
 * @param last {int} the last page, 0 for the last
 * @throws {PdftoolsError} kind "pdftools" (reason "input") if it is refused
 */
func checkSpan(first as int, last as int) {
    if ($first < 0 or $last < 0) {
        fail("input", "a page number is 1 or more, or 0 for the first or last page");
    }
    if ($first != 0 and $last != 0 and $last < $first) {
        fail(
            "input",
            "the last page " + convert.toString($last) + " comes before the first " +
                convert.toString($first));
    }
}

/**
 * The words for a page span: `-f N`, `-l M`, each only when set.
 *
 * @param first {int} the first page
 * @param last {int} the last page
 * @return {list of string} the words
 */
func spanArgs(first as int, last as int) {
    def out as list of string init [];
    if ($first != 0) {
        $out = lists.concat($out, ["-f", convert.toString($first)]);
    }
    if ($last != 0) {
        $out = lists.concat($out, ["-l", convert.toString($last)]);
    }
    return $out;
}

/**
 * The file poppler reads. Poppler takes passwords only on its command
 * line, so an input with a password is decrypted by qpdf first (the
 * password through `--password-file`) into the scratch directory, and
 * poppler reads that copy.
 *
 * @param p {Pdftools} the settings
 * @param j {Job} the call
 * @param input {Input} the input, checked
 * @return {string} the file
 * @throws {PdftoolsError} kind "pdftools", as `decrypt`
 * @throws {Error} kind "timeout" and "limit"
 */
func popplerInput(p as Pdftools, j as Job, input as Input) {
    if ($input.password == "") {
        return staged($j, $input);
    }
    def ready as Pdftools init withQpdf($p, $j.started);
    def plain as string init $j.dir + "/out/plain-" + convert.toString(runsIn($j.dir + "/out")) +
        ".pdf";
    qpdfOn($ready, $j, opened($j, $input), ["--decrypt"], [], [$input.password], $plain);
    if (not fs.isFile($plain)) {
        malformed("qpdf", "--decrypt wrote no file");
    }
    return $plain;
}

/**
 * Throw the error of a poppler run that failed: reason `"password"` for a
 * line `Incorrect password`, `"pages"` for a line starting with `Wrong page
 * range given`, else `"exit"`.
 *
 * @param label {string} the program
 * @param r {Ran} what the run left
 * @throws {PdftoolsError} kind "pdftools", always
 */
func popplerFailed(label as string, r as Ran) {
    def reason as string init "exit";
    for (def line in lines($r.stderr)) {
        def said as string init strings.trimPrefix($line, "Command Line Error: ");
        if ($said == "Incorrect password") {
            $reason = "password";
        } elseif (strings.startsWith($said, "Wrong page range given: ")) {
            $reason = "pages";
        }
    }
    def head as string init $label + " exit " + convert.toString($r.exitCode);
    def why as string init lastLine($r.stderr);
    if ($why != "") {
        $head = $head + ": " + cleaned($why, 300);
    }
    failWith($reason, $label, $head, $r.exitCode, $r.stderr);
}

/**
 * The text of a PDF, by `pdftotext -enc UTF-8`. Every page ends with a
 * form feed (`\f`); `textPages` splits there.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input; with a password, qpdf decrypts a copy for pdftotext
 * @param o? {TextOptions} the options; left out, reading order and every page
 * @return {string} the text
 * @throws {PdftoolsError} kind "pdftools": "input", "start" when pdftotext is missing or turned
 *   off, "password", "pages" for pages the input does not have, "exit", "data" for output that
 *   is not UTF-8, "version"
 * @throws {Error} kind "timeout" at the deadline, kind "limit" past the cap
 * @example
 *   io.printf("%s", pdftools.text($p, pdftools.inputFile("in.pdf")));
 */
export func text(p as Pdftools, input as Input, o? as TextOptions) as string {
    def started as time.Time init time.now();
    checkInput($input);
    checkSpan($o.first, $o.last);
    def ready as Pdftools init withPoppler($p, $started, "pdftotext");
    def j as Job init job($started);
    defer fs.removeAll($j.dir);
    def source as string init popplerInput($ready, $j, $input);
    def output as string init $j.dir + "/out/text.txt";
    def args as list of string init ["-enc", "UTF-8"];
    if ($o.layout) {
        $args[] = "-layout";
    }
    $args = lists.concat($args, spanArgs($o.first, $o.last));
    $args = lists.concat($args, [$source, $output]);
    def r as Ran init execute($ready, $j, "pdftotext", $ready.pdftotext, $args);
    if ($r.exitCode != 0) {
        popplerFailed("pdftotext", $r);
    }
    if (not fs.isFile($output)) {
        malformed("pdftotext", "no text file was written");
    }
    return utf8(fs.readBytes($output), "pdftotext", "text");
}

/**
 * The text of a PDF, one string per page.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input
 * @param o? {TextOptions} the options; left out, reading order and every page
 * @return {list of string} each page's text, without the form feed
 * @throws {PdftoolsError} kind "pdftools", as `text`; "data" for text that does not end with a
 *   form feed
 * @throws {Error} kind "timeout" and "limit", as `text`
 * @example
 *   def pages as list of string init pdftools.textPages($p, $input);
 */
export func textPages(p as Pdftools, input as Input, o? as TextOptions) as list of string {
    def all as string init text($p, $input, $o);
    if ($all == "") {
        return [];
    }
    if (not strings.endsWith($all, "\u000c")) {
        malformed("pdftotext", "the text does not end with a form feed");
    }
    def parts as list of string init strings.split($all, "\u000c");
    return $parts[..len($parts) - 1];
}

/**
 * Refuse render options that are not in range.
 *
 * @param o {RenderOptions} the options
 * @throws {PdftoolsError} kind "pdftools" (reason "input") if they are refused
 */
func checkRender(o as RenderOptions) {
    if ($o.dpi < MIN_DPI or $o.dpi > MAX_DPI) {
        fail(
            "input",
            "the resolution is " + convert.toString(MIN_DPI) + " to " + convert.toString(MAX_DPI) +
                " dpi, got " + convert.toString($o.dpi));
    }
    checkSpan($o.first, $o.last);
}

/**
 * The media box and rotation of the pages asked for. qpdf copies them into
 * an empty document first: each page then carries the box it inherits from
 * the page tree, as poppler reads it, and the JSON holds only what these
 * pages use.
 *
 * @param p {Pdftools} the settings, with the qpdf version
 * @param j {Job} the call
 * @param file {string} the PDF, opening without a password
 * @param first {int} the first page, 0 for the first
 * @param last {int} the last page, 0 for the last; one past the end stands for the end
 * @return {list of Page} the pages, `number` counted in the input
 * @throws {PdftoolsError} kind "pdftools": "password", "pages" for a first page past the end,
 *   "exit", "data" for a page without a media box or output that is not qpdf's
 * @throws {Error} kind "timeout" and "limit", as `execute`
 */
func pageBoxes(p as Pdftools, j as Job, file as string, first as int, last as int) {
    def from as int init math.max($first, 1);
    def end as string init "z";
    if ($last != 0) {
        def counted as Ran init execute($p, $j, "qpdf", $p.qpdf, ["--show-npages", $file]);
        qpdfDone($counted);
        def count as string init strings.trim(utf8($counted.stdout, "qpdf", "page count"));
        if (not regex.matches('^[0-9]{1,9}$', $count)) {
            malformed("qpdf", "--show-npages printed " + shown($count) + ", not a number");
        }
        $end = convert.toString(math.min($last, convert.toInt($count)));
    }
    def r as Ran init execute(
        $p,
        $j,
        "qpdf",
        $p.qpdf,
        [
            "--json=" + convert.toString(JSON_VERSION),
            "--json-key=pages",
            "--json-key=qpdf",
            "--empty",
            "--pages",
            $file,
            convert.toString($from) + "-" + $end,
            "--"
        ]);
    qpdfDone($r);
    def v as json.Value init jsonOf(utf8($r.stdout, "qpdf", "JSON output"));
    def out as list of Page init [];
    for (def i in 0..json.length($v, "/pages")) {
        def page as Page init pageOf($v, $i);
        $page.number = $from + $i;
        $out[] = $page;
    }
    return $out;
}

/**
 * The size of a page's image.
 *
 * @field page {int} the page, from 1
 * @field width {float} its pixels across, before pdftoppm rounds up
 * @field height {float} its pixels down, before pdftoppm rounds up
 */
def struct Raster {
    page as int,
    width as float,
    height as float
};

/**
 * The image sizes of pages at a resolution: the media box (72 points to
 * the inch), turned with the page.
 *
 * @param pages {list of Page} the pages
 * @param dpi {int} the resolution
 * @return {list of Raster} their sizes
 */
func rasters(pages as list of Page, dpi as int) {
    def perInch as float init convert.toFloat($dpi);
    def out as list of Raster init [];
    for (def page in $pages) {
        def across as float init $page.width;
        def down as float init $page.height;
        if ($page.rotation % 180 != 0) {
            $across = $page.height;
            $down = $page.width;
        }
        $out[] = Raster{
            page: $page.number,
            width: $across * $perInch / 72.0,
            height: $down * $perInch / 72.0
        };
    }
    return $out;
}

/**
 * The size that holds the image of every page: the widest by the tallest.
 *
 * @param sizes {list of Raster} the image sizes
 * @param dpi {int} the resolution, for the message
 * @return {Raster} the size, `page` 0
 * @throws {Error} kind "limit" if it is more than `MAX_PIXELS`
 */
func boundOf(sizes as list of Raster, dpi as int) {
    def width as float init 0.0;
    def height as float init 0.0;
    for (def s in $sizes) {
        $width = math.max($width, $s.width);
        $height = math.max($height, $s.height);
    }
    if ($width > MAX_PIXELS or $height > MAX_PIXELS or $width * $height > MAX_PIXELS) {
        throw Error{
            kind: "limit",
            message: "pdftools: the widest by the tallest page is " + pixels($width, $height) +
                " pixels at " + convert.toString($dpi) + " dpi, more than " +
                convert.toString(MAX_PIXELS)
        };
    }
    return Raster{page: 0, width: $width, height: $height};
}

/**
 * An image size for a message.
 *
 * @param width {float} the pixels across
 * @param height {float} the pixels down
 * @return {string} `W x H`
 */
func pixels(width as float, height as float) {
    def out as list of string init [];
    for (def side in [$width, $height]) {
        if ($side > 1.0e9) {
            $out[] = "over 1000000000";
        } else {
            $out[] = convert.toString(math.ceil($side));
        }
    }
    return strings.join($out, " x ");
}

/**
 * The pages pdftoppm wrote, in page order, each checked to be a PNG
 *
 * of the page's size (pdftoppm out of memory exits 0 and leaves a PNG of one
 * pixel).
 *
 * @param dir {string} the directory
 * @param sizes {list of Raster} the image sizes expected
 * @return {list of Rendered} the pages
 * @throws {PdftoolsError} kind "pdftools" (reason "data") for none, a file that is not a PNG, or
 *   one of another size
 */
func renderedIn(dir as string, sizes as list of Raster) {
    def expected as map of int to Raster init {};
    for (def s in $sizes) {
        $expected[$s.page] = $s;
    }
    def found as map of int to bytes init {};
    for (def name in fs.list($dir)) {
        def m as regex.Match init regex.find(PNG_NAME, $name);
        if ($m.start == -1) {
            continue;
        }
        def png as bytes init fs.readBytes($dir + "/" + $name);
        if (len($png) < PNG_HEAD or
            not binary.startsWith($png, encoding.fromText("hex", PNG_SIGNATURE))) {
            malformed("pdftoppm", $name + " is not a PNG");
        }
        def page as int init convert.toInt($m.groups[0]);
        if (not maps.has($expected, $page)) {
            malformed("pdftoppm", $name + " is not a page of the document");
        }
        def width as float init convert.toFloat(binary.readUint("be", $png, 16, 4));
        def height as float init convert.toFloat(binary.readUint("be", $png, 20, 4));
        def size as Raster init $expected[$page];
        if (math.abs($width - $size.width) > 1.5 or math.abs($height - $size.height) > 1.5) {
            malformed(
                "pdftoppm",
                $name + " is " + pixels($width, $height) + " pixels, not " +
                    pixels($size.width, $size.height));
        }
        $found[$page] = $png;
    }
    if (len($found) == 0) {
        malformed("pdftoppm", "no page was written");
    }
    def out as list of Rendered init [];
    for (def page in lists.sort(maps.keys($found))) {
        $out[] = Rendered{page: $page, png: $found[$page]};
    }
    return $out;
}

/**
 * Pages of a PDF as PNG images, by `pdftoppm -png`. qpdf reads the page
 * sizes first, so that a page too large to draw is refused.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input; with a password, qpdf decrypts a copy for pdftoppm
 * @param o? {RenderOptions} the resolution, the pages and the colour; left out, colour at
 *   `DEFAULT_DPI`, every page
 * @return {list of Rendered} the pages, in order
 * @throws {PdftoolsError} kind "pdftools": as `text`, with pdftoppm and qpdf; "data" for files
 *   that are not PNG images of the page's size, or a page without a media box
 * @throws {Error} kind "timeout" at the deadline, kind "limit" for pages of more than
 *   `MAX_PIXELS` at the resolution (before pdftoppm runs), and once the pages written so far pass
 *   the cap (pdftoppm is stopped then)
 * @example
 *   def o as pdftools.RenderOptions init pdftools.RenderOptions{first: 1, last: 1};
 *   fs.writeBytes("cover.png", pdftools.render($p, $input, $o)[0].png);
 */
export func render(p as Pdftools, input as Input, o? as RenderOptions) as list of Rendered {
    def started as time.Time init time.now();
    checkInput($input);
    checkRender($o);
    def ready as Pdftools init withQpdf(withPoppler($p, $started, "pdftoppm"), $started);
    def j as Job init job($started);
    defer fs.removeAll($j.dir);
    def source as string init popplerInput($ready, $j, $input);
    def sizes as list of Raster init rasters(
        pageBoxes($ready, $j, $source, $o.first, $o.last),
        $o.dpi);
    def bound as Raster init boundOf($sizes, $o.dpi);
    fs.mkdir($j.dir + "/out/pages");
    def args as list of string init ["-png", "-r", convert.toString($o.dpi)];
    # pdftoppm finds the page sizes itself; this holds it to the bound, and a
    # page cut by it is larger than its raster, which `renderedIn` refuses
    $args = lists.concat(
        $args,
        [
            "-W",
            convert.toString(math.ceil($bound.width) + 2),
            "-H",
            convert.toString(math.ceil($bound.height) + 2)
        ]);
    if ($o.gray) {
        $args[] = "-gray";
    }
    $args = lists.concat($args, spanArgs($o.first, $o.last));
    $args = lists.concat($args, [$source, $j.dir + "/out/pages/page"]);
    def r as Ran init execute($ready, $j, "pdftoppm", $ready.pdftoppm, $args);
    if ($r.exitCode != 0) {
        popplerFailed("pdftoppm", $r);
    }
    return renderedIn($j.dir + "/out/pages", $sizes);
}

/**
 * Pages of a PDF as PNG files `page-<n>.png` in a directory; files of
 * those names are replaced.
 *
 * @param p {Pdftools} the settings
 * @param input {Input} the input
 * @param dir {string} the directory, which must exist
 * @param o? {RenderOptions} the options; left out, as `render`
 * @return {list of string} the files written, in page order
 * @throws {PdftoolsError} kind "pdftools", as `render`; "input" for a directory that is not one,
 *   "output" for a file that cannot be written
 * @throws {Error} kind "timeout" and "limit", as `render`
 * @example
 *   def files as list of string init pdftools.renderFiles($p, $input, "out");
 */
export func renderFiles(
    p as Pdftools,
    input as Input,
    dir as string,
    o? as RenderOptions) as list of string {
    if (regex.matches(CONTROL, $dir) or not fs.isDir($dir)) {
        fail("input", "the directory " + shown($dir) + " is not one");
    }
    def out as list of string init [];
    for (def page in render($p, $input, $o)) {
        def file as string init path.join($dir, "page-" + convert.toString($page.page) + ".png");
        try {
            fs.writeBytes($file, $page.png);
        } catch (e) {
            if ($e.kind == "cancelled") {
                throw $e;
            }
            fail("output", "cannot write " + shown($file) + ": " + cleaned($e.message, 200));
        }
        $out[] = $file;
    }
    return $out;
}
