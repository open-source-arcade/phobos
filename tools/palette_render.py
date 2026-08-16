#!/usr/bin/env python3
"""Dump or render any named VSAV palette, with the annotation offset corrected.

    python3 tools/palette_render.py --list anita
    python3 tools/palette_render.py --name pal_anita_unused_lp_sword
    python3 tools/palette_render.py --grep '^pal_anita_unused' --png /tmp/anita.png
    python3 tools/palette_render.py --selftest        # MUST pass before you trust a dump

THE OFFSET, WHICH IS THE WHOLE REASON THIS EXISTS
-------------------------------------------------
`annotations/vsavj-hw.json` carries 3300 `pal_*` labels and EVERY ONE OF THEIR
ADDRESSES IS 8 BYTES PAST THE PALETTE START -- four colour entries in, since a
CPS2 palette is 16 words of RGB444. `[MEASURED 2026-08-16]`, three independent
ways, all of which `--selftest` re-runs:

  1. `pal_bonus_palettes_score_ranking_unused_ranking_` is a 15-step black to
     white ramp at -8 and a ramp ROTATED mid-sequence at +0.
  2. `pal_bulleta_lp_bulleta` at -8 reads backdrop-blue then a RED ramp
     (bb0000 / dd0011 / ff0011) -- Bulleta wears a red hood. At +0 it starts
     part-way up that ramp, on orange.
  3. At -8 entry 0 is a backdrop blue on every palette tested, which is the
     CPS2 convention. At +0 that structure is simply absent.

So a consumer that trusts the label's address writes or shows colours two
entries out of place -- plausible, wrong, and invisible. That is why
`fbneo-rr/docs/live-palette-rom-editing-plan.md` carries a warning pointing
here: it proposes patching `CpsRom` at documented offsets.

`[OPEN]` the OTHER coordinate system. `fbneo-rr/vsav-knowledge/vsav_palettes.json`
(from PalMod) documents its own byte offsets -- 0x02BA0A for "LP Anita" against
this label set's 0x3ABBEA -- and NEITHER those nor the wiki's palette offsets
resolve to palette-shaped data in `program-image.bin`: 0x0C1AA, where Bulleta's
LP should be by that reckoning, holds animation-shaped data. Reconcile before
anything writes through a PalMod offset.

WHICH ROM VIEW. `program-image.bin`, the plain one. `data`/`true` disagree with
it here and `raw` is byte-swapped; palettes only read as palettes in the plain
view, which is itself worth knowing before adding a fourth palette consumer.
"""
import argparse, json, os, re, struct, sys, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROM = os.path.join(ROOT, ".ghidra-cache", "program-image.bin")
HW = os.path.join(ROOT, "..", "fbneo-rr", "annotations", "vsavj-hw.json")

SHIFT = -8          # see the module docstring; do not "fix" this without --selftest
ENTRIES = 16        # 16 colours, 32 bytes, RGB444 big-endian


def load():
    with open(ROM, "rb") as fh:
        rom = fh.read()
    with open(HW, encoding="utf-8") as fh:
        ann = json.load(fh)
    pals = {}
    for a, v in ann.items():
        if isinstance(v, dict) and (v.get("label") or "").startswith("pal_"):
            pals[v["label"]] = int(a, 16)
    return rom, pals


def words(rom, addr, shift=SHIFT):
    off = addr + shift
    return struct.unpack(">%dH" % ENTRIES, rom[off:off + ENTRIES * 2])


def rgb(w):
    """RGB444: low three nibbles. The top nibble is not colour -- it is 0 on
    every palette checked, and a non-zero one is a sign the address is wrong."""
    return [(((v >> 8) & 0xF) * 17, ((v >> 4) & 0xF) * 17, (v & 0xF) * 17) for v in w]


# --------------------------------------------------------------------------
# PNG, written here rather than shelled out to ImageMagick: tools/ is
# stdlib-only by policy (tools/deps.py --check enforces it) and zlib is stdlib.
# --------------------------------------------------------------------------
def png(path, rows, cell=26, gap=3):
    w = ENTRIES * cell + (ENTRIES + 1) * gap
    h = len(rows) * (cell + gap) + gap
    bg = (18, 18, 22)
    raw = bytearray()
    for y in range(h):
        raw.append(0)                                   # filter type 0
        line = [bg] * w
        r = (y - gap) // (cell + gap)
        if 0 <= r < len(rows) and (y - gap) % (cell + gap) < cell:
            for c, col in enumerate(rows[r][1]):
                x0 = gap + c * (cell + gap)
                for x in range(x0, min(x0 + cell, w)):
                    line[x] = col
        for px in line:
            raw += bytes(px)

    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    with open(path, "wb") as fh:
        fh.write(b"\x89PNG\r\n\x1a\n")
        fh.write(chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)))
        fh.write(chunk(b"IDAT", zlib.compress(bytes(raw), 9)))
        fh.write(chunk(b"IEND", b""))
    return w, h


# --------------------------------------------------------------------------
# The self-test. It checks the recipe AND checks that the check can fail --
# the same rule docs/measurement.md section 1 applies to probes.
# --------------------------------------------------------------------------
def is_grey_ramp(cols, start=1):
    prev = -1
    for r, g, b in cols[start:]:
        if not (abs(r - g) <= 17 and abs(g - b) <= 17): return False
        if r <= prev: return False
        prev = r
    return True


def is_red_ramp(cols):
    reds = [c for c in cols[1:5]]
    return all(r > g + 50 and r > b + 50 for r, g, b in reds) and \
           reds[0][0] < reds[-1][0]


def backdrop_blue(cols):
    r, g, b = cols[0]
    return r == 0 and g <= 17 and b >= 100


def selftest():
    rom, pals = load()
    fails = []

    def need(cond, what):
        print(f"  {'ok  ' if cond else 'FAIL'} {what}")
        if not cond: fails.append(what)

    rank = "pal_bonus_palettes_score_ranking_unused_ranking_"
    bull = "pal_bulleta_lp_bulleta"
    for name in (rank, bull):
        if name not in pals:
            need(False, f"{name} present in the annotations"); return 1

    print(f"at the corrected offset ({SHIFT:+d}):")
    need(is_grey_ramp(rgb(words(rom, pals[rank]))), "ranking BG is a monotonic grey ramp")
    need(is_red_ramp(rgb(words(rom, pals[bull]))), "Bulleta LP entries 1-4 are a red ramp")
    need(backdrop_blue(rgb(words(rom, pals[bull]))), "Bulleta LP entry 0 is the backdrop blue")

    # AND IT MUST FAIL AT THE ADDRESS THE ANNOTATION GIVES. A self-test that
    # passes both ways would be evidence of nothing.
    print("at the raw annotation offset (+0), the same checks must FAIL:")
    need(not is_grey_ramp(rgb(words(rom, pals[rank], 0))), "ranking ramp is broken at +0")
    need(not backdrop_blue(rgb(words(rom, pals[bull], 0))), "no backdrop blue at +0")

    print(f"\n{'SELFTEST OK' if not fails else 'SELFTEST FAILED: ' + '; '.join(fails)}")
    return 1 if fails else 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", metavar="SUBSTR")
    ap.add_argument("--name")
    ap.add_argument("--grep")
    ap.add_argument("--png")
    ap.add_argument("--raw-offset", action="store_true",
                    help="read at the annotation address with NO correction, to see the difference")
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest:
        return selftest()

    rom, pals = load()
    shift = 0 if a.raw_offset else SHIFT

    if a.list is not None:
        hits = sorted(k for k in pals if a.list.lower() in k.lower())
        print(f"{len(hits)} palette(s) matching {a.list!r}")
        for k in hits:
            print(f"  0x{pals[k]:06X}  {k}")
        return 0

    picked = []
    if a.name:
        if a.name not in pals:
            print(f"no such palette: {a.name}", file=sys.stderr); return 1
        picked = [a.name]
    elif a.grep:
        picked = sorted(k for k in pals if re.search(a.grep, k))
        if not picked:
            print(f"nothing matched {a.grep!r}", file=sys.stderr); return 1
    else:
        ap.print_help(); return 0

    rows = []
    for k in picked:
        w = words(rom, pals[k], shift)
        cols = rgb(w)
        rows.append((k, cols))
        print(f"{k}  @0x{pals[k] + shift:06X}  uniq={len(set(w)):2d}")
        print("   " + " ".join(f"{v:03X}" for v in w))
        print("   " + " ".join("%02x%02x%02x" % c for c in cols))
    if a.png:
        w, h = png(a.png, rows)
        print(f"\nwrote {a.png}  ({w}x{h}, {len(rows)} palette(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
