#!/usr/bin/env python3
"""Read the shell font's REAL metrics out of the TTF, and audit the numbers the
margin layout pins against them.

WHY THIS EXISTS. `scripts/ui/margin-layout.lua` reserves a column for the
hold-frame count next to each input row. That reserve is a number, and the last
time this project guessed a font number the legend overlapped for months: the
spec could not catch it because every rectangle in the layout was derived from
the same wrong constant, so everything agreed with everything. The fix is not a
better spec, it is a SECOND, INDEPENDENT source for the number -- and for a font
the independent source is the font binary.

So this parses `head`/`hhea`/`hmtx`/`cmap` out of M+ 1p Regular and reproduces
exactly what ImGui will do with it:

    scale        = SizePixels / (hhea.ascender - hhea.descender)     [1]
    advance_px   = hmtx.advanceWidth * scale

[1] ImGui's TTF loader takes a POSITIVE ImFontConfig::SizePixels to mean
    "pixel height" and converts it with stbtt_ScaleForPixelHeight(), which is
    defined as size / (ascent - descent) in font units. (A NEGATIVE SizePixels
    would mean em-size and use unitsPerEm instead -- the shell passes +18.0f,
    see FbneoImGuiLoadJapaneseFont() calls in vid_imguioverlay.cpp:81.)
    ImFontConfig::PixelSnapH defaults to false, so advances are NOT rounded.

It also checks the compiled-in copy against the .ttf on disk, because the
embedded byte array (`mplus1p_regular_ttf.inc`) is what actually ships. If those
two ever diverge, every metric below is measured from a font the program does
not use -- which is a silent, total failure of this audit.

Stdlib only, like every other tool here.

RUN IT:

    python3 tools/font_metrics.py                 # report the metrics
    python3 tools/font_metrics.py --check         # audit the pinned Lua values

PASS looks like, for --check:

    OK  embedded .inc matches MPLUS1p-Regular.ttf (1704572 bytes)
    OK  digit_advance_px  pinned 9.891 == measured 9.891
    OK  text_line_h_px    pinned 18.000 == measured 18.000
    OK  cap_digits covers 999 ...
    font_metrics: 5 checks, 0 mismatches

A FAIL prints `MISMATCH` lines naming the pinned value, the measured value and
the file to edit, and exits 1.
"""

import argparse
import os
import re
import struct
import sys

# The shell creates its main ImGui context with this pixel size:
#   FbneoImGuiLoadJapaneseFont(18.0f)   -- vid_imguioverlay.cpp
# The margin panels are drawn in that context, so this is THEIR font size too.
SHELL_FONT_PX = 18.0


def repo_paths():
    """phobos root and the fbneo-rr checkout beside it.

    Never hardcoded across repos (phobos/CLAUDE.md): resolved by content --
    the sibling is the directory holding src/dep/fonts/fonts_imgui.cpp.
    """
    here = os.path.dirname(os.path.abspath(__file__))
    phobos = os.path.dirname(here)
    parent = os.path.dirname(phobos)
    for name in sorted(os.listdir(parent)):
        cand = os.path.join(parent, name)
        if os.path.isfile(os.path.join(cand, "src", "dep", "fonts", "fonts_imgui.cpp")):
            return phobos, cand
    return phobos, None


class TrueType:
    """Just enough of the spec to answer "how wide is this glyph at N pixels"."""

    def __init__(self, data: bytes):
        self.data = data
        if len(data) < 12:
            raise ValueError("not a font: %d bytes" % len(data))
        tag, num_tables = struct.unpack(">IH", data[0:6])
        if tag not in (0x00010000, 0x74727565):  # 1.0, 'true'
            raise ValueError("unsupported sfnt version 0x%08X" % tag)
        self.tables = {}
        for i in range(num_tables):
            off = 12 + i * 16
            name, _csum, toff, tlen = struct.unpack(">4sIII", data[off:off + 16])
            self.tables[name.decode("latin-1")] = (toff, tlen)

        head = self._table("head")
        self.units_per_em = struct.unpack(">H", head[18:20])[0]
        self.index_to_loc_format = struct.unpack(">h", head[50:52])[0]

        hhea = self._table("hhea")
        self.ascender, self.descender, self.line_gap = struct.unpack(">hhh", hhea[4:10])
        self.num_h_metrics = struct.unpack(">H", hhea[34:36])[0]

        maxp = self._table("maxp")
        self.num_glyphs = struct.unpack(">H", maxp[4:6])[0]

    def _table(self, name: str) -> bytes:
        if name not in self.tables:
            raise ValueError("font has no '%s' table" % name)
        off, ln = self.tables[name]
        return self.data[off:off + ln]

    def scale_for_pixel_height(self, px: float) -> float:
        """stbtt_ScaleForPixelHeight -- what ImGui uses for a positive SizePixels."""
        return px / float(self.ascender - self.descender)

    def advance_units(self, glyph_id: int) -> int:
        hmtx = self._table("hmtx")
        i = min(glyph_id, self.num_h_metrics - 1)
        return struct.unpack(">H", hmtx[i * 4:i * 4 + 2])[0]

    def glyph_for_char(self, ch: str) -> int:
        """cmap lookup. Handles format 4 (BMP) and format 12, which is all M+ needs."""
        cmap = self._table("cmap")
        n = struct.unpack(">H", cmap[2:4])[0]
        best = None
        for i in range(n):
            pid, eid, off = struct.unpack(">HHI", cmap[4 + i * 8:12 + i * 8])
            # Prefer a Unicode/full-repertoire subtable; fall back to Windows BMP.
            rank = {(3, 10): 0, (0, 4): 0, (0, 6): 0, (3, 1): 1, (0, 3): 1}.get((pid, eid))
            if rank is None:
                continue
            if best is None or rank < best[0]:
                best = (rank, off)
        if best is None:
            raise ValueError("no usable cmap subtable")
        return self._lookup(cmap, best[1], ord(ch))

    def _lookup(self, cmap: bytes, sub_off: int, cp: int) -> int:
        fmt = struct.unpack(">H", cmap[sub_off:sub_off + 2])[0]
        if fmt == 4:
            seg_x2 = struct.unpack(">H", cmap[sub_off + 6:sub_off + 8])[0]
            seg = seg_x2 // 2
            ends = sub_off + 14
            starts = ends + seg_x2 + 2
            deltas = starts + seg_x2
            ranges = deltas + seg_x2
            for s in range(seg):
                end = struct.unpack(">H", cmap[ends + s * 2:ends + s * 2 + 2])[0]
                if cp > end:
                    continue
                start = struct.unpack(">H", cmap[starts + s * 2:starts + s * 2 + 2])[0]
                if cp < start:
                    return 0
                delta = struct.unpack(">h", cmap[deltas + s * 2:deltas + s * 2 + 2])[0]
                ro = struct.unpack(">H", cmap[ranges + s * 2:ranges + s * 2 + 2])[0]
                if ro == 0:
                    return (cp + delta) & 0xFFFF
                gi_off = ranges + s * 2 + ro + (cp - start) * 2
                gid = struct.unpack(">H", cmap[gi_off:gi_off + 2])[0]
                return 0 if gid == 0 else (gid + delta) & 0xFFFF
            return 0
        if fmt == 12:
            ngroups = struct.unpack(">I", cmap[sub_off + 12:sub_off + 16])[0]
            for g in range(ngroups):
                o = sub_off + 16 + g * 12
                lo, hi, gid = struct.unpack(">III", cmap[o:o + 12])
                if lo <= cp <= hi:
                    return gid + (cp - lo)
            return 0
        raise ValueError("cmap format %d not handled" % fmt)

    def advance_px(self, ch: str, px: float) -> float:
        return self.advance_units(self.glyph_for_char(ch)) * self.scale_for_pixel_height(px)


def load_embedded(inc_path: str) -> bytes:
    """The compiled-in byte array, decoded back to bytes.

    `mplus1p_regular_ttf.inc` is a bare comma-separated list of C integer
    literals (it is #included INSIDE a `static const unsigned char x[] = {...}`),
    so there is nothing to strip but comments and whitespace.
    """
    with open(inc_path, "r", encoding="latin-1") as fh:
        text = fh.read()
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    out = bytearray()
    for tok in text.replace("\n", " ").split(","):
        tok = tok.strip()
        if not tok:
            continue
        out.append(int(tok, 0) & 0xFF)
    return bytes(out)


def read_pinned(lua_path: str):
    """Pull the pinned numbers back out of margin-layout.lua's METRICS table.

    Deliberately a text scrape rather than running Lua: the point is to compare
    against what a READER of that file sees, and a scrape cannot be fooled by
    the module computing the value from the same wrong constant at load time.
    """
    with open(lua_path, "r", encoding="utf-8") as fh:
        src = fh.read()
    m = re.search(r"MarginLayout\.METRICS\s*=\s*\{(.*?)\n\}", src, flags=re.S)
    if not m:
        raise ValueError("could not find MarginLayout.METRICS in %s" % lua_path)
    body = m.group(1)
    pinned = {}
    for key, val in re.findall(r"^\s*([a-z_0-9]+)\s*=\s*([0-9.]+)\s*,", body, flags=re.M):
        pinned[key] = float(val)
    return pinned


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true",
                    help="audit scripts/ui/margin-layout.lua's pinned METRICS")
    ap.add_argument("--size", type=float, default=SHELL_FONT_PX,
                    help="pixel size to report metrics at (default %g)" % SHELL_FONT_PX)
    args = ap.parse_args()

    phobos, fbneo = repo_paths()
    if not fbneo:
        print("font_metrics: no sibling checkout with src/dep/fonts/ found - "
              "nothing to measure against.", file=sys.stderr)
        return 2

    fonts = os.path.join(fbneo, "src", "dep", "fonts")
    ttf_path = os.path.join(fonts, "MPLUS1p-Regular.ttf")
    inc_path = os.path.join(fonts, "mplus1p_regular_ttf.inc")

    with open(ttf_path, "rb") as fh:
        ttf = fh.read()

    problems = 0
    checks = 0

    # --- the embedded copy IS the shipping font ---------------------------
    checks += 1
    embedded = load_embedded(inc_path)
    if embedded == ttf:
        print("OK  embedded .inc matches MPLUS1p-Regular.ttf (%d bytes)" % len(ttf))
    else:
        problems += 1
        print("MISMATCH  the compiled-in font is NOT the .ttf on disk "
              "(.inc %d bytes, .ttf %d bytes). Every metric below is measured "
              "from a font the program does not use." % (len(embedded), len(ttf)))

    font = TrueType(ttf)
    px = args.size
    scale = font.scale_for_pixel_height(px)

    digits = {d: font.advance_px(d, px) for d in "0123456789"}
    digit_adv = max(digits.values())
    minus_adv = font.advance_px("-", px)

    print()
    print("M+ 1p Regular @ %gpx  (unitsPerEm %d, ascender %d, descender %d, "
          "lineGap %d, scale %.6f)"
          % (px, font.units_per_em, font.ascender, font.descender, font.line_gap, scale))
    print("  widest digit advance : %.4f px  (%s)"
          % (digit_adv, ", ".join("%s=%.3f" % (k, v) for k, v in sorted(digits.items()))))
    print("  '-' advance          : %.4f px" % minus_adv)
    print("  text line height     : %.4f px   (== ImGui FontSize, by construction)" % px)
    print("  font ascent/descent  : %.4f / %.4f px"
          % (font.ascender * scale, font.descender * scale))
    print()

    if not args.check:
        print("Pin these in scripts/ui/margin-layout.lua's MarginLayout.METRICS, "
              "then re-run with --check.")
        return 0

    lua_path = os.path.join(phobos, "scripts", "ui", "margin-layout.lua")
    pinned = read_pinned(lua_path)

    def cmp(name, measured, tol=0.01):
        nonlocal problems, checks
        checks += 1
        if name not in pinned:
            problems += 1
            print("MISSING   %s is not pinned in %s" % (name, lua_path))
            return
        got = pinned[name]
        if abs(got - measured) > tol:
            problems += 1
            print("MISMATCH  %-18s pinned %.3f != measured %.3f   (edit %s)"
                  % (name, got, measured, lua_path))
        else:
            print("OK  %-18s pinned %.3f == measured %.3f" % (name, got, measured))

    cmp("digit_advance_px", digit_adv)
    cmp("minus_advance_px", minus_adv)
    cmp("text_line_h_px", px)

    # --- the icon art, from the PNG headers ------------------------------
    # Same argument as the font: `icon_src_px` is a claim about files on disk,
    # so read the files. The consequence of getting it wrong is quieter than a
    # text overlap -- a draw size above the source size upscales a sprite, and
    # a blurry icon reads as a rendering problem rather than a metrics one.
    icons = os.path.join(fbneo, "resources", "macro-editor", "icons")
    sizes = set()
    if os.path.isdir(icons):
        for name in sorted(os.listdir(icons)):
            if not name.endswith(".png"):
                continue
            with open(os.path.join(icons, name), "rb") as fh:
                hdr = fh.read(24)
            sizes.add(struct.unpack(">II", hdr[16:24]))
    checks += 1
    if len(sizes) == 1:
        w, h = sizes.pop()
        src = float(min(w, h))
        print("OK  icon art          %d PNGs are all %dx%d" % (16, w, h))
        cmp("icon_src_px", src, tol=0.5)
        # The draw sizes that are ICON ART. `pad_btn_px` was here and is NOT any
        # more: the arcade pad draws its buttons as circles with real font
        # labels (margin_panels.cpp, DrawInputPad) rather than blitting the
        # PNGs, because the art fixes both the shape and the colour and the pad
        # needs neither. Auditing it against the source art would be checking a
        # number against a file it no longer touches, which is the shape of a
        # check that passes for the wrong reason.
        for key in ("dir_px", "btn_px"):
            checks += 1
            drawn = pinned.get(key, -1.0)
            if drawn > src + 0.01:
                problems += 1
                print("MISMATCH  %-18s draws at %.1f from %.0fpx source art -- "
                      "that upscales (edit %s)" % (key, drawn, src, lua_path))
            else:
                print("OK  %-18s %.1f <= %.0fpx source art" % (key, drawn, src))
    elif not sizes:
        problems += 1
        print("MISSING   no icon PNGs found under %s" % icons)
    else:
        problems += 1
        print("MISMATCH  icon PNGs are not all one size: %s -- icon_src_px "
              "cannot be a single number" % sorted(sizes))

    # The reserve has to hold the widest thing that column ever prints. The
    # count is capped at 3 digits by the layout ("999" then "-"), so the widest
    # string is three of the widest digit -- computed HERE from the font, not
    # from the pinned reserve, so this comparison has two independent sides.
    checks += 1
    need = digit_adv * 3.0
    reserve = pinned.get("count_reserve_px", -1.0)
    if reserve + 0.01 < need:
        problems += 1
        print("MISMATCH  count_reserve_px pinned %.3f is NARROWER than "
              "3 x widest digit = %.3f -- the hold count will overflow its "
              "column (edit %s)" % (reserve, need, lua_path))
    else:
        print("OK  count_reserve_px  pinned %.3f >= 3 digits (%.3f)" % (reserve, need))

    print()
    print("font_metrics: %d checks, %d mismatches" % (checks, problems))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
