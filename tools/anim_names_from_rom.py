#!/usr/bin/env python3
"""Name VSAV animations by joining captured animation pointers against Ghidra.

Same shape as tools/frameskip_from_rom.py and tools/css_grid_from_rom.py: the
authoritative data already exists outside this repo, so read it, audit it, and
report what doesn't line up rather than restating it.

THE JOIN

    0xFF841C (P1) / 0xFF8C1C (P2) holds a pointer into a per-character
    animation table, walking +0x18 (24 bytes) per displayed frame. The Ghidra
    annotations name contiguous runs of those entries -- DE_idle, 5HP,
    Forward_Dash_Start, Midnight_Bliss_3 -- each with an address and a size.
    So a captured pointer falls inside exactly one named block:

        label       = the move
        (ptr - addr) // 24 = the frame index within it

    No palette correlation, no live probe, no move injection. This replaced
    the sampling approach described in docs/animation-mapping-handoff.md.

WHY 24 IS NOT A MAGIC NUMBER

    The stride was measured live (pointer walks 0x12C362 -> C37A -> C392,
    each +0x18) and, independently, every one of Demitri's 110 named blocks
    has a size divisible by 24. Two derivations that never saw each other.
    --audit re-checks that invariant, so if it ever breaks you find out here
    rather than in a silently-wrong table.

COVERAGE IS UNEVEN, AND THAT IS THE POINT OF --coverage

    Demitri is richly annotated; most characters have an anim_table and a few
    markers. A capture of an unannotated character produces zero matches,
    which looks exactly like a broken join -- so this tool always reports the
    unnamed remainder instead of quietly dropping it.

USAGE
    tools/anim_names_from_rom.py                      # coverage, all characters
    tools/anim_names_from_rom.py --char DE            # list one character's moves
    tools/anim_names_from_rom.py --ptr 0x12F0E0       # name a single pointer
    tools/anim_names_from_rom.py --join capture.ndjson
    tools/anim_names_from_rom.py --audit              # check the invariants
    tools/anim_names_from_rom.py --decode 0x12F0DA    # dump entries from ROM
"""
from __future__ import annotations

import argparse
import bisect
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from annotations_xref import find_annotations, load_annotations  # noqa: E402
from ghidra_rom import true_addr, ghidra_addr, data_image  # noqa: E402
# data_image() used to be a private copy defined here, with a hardcoded
# ROM_ZIP path. Promoted to ghidra_rom.py (content-resolved fbneo-rr path, no
# duplicate cache file) so any consumer of that shared module gets the
# data-view fix -- this was docs/game-loop.md's open question #2, fixed in
# one file but not shared where other tools would look for it.

FRAME = 0x18  # 24-byte animation frame record; see the header

# Labels that mark a region or a group rather than a run of frame records.
# They carry size 1-2, so the size filter already excludes them, but naming
# them keeps --audit's accounting honest instead of lumping them into "other".
MARKER = re.compile(r"anim_table$|^(Attacks|Hurt|Projectiles?|\?)$")
CHAR_TABLE = re.compile(r"^([A-Z]{2,3})_anim_table$")


def char_regions(ann: dict[int, dict]) -> list[tuple[int, int, str]]:
    """(start, end, char) spans, derived from the <XX>_anim_table labels.

    Derived, not hardcoded -- but only approximate, and deliberately so. There
    are 15 anim_tables for 19 PalMod units, and labels like GA_* (Gallon) turn
    up inside the span that follows DE_anim_table. Rather than invent a
    boundary, the span is "table to next table" and --audit reports every
    label whose own prefix disagrees with the span it landed in. Report the
    mismatch, don't resolve it silently.
    """
    tables = sorted((a, m.group(1)) for a, v in ann.items()
                    if (m := CHAR_TABLE.match(v.get("label", ""))))
    if not tables:
        return []
    # The LAST region must be bounded by evidence, not left open. Left open it
    # runs to the end of the image and swallows the palette data at ~0x38xxxx,
    # where 32-byte entries labelled LP/MP/HP are one RGB444 palette each
    # (16 colours x 2 bytes) under PalMod's button-collection names -- not
    # animations, and not malformed ones either. See --audit.
    blocks = anim_blocks(ann)
    last = max((a + s for a, s, _ in blocks), default=tables[-1][0])
    ends = [a for a, _ in tables[1:]] + [max(last, tables[-1][0])]
    return [(a, e, c) for (a, c), e in zip(tables, ends)]


def anim_blocks(ann: dict[int, dict]) -> list[tuple[int, int, str]]:
    """(addr, size, label) for every annotation that looks like a frame run."""
    return sorted((a, v["size"], v["label"]) for a, v in ann.items()
                  if v.get("size", 0) >= FRAME and v["size"] % FRAME == 0)


class Namer:
    def __init__(self, ann: dict[int, dict]):
        self.blocks = anim_blocks(ann)
        self.starts = [b[0] for b in self.blocks]
        self.regions = char_regions(ann)

    def name(self, ptr: int):
        """-> (label, addr, frames, frame_index) or None if unannotated."""
        i = bisect.bisect_right(self.starts, ptr) - 1
        if i < 0:
            return None
        addr, size, label = self.blocks[i]
        if not addr <= ptr < addr + size:
            return None
        return label, addr, size // FRAME, (ptr - addr) // FRAME

    def char_of(self, addr: int) -> str:
        for lo, hi, c in self.regions:
            if lo <= addr < hi:
                return c
        return "??"


LUA_OUT = (Path(__file__).resolve().parent.parent
           / "scripts" / "state" / "anim-names.lua")


def _rom():
    from ghidra_rom import dump, u8, u16, u32  # noqa: E402
    return dump, u8, u16, u32


def _rom_data():
    """Same accessors, but the DATA view, for a read that spans below 0x100000.

    `dump` refuses such a read without an explicit view (AmbiguousView), because
    the opcode and data images differ for 1,044,428 of the first 1,048,576 bytes
    and the wrong one returns plausible bytes rather than an error.

    Animation records and sprite-list blocks are reached by the GAME through
    address registers -- `movea.l (a0,d0.w),a0` and friends -- which is a data
    -space fetch, so the data view is the correct one here. (The exception to
    that rule is a PC-relative table, which is fetched from program space; none
    of these are.) See docs/dasm/WORKFLOW.md section 1.
    """
    from ghidra_rom import dump_data, u8, u16, u32  # noqa: E402
    return dump_data, u8, u16, u32


def frame_sprite_lists(n: Namer, chars: list[str] | None = None):
    """(blocks, {anim_addr: [sprite_list_addr per frame]}).

    Two bulk dumps, not one per block: a Ghidra call costs ~30s, so the range
    is read once and sliced in memory. The sprite-list blocks live in a
    different region from the anim records, hence the second pass -- their
    addresses are only known after the first is parsed.
    """
    dump, _u8, _u16, u32 = _rom()
    blocks = [b for b in n.blocks
              if chars is None or n.char_of(b[0]) in chars]
    if not blocks:
        return [], {}
    lo = min(a for a, _, _ in blocks)
    hi = max(a + s for a, s, _ in blocks)
    anim = dump(lo, hi)

    lists: dict[int, list[int]] = {}
    for addr, size, _ in blocks:
        lists[addr] = [u32(anim, lo, addr + i * FRAME + 0x04)
                       for i in range(size // FRAME)]
    return blocks, lists


def arrangement_table(lists: dict[int, list[int]], counts: dict[int, int]):
    """{sprite_list_addr: [(x, y), ...]} -- WHERE each piece sits.

    The sprite-list block's +0x06 longword is a pointer to an arrangement
    table: 4 bytes per piece in piece order, signed 16-bit X then signed
    16-bit Y. This was the last undecoded field in the chain.

    Verified against live capture, not guessed: 48/48 pieces on both axes
    across five frames of Demitri's 8jLP, comparing predicted positions to
    what cps_obj_tap reported the hardware was actually handed.

        unflipped:  screen   = origin + (x, y)
        flipped:    screen_x = origin_x - x - width_px
                    screen_y = origin_y + y

    The flip form is not a sign flip alone: mirroring a block puts its RIGHT
    edge where its left edge was, so the piece's own width comes off too.
    That is why a plain negation matched only 3 of 13 while this matches all
    of them.
    """
    dump, _u8, u16, u32 = _rom()
    blocks = sorted({sl for fr in lists.values() for sl in fr if sl})
    if not blocks:
        return {}
    blo, bhi = blocks[0], blocks[-1] + 0x200
    bb = dump(blo, bhi)

    ptrs = {}
    for sl in blocks:
        try:
            ptrs[sl] = u32(bb, blo, sl + 0x06)
        except IndexError:
            ptrs[sl] = 0
    live = sorted({p for p in ptrs.values() if p})
    if not live:
        return {}
    alo, ahi = live[0], live[-1] + 0x200
    ab = dump(alo, ahi)

    def s16(base, addr):
        v = u16(ab, base, addr)
        return v - 65536 if v > 32767 else v

    out: dict[int, list[tuple[int, int]]] = {}
    for sl in blocks:
        ptr, n = ptrs.get(sl, 0), counts.get(sl, 0)
        if not ptr or not n:
            out[sl] = []
            continue
        try:
            out[sl] = [(s16(alo, ptr + i * 4), s16(alo, ptr + i * 4 + 2))
                       for i in range(n)]
        except IndexError:
            out[sl] = []      # ran off the dump; empty, not guessed
    return out


def piece_table(lists: dict[int, list[int]]):
    """{sprite_list_addr: [(tile, size_byte), ...]}, one entry per piece.

    Layout (animation-pipeline.json, Phase 3h): +0x05 is the piece count, and
    +0x0A starts a run of 4-byte descriptors [tile#(word)][size][unused]. The
    size byte is ((h-1)<<4)|(w-1) in 16x16 tiles -- NOT flip/priority, which
    is what it was mistaken for before Phase 3h measured it at 99.4%.
    """
    dump, u8, u16, _u32 = _rom()
    targets = sorted({sl for fr in lists.values() for sl in fr if sl})
    if not targets:
        return {}
    # Tail margin covers the last block's own descriptor run rather than a
    # guessed constant: 0x0A header + the documented 32-piece maximum at 4
    # bytes each, doubled. (The two blocks that come back empty are NOT
    # truncated -- they declare zero pieces; see cmd_write.)
    lo, hi = targets[0], targets[-1] + 0x0A + 32 * 4 * 2
    b = dump(lo, hi)

    out: dict[int, list[tuple[int, int]]] = {}
    for sl in targets:
        try:
            count = u8(b, lo, sl + 0x05)
            out[sl] = [(u16(b, lo, sl + 0x0A + i * 4),
                        u8(b, lo, sl + 0x0A + i * 4 + 2))
                       for i in range(count)]
        except IndexError:
            out[sl] = []          # ran off the dump; recorded as empty, not guessed
    return out


def render_lua(n: Namer, blocks, lists, pieces, prior=None, arrange=None) -> str:
    prior = prior or {}
    rows = []
    for addr, size, label in blocks:
        frames = size // FRAME
        fr = []
        for sl in lists.get(addr, []):
            ps = pieces.get(sl, [])
            # Hex, because every other view of a tile number is hex -- objtap,
            # the Tile Viewer, the piece descriptors themselves. Decimal here
            # would mean converting by hand at every comparison.
            tiles = ", ".join(f"0x{t:04X}" for t, _ in ps)
            sizes = ", ".join(f"0x{s:02X}" for _, s in ps)
            ar = (arrange or {}).get(sl, [])
            at = ", ".join(f"{{{x},{y}}}" for x, y in ar)
            fr.append(f"      {{ list = 0x{sl:06X}, "
                      f"tiles = {{ {tiles} }}, sizes = {{ {sizes} }}, "
                      f"at = {{ {at} }} }},")
        ev = prior.get(label, {})
        rows.append(
            f'  {{ addr = 0x{addr:06X}, frames = {frames}, '
            f'label = "{label}", char = "{n.char_of(addr)}",\n'
            f'    confirmed = {"true" if ev.get("confirmed") else "false"}'
            f', sightings = {ev.get("sightings", 0)}'
            f', conflicts = {ev.get("conflicts", 0)},\n'
            f'    seq = {{\n' + "\n".join(fr) + "\n    } },")
    body = "\n".join(rows)
    total = sum(s // FRAME for _, s, _ in blocks)
    return f'''--[[
  Animation -> move-name database, generated from ROM. DO NOT HAND-EDIT.

      tools/anim_names_from_rom.py --write     regenerate
      tools/anim_names_from_rom.py --audit     check it against the annotations

  An animation is a run of 24-byte frame records; the live cursor into that
  run is 0xFF841C (P1) / 0xFF8C1C (P2), advancing +0x18 per displayed frame.
  So a live pointer names itself: it falls inside exactly one block below,
  the label is the move, and (ptr - addr) / 24 is the frame index.

  Each frame carries the sprite-list block it draws (`list`) and that
  block's piece descriptors -- `tiles` are 16-bit tile numbers, `sizes` are
  ((h-1)<<4)|(w-1) in 16x16 tiles.

  TILE NUMBERS HERE ARE PAGE-LESS. The on-screen tile is `page + tile`,
  where page = (object-table word w1 & 0x6000) << 3, i.e. one of 0x00000 /
  0x10000 / 0x20000 / 0x30000, and it is PER-CHARACTER -- Demitri renders in
  0x30000, Morrigan in 0x00000. It is not a RAM field and cannot be read
  from the struct; resolve it by testing all four pages against what is
  actually drawn (a wrong page scores ~0, so it is decisive).

  `confirmed` is FALSE for every entry here on purpose. These labels are a
  human's Ghidra annotations: the structure is verified (--audit), but that
  a block labelled "5HP" really is standing heavy punch is NOT. It becomes
  true only when a driven input is observed landing in that block.

  {len(blocks)} animations, {total} frames.
]]

local AnimNames = {{}}

AnimNames.BLOCKS = {{
{body}
}}

-- Binary search: BLOCKS is emitted in ascending address order.
-- math.floor rather than // -- this is Lua 5.1, where // is a syntax error.
function AnimNames.lookup(ptr)
  local lo, hi = 1, #AnimNames.BLOCKS
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    local b = AnimNames.BLOCKS[mid]
    if ptr < b.addr then
      hi = mid - 1
    elseif ptr >= b.addr + b.frames * 0x18 then
      lo = mid + 1
    else
      return b, math.floor((ptr - b.addr) / 0x18) + 1
    end
  end
  return nil, nil
end

function AnimNames.frame(ptr)
  local b, idx = AnimNames.lookup(ptr)
  if not b then return nil end
  return b.seq[idx], b, idx
end

return AnimNames
'''



EVIDENCE_RE = re.compile(
    r'label = "(?P<label>[^"]+)", char = "[^"]*",\s*\n\s*'
    r'confirmed = (?P<confirmed>true|false)'
    r'(?:, sightings = (?P<sightings>\d+))?'
    r'(?:, conflicts = (?P<conflicts>\d+))?')


def existing_evidence() -> dict[str, dict]:
    """What the current anim-names.lua already claims, per label.

    --write rebuilds the whole file from ROM. Without reading the old one
    first, every confirmation earned by play would be silently reset -- the
    tool everyone is told to re-run would be the thing that destroys the data.
    Structure comes from ROM; CONFIDENCE comes from here.
    """
    if not LUA_OUT.exists():
        return {}
    out: dict[str, dict] = {}
    for m in EVIDENCE_RE.finditer(LUA_OUT.read_text()):
        out[m.group("label")] = {
            "confirmed": m.group("confirmed") == "true",
            "sightings": int(m.group("sightings") or 0),
            "conflicts": int(m.group("conflicts") or 0),
        }
    return out


def cmd_write(n: Namer, chars: list[str] | None) -> int:
    blocks, lists = frame_sprite_lists(n, chars)
    if not blocks:
        print("no named blocks to write", file=sys.stderr)
        return 2
    pieces = piece_table(lists)
    counts = {sl: len(ps) for sl, ps in pieces.items()}
    arrange = arrangement_table(lists, counts)
    prior = existing_evidence()
    kept = sum(1 for e in prior.values()
               if e["confirmed"] or e["sightings"] or e["conflicts"])
    LUA_OUT.parent.mkdir(parents=True, exist_ok=True)
    LUA_OUT.write_text(render_lua(n, blocks, lists, pieces, prior, arrange))
    empty = sum(1 for sl, ps in pieces.items() if not ps)
    print(f"wrote {LUA_OUT}")
    if kept:
        print(f"  carried forward evidence on {kept} label(s) -- a rebuild "
              f"must not reset what play established")
    placed = sum(1 for v in arrange.values() if v)
    print(f"  arrangement decoded for {placed}/{len(arrange)} sprite-list block(s)")
    print(f"  {len(blocks)} animations, "
          f"{sum(s // FRAME for _, s, _ in blocks)} frames, "
          f"{len(pieces)} distinct sprite-list blocks")
    if empty:
        # NOT a truncation. These blocks declare a piece count of zero at
        # +0x05 -- frames that genuinely draw nothing. Reporting them as a
        # read failure blamed the tool for a fact about the ROM, and sent me
        # looking for a dump-window bug that did not exist.
        print(f"  {empty} sprite-list block(s) declare ZERO pieces at +0x05 "
              f"-- frames that draw nothing, not a read failure")
    return 0


# Ticks on which a label was live AND its pieces were found on screen, before
# the label is treated as tested. Three rather than one because a single tick
# can coincide with a transition, and because a flag that flips on first sight
# would turn a guess into a fact -- which is the whole thing this guards.
CONFIRM_MIN = 3

INPUTS_OUT = (Path(__file__).resolve().parent.parent
              / "scripts" / "state" / "input-checks.lua")


def cmd_write_inputs(ann: dict[int, dict]) -> int:
    """SUPERSEDED. tools/input_checks_from_rom.py owns input-checks.lua now.

    This emitted the file from a `grep INPUT_` over the Ghidra labels, which
    got four things wrong that only a ROM decode can see: two recognisers in
    the run carry no label at all (0x029F26, 0x029F30), the run is contiguous
    rather than gapped, four recognisers have no caller anywhere in the image,
    and `INPUT_2+KK_Check` tests three KICK bits and no direction. It also had
    no `--check`, so a stale copy could not be detected.

    Kept as a redirect rather than deleted: two generators pointed at one
    generated file is exactly how a regeneration silently reverts a decode,
    and a removed flag reads as "that capability went away".
    """
    print("superseded -- input-checks.lua is generated by:\n"
          "    python3 tools/input_checks_from_rom.py --write\n"
          "    python3 tools/input_checks_from_rom.py --check",
          file=sys.stderr)
    return 2


def cmd_confirm(path: Path, apply: bool) -> int:
    """Fold live observations into the database's `confirmed` flags.

    Report-only unless --apply. The distinction matters: `confirmed` is a claim
    that the game agreed with a human's annotation, so flipping it should be a
    deliberate act, not a side effect of having played for a while.
    """
    try:
        obs = json.loads(path.read_text())
    except (OSError, json.JSONDecodeError) as e:
        print(f"cannot read observations: {e}", file=sys.stderr)
        return 2
    labels = obs.get("labels") or {}
    if not labels:
        print(f"{path}: no labels recorded "
              f"({obs.get('ticks', 0)} ticks). Nothing to confirm.")
        return 1

    ready, weak = [], []
    for label, e in sorted(labels.items()):
        (ready if e.get("verified", 0) >= CONFIRM_MIN else weak).append((label, e))

    print(f"{path}: {obs.get('ticks', 0)} ticks, {len(labels)} label(s)\n")
    print(f"CONFIRMED ({len(ready)}) — seen live with pieces verified on screen")
    for label, e in ready:
        sig = ", ".join(e.get("signature") or []) or "(no input held)"
        print(f"  {label:<30} {e['verified']:>4}/{e['count']:<5} verified   [{sig}]")

    if weak:
        print(f"\nSEEN BUT NOT CONFIRMED ({len(weak)}) — under {CONFIRM_MIN} "
              f"verified ticks")
        for label, e in weak:
            print(f"  {label:<30} {e.get('verified', 0):>4}/{e['count']:<5}")

    unnamed = obs.get("unnamed") or {}
    if unnamed:
        print(f"\nUNNAMED POINTERS ({len(unnamed)}) — the gaps, and where to "
              f"aim the next annotation pass")
        for ptr, n in sorted(unnamed.items(), key=lambda kv: -kv[1])[:15]:
            print(f"  {ptr}  seen {n}x")
        if len(unnamed) > 15:
            print(f"  ... and {len(unnamed) - 15} more")

    if not apply:
        print(f"\nreport only — re-run with --apply to set confirmed = true "
              f"for the {len(ready)} label(s) above")
        return 0

    if not LUA_OUT.exists():
        print(f"missing {LUA_OUT} — run --write first", file=sys.stderr)
        return 2
    text = LUA_OUT.read_text()
    names = {label for label, _ in ready}
    changed = 0

    def flip(m):
        nonlocal changed
        if m.group("label") in names and m.group("val") == "false":
            changed += 1
            return m.group(0).replace("confirmed = false", "confirmed = true")
        return m.group(0)

    text = re.sub(
        r'label = "(?P<label>[^"]+)", char = "[^"]*",\s*\n\s*'
        r'confirmed = (?P<val>true|false)',
        flip, text)
    LUA_OUT.write_text(text)
    print(f"\nset confirmed = true on {changed} block(s) in {LUA_OUT.name}")
    if changed < len(ready):
        print(f"  ({len(ready) - changed} already confirmed, or not in the "
              f"database — labels are not created here)")
    return 0



def cmd_arrange(path: Path) -> int:
    """Attack the undecoded +0x06 arrangement pointer with known answers.

    The sprite-list block says WHICH tiles and how big, but not where each
    piece sits. That layout is behind its +0x06 longword (~0x2Fxxxx), the
    last undecoded field in the chain.

    The explorer records where the pieces ACTUALLY sat, observed from
    cps_obj_tap. So this is not a blind parse: for every block we have the
    answer the format must produce, and a candidate encoding can be checked
    rather than guessed. That is the whole point of collecting them.

    Reports what it finds and does not write anything -- an arrangement
    format asserted from a handful of frames would be exactly the kind of
    plausible-but-wrong conclusion this codebase keeps having to undo.
    """
    try:
        obs = json.loads(path.read_text())
    except (OSError, json.JSONDecodeError) as e:
        print(f"cannot read observations: {e}", file=sys.stderr)
        return 2
    layout = obs.get("layout") or {}
    if not layout:
        print(f"{path}: no `layout` section. Run the sprite explorer and play "
              f"for a while -- offsets are recorded only on DRAWN ticks where "
              f"the page resolved.")
        return 1

    dump, u8, _u16, u32 = _rom()
    print(f"{path}: {len(layout)} sprite-list block(s) with observed offsets\n")

    # The +0x06 targets have to be read per block; bulk-dump their span once.
    lists = sorted(int(k, 16) for k in layout)
    lo, hi = lists[0], lists[-1] + 0x200
    b = dump(lo, hi)

    rows, targets = [], []
    for key in sorted(layout):
        sl = int(key, 16)
        rec = layout[key]
        try:
            ptr = u32(b, lo, sl + 0x06)
            count = u8(b, lo, sl + 0x05)
        except IndexError:
            continue
        pieces = rec.get("pieces") or {}
        rows.append((sl, ptr, count, len(pieces), rec.get("label", "?")))
        if ptr:
            targets.append(ptr)

    print(f"{'sprite-list':<13}{'+0x06 target':<14}{'pieces':>7}{'observed':>10}  label")
    for sl, ptr, count, seen, label in rows[:25]:
        print(f"0x{sl:06X}     0x{ptr:06X}      {count:>5}{seen:>10}  {label}")
    if len(rows) > 25:
        print(f"  ... and {len(rows) - 25} more")

    if not targets:
        print("\nNo +0x06 targets read. Nothing to correlate.")
        return 1

    tlo, thi = min(targets), max(targets) + 0x100
    print(f"\n+0x06 targets span 0x{tlo:06X}..0x{thi:06X} "
          f"({len(set(targets))} distinct over {len(targets)} blocks)")

    # The first, cheapest question: are the observed offsets present in the
    # target bytes at all? If a piece sits at dx=16,dy=32 and neither 16 nor
    # 32 appears near the target, the arrangement is not a plain offset list
    # and a byte-hunt is the wrong approach.
    tb = dump(tlo, thi)
    hits = miss = 0
    for sl, ptr, count, seen, label in rows:
        if not ptr:
            continue
        rec = layout[f"0x{sl:06X}"]
        window = [tb[i] for i in range(ptr - tlo, min(ptr - tlo + 0x40, len(tb)))]
        for _, q in (rec.get("pieces") or {}).items():
            dx, dy = q.get("dx"), q.get("dy")
            if dx is None:
                continue
            # Offsets are frame-relative and small; look for them as bytes,
            # signed or unsigned, which is what a compact layout table would use.
            found = any(v in window for v in (dx, dy, dx & 0xFF, dy & 0xFF))
            hits += 1 if found else 0
            miss += 0 if found else 1
    total = hits + miss
    if total:
        print(f"\noffsets appearing as raw bytes within 0x40 of the target: "
              f"{hits}/{total} ({100.0 * hits / total:.1f}%)")
        print("A high rate means the arrangement is likely a plain per-piece")
        print("offset list and the next step is finding its stride. A low rate")
        print("means it is encoded (packed, delta, or indexed) and byte-hunting")
        print("will not find it -- which is worth knowing before spending a day.")
    return 0



EXPORT_OUT = (Path(__file__).resolve().parent.parent
              / "docs" / "vsav-animations.json")


def cmd_export(n: Namer, chars: list[str] | None, out: Path) -> int:
    """Every animation frame, structured, with how well each claim is known.

    The chain is decoded end to end, so this can be produced without playing
    the game: pointer -> 24-byte frame record -> sprite-list block -> piece
    descriptors AND the +0x06 arrangement. Each frame carries the tiles it
    draws, their sizes, and where each piece sits.

    EVERY ROW SAYS HOW WELL IT IS KNOWN, which is the point. Structure is
    [ROM] -- decoded from the program image, not in doubt. Labels are
    [TENTATIVE] -- a human's Ghidra annotations, and nothing has tested that
    the block called "5HP" is standing heavy punch. Exporting both at the
    same confidence would launder the second into the first, and this project
    has already been burned by exactly that.

    Tile numbers are PAGE-LESS: the on-screen tile is page + tile, where the
    page is per-character and lives in the object table, not in this data.
    Stated in the file rather than assumed by whoever reads it.
    """
    blocks, lists = frame_sprite_lists(n, chars)
    if not blocks:
        print("no named blocks to export", file=sys.stderr)
        return 2
    pieces = piece_table(lists)
    counts = {sl: len(ps) for sl, ps in pieces.items()}
    arrange = arrangement_table(lists, counts)
    prior = existing_evidence()

    out_chars: dict[str, dict] = {}
    frames_total = 0
    for addr, size, label in blocks:
        ch = n.char_of(addr)
        ev = prior.get(label, {})
        seq = []
        for sl in lists.get(addr, []):
            ps = pieces.get(sl, [])
            ar = arrange.get(sl, [])
            seq.append({
                "sprite_list": f"0x{sl:06X}",
                "pieces": [
                    {
                        "tile": f"0x{tile:04X}",
                        "w": (sz & 0x0F) + 1,
                        "h": ((sz >> 4) & 0x0F) + 1,
                        "x": ar[i][0] if i < len(ar) else None,
                        "y": ar[i][1] if i < len(ar) else None,
                    }
                    for i, (tile, sz) in enumerate(ps)
                ],
            })
            frames_total += 1
        out_chars.setdefault(ch, {"animations": []})["animations"].append({
            "label": label,
            "addr": f"0x{addr:06X}",
            "frames": size // FRAME,
            "label_confidence": "MEASURED" if ev.get("confirmed") else "TENTATIVE",
            "sightings": ev.get("sightings", 0),
            "conflicts": ev.get("conflicts", 0),
            "seq": seq,
        })

    doc = {
        "game": "Vampire Savior (CPS2, vsavj)",
        "generated_by": "tools/anim_names_from_rom.py --export",
        "confidence": {
            "structure": "ROM -- addresses, tiles, sizes and arrangement are "
                         "decoded from the program image",
            "labels": "TENTATIVE unless label_confidence says otherwise -- "
                      "these are a human's Ghidra annotations and have not "
                      "been tested against the game",
        },
        "notes": {
            "frame_record": "24 bytes; the live cursor is 0xFF841C (P1) / "
                            "0xFF8C1C (P2), advancing +0x18 per displayed frame",
            "tiles": "PAGE-LESS. On-screen tile = page + tile, where page = "
                     "(object-table w1 & 0x6000) << 3 and is per-character.",
            "size": "w and h are in 16x16 tiles, decoded from "
                    "((h-1) << 4) | (w-1)",
            "arrangement": "x and y are signed pixels from the +0x06 table. "
                           "Unflipped: screen = origin + (x, y). Flipped: "
                           "screen_x = origin_x - x - w*16. Verified 48/48 "
                           "against live capture.",
            "sub_tiles": "A w x h piece does NOT use consecutive tiles: rows "
                         "step by 16 and the column wraps in the low nibble "
                         "(cps_obj.cpp, the pgear fix).",
        },
        "characters": out_chars,
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(doc, indent=2))
    named = sum(len(c["animations"]) for c in out_chars.values())
    print(f"wrote {out}")
    print(f"  {named} animations, {frames_total} frames, "
          f"{len(out_chars)} character(s)")
    tent = sum(1 for c in out_chars.values() for a in c["animations"]
               if a["label_confidence"] == "TENTATIVE")
    print(f"  {tent}/{named} labels are TENTATIVE -- annotations, not yet "
          f"tested against the game")
    return 0



BANKS_OUT = (Path(__file__).resolve().parent.parent
             / "scripts" / "state" / "gfx-banks.lua")

# SetPlayerGraphicsBank's table: MOVE.W (PC,D0.W,$12) with the extension word
# at 0x0282C2, so base = 0x0282C2 + 0x12.
BANK_TABLE = 0x0282D4
BANK_COUNT = 0x19   # through Oboro at 0x18

#[[ AUTHORITATIVE, from scripts/utilities/game_memory.lua -- NOT invented.
#
# The first version of this table was reconstructed from PalMod's unit order
# and was OFF BY ONE from 0x0B, because 0x0B is Random Select and I filled it
# with Q-Bee. Everything after shifted:
#
#     0x0D  Lei-Lei   (I had Lilith)   -> page 0x30000 instead of 0x00000
#     0x0F  Jedah     (I had D.Gallon) -> page 0x00000 instead of 0x20000
#
# Those are exactly the two characters that rendered scrambled: the
# arrangement was right and the tiles came from the wrong 64K page.
#
# game_memory.lua's own comment notes a hand-written duplicate of this table
# once shipped with Demitri and Morrigan inverted -- the same class of
# mistake, which is why that file exports the mapping rather than inviting
# copies. This one is transcribed from it deliberately, and the two entries
# it lacks (Anita, Phobos) are left out rather than guessed.
CHAR_NAMES = {
    0x00: "Bulleta", 0x01: "Demitri", 0x02: "Gallon", 0x03: "Victor",
    0x04: "Zabel", 0x05: "Morrigan", 0x06: "Anakaris", 0x07: "Felicia",
    0x08: "Bishamon", 0x09: "Aulbath", 0x0A: "Sasquatch",
    0x0B: "Random Select", 0x0C: "Q-Bee", 0x0D: "Lei-Lei", 0x0E: "Lilith",
    0x0F: "Jedah", 0x12: "Dark Gallon", 0x18: "Oboro",
}


def cmd_write_banks() -> int:
    """Emit scripts/state/gfx-banks.lua -- every character's tile page.

    Read from the table SetPlayerGraphicsBank indexes by CHAR_ID, so this is
    the game's own answer rather than an inference from what was on screen.
    Two independent confirmations: Demitri (1) gives 0x30000 and Morrigan (5)
    gives 0x00000, both matching live captures.

    Worth committing because it unblocks every character at once. Until now
    the page had to be inferred per session from tiles that happened to be
    drawn, which needed the character to be playing and could be defeated by
    a single coincidental collision.
    """
    dump, _u8, u16, _u32 = _rom()
    # view="code" PRESERVES the behaviour this tool had before dump() started
    # refusing to guess below 0x100000 -- it always got the opcode view here,
    # and its output is the trusted source for the animation names. Stated
    # rather than silently kept: which view is CORRECT for this table has not
    # been independently checked, only which one it has been using.
    b = dump(BANK_TABLE, BANK_TABLE + BANK_COUNT * 2, view="code")
    rows = []
    for i in range(BANK_COUNT):
        w = u16(b, BANK_TABLE, BANK_TABLE + i * 2)
        page = (w & 0x6000) << 3
        name = CHAR_NAMES.get(i, "?")
        rows.append(f'  [0x{i:02X}] = {{ bank = 0x{w:04X}, page = 0x{page:05X}, '
                    f'name = "{name}" }},')
    BANKS_OUT.write_text(f'''--[[
  Per-character tile page, decoded from ROM. DO NOT HAND-EDIT.
  Regenerate with: tools/anim_names_from_rom.py --write-banks

  SetPlayerGraphicsBank (0x0282B8) is four instructions:

      MOVEQ  #0,D0
      MOVE.B (A6+$0382),D0             D0 = CHAR_ID
      ADD.W  D0,D0                     x2, word table
      MOVE.W (PC,D0.W,$12),(A6+$0018)  table 0x{BANK_TABLE:06X} -> player+0x18

  The page is (bank & 0x6000) << 3 -- one of 0x00000/0x10000/0x20000/0x30000.
  An on-screen tile is page + the 16-bit tile number stored in a piece
  descriptor, which is why those numbers are meaningless on their own.

  Confirmed at both ends against live capture: Demitri (CHAR_ID 1) renders in
  0x30000 and Morrigan (5) in 0x00000.

  Note memory-map.lua's GFX_BANK: player+0x18 holds this same word at
  runtime, so it can be read live instead of looked up here. This table is
  what lets a character's page be known WITHOUT them being on screen.
]]

local GfxBanks = {{}}

GfxBanks.BY_CHAR_ID = {{
{chr(10).join(rows)}
}}

function GfxBanks.page_for(char_id)
  local e = GfxBanks.BY_CHAR_ID[char_id]
  return e and e.page or nil
end

return GfxBanks
''')
    print(f"wrote {BANKS_OUT}")
    pages = {}
    for i in range(BANK_COUNT):
        w = u16(b, BANK_TABLE, BANK_TABLE + i * 2)
        pages.setdefault((w & 0x6000) << 3, []).append(CHAR_NAMES.get(i, "?"))
    for pg in sorted(pages):
        print(f"  page 0x{pg:05X}: {', '.join(pages[pg])}")
    return 0



INDEX_OUT = (Path(__file__).resolve().parent.parent
             / "scripts" / "state" / "anim-index.lua")
ATTACKS_OUT = (Path(__file__).resolve().parent.parent
               / "scripts" / "state" / "anim-attacks.lua")
THROW_OUT = (Path(__file__).resolve().parent.parent
             / "scripts" / "state" / "anim-throw.lua")
PROJECTILE_OUT = (Path(__file__).resolve().parent.parent
                  / "scripts" / "state" / "anim-projectile.lua")


# Sprite-list block headers seen at the START of a genuine animation frame.
# 0x0002 is the common case. 0x000A is real too, not noise: checked across
# EVERY character's Attacks table (all 16, 1,219 raw table-bound entries
# total), these are the only two values that ever occur -- 1,217 are 0x0002,
# exactly 2 are 0x000A (Demitri's `Demon_Billion_2`, confirmed by its own
# Ghidra label, and one unannotated Jedah entry). Treating 0x0002 as the only
# legitimate header truncated Demitri's walk 6 real entries early (real named
# blocks past the cut: Midnight_Bliss_8, Midnight_Pleasure_Start, ...).
VALID_HEADERS = {0x0002, 0x000A}


def anim_table_for(tab: int):
    """Every animation address a character's anim_table points at.

    The table is 16-bit offsets FROM ITS OWN BASE, not pointers -- and it is
    self-terminating: it runs until its own data begins. Growing it while
    every offset seen so far still points past the end of the table finds the
    boundary without needing a sentinel.

    Bounding it by the FIRST offset instead of the running MINIMUM gave
    nonsense for five characters (Aulbath 331 entries, Sasquatch 257) because
    entry 0 is not always the lowest. With the minimum, all fifteen land in
    48-64.
    """
    dump, _u8, _u16, _u32 = _rom()
    b = dump(tab, tab + 0x800)
    ws = [((b[i * 2] << 8) | b[i * 2 + 1]) for i in range(0x400)]
    n, lo = 0, None
    for i, w in enumerate(ws):
        cand = w if (lo is None or w < lo) else lo
        if w == 0 or cand <= (i + 1) * 2:
            break
        lo, n = cand, i + 1
    addrs = [tab + w for w in ws[:n]]

    #[[ VALIDATE EVERY ENTRY, do not just bound the table.

    # The offset bound finds where the table's own data starts, which is not
    # the same as where the table ends -- Hyper Zabel's runs on past its last
    # real entry into whatever follows, and Jedah's does too. Those entries
    # point at addresses that are in range but are not sprite-list blocks, so
    # the browser showed "frame did not decode" for indices that were never
    # animations.
    #
    # An animation's first frame record must point at a block whose header
    # word is in VALID_HEADERS. That check costs nothing now the image is a
    # flat file, and it turns a plausible-looking table into an honest one.
    dumpf, u8f, u16f, u32f = _rom_data()
    img = dumpf(0, 0x400000)

    def valid(anim_addr: int) -> bool:
        try:
            lst = u32f(img, 0, anim_addr + 0x04)
            if not (0x1000 < lst <= 0x3FFFFF):
                return False
            return u16f(img, 0, lst) in VALID_HEADERS
        except IndexError:
            return False

    out = []
    for a in addrs:
        if not valid(a):
            break          # the table has ended, whatever the offsets suggest
        out.append(a)
    return out


def cmd_write_index(ann: dict[int, dict]) -> int:
    """Emit scripts/state/anim-index.lua -- every character's animation ids.

    THE ROSETTA STONE. The animation index is stable across the roster:
    Demitri's index 0 is DE_idle and Bishamon's index 0 is BI_idle; index 2
    is walk_forward for both. Two independent annotation efforts agreeing on
    the same indices is what makes the id transferable, so a name learned on
    one character applies to the same index on all fifteen.

    That matters because only Demitri and Bishamon are annotated. Everyone
    else has an anim_table and almost no labels -- but their indices are the
    same indices.

    NOT a complete animation list. Demitri has 111 named blocks and only 49
    table entries, so this covers the states reached by index (movement,
    stances) and not the attacks, which hang off a separate Attacks table.
    Stated here rather than left to be discovered as a gap.
    """
    # Annotation addresses are GHIDRA addresses, and the Ghidra image drifts
    # from the hardware in two regions (see ghidra_rom.SHIFTS). Correcting
    # them here is why twelve of the fifteen characters decode at all: their
    # tables sit in the shifted regions, and the uncorrected addresses pointed
    # 28 or 244 bytes short of the real thing.
    tables = sorted(
        (true_addr(a), m.group(1))
        for a, v in ann.items()
        if (m := CHAR_TABLE.match(v.get("label", "")))
    )

    #[[ GALLON HAS NO <XX>_anim_table ANNOTATION, so he was simply absent.
    #
    # Found by structure instead of by label: scanning the gap between
    # Demitri's table and Victor's for a run of 16-bit offsets whose entries
    # resolve to frame records pointing at 0x0002-headed sprite-list blocks
    # yields EXACTLY ONE candidate, 0x13B494 with 56 entries -- squarely in
    # the profile of the annotated tables (BU 46, DE 49, ZA 57, MO 56, AN 56).
    #
    # It is annotated GA_Projectile_Anim_Start, which reads like a label
    # dropped at the start of a region rather than a description of the table.
    #
    # MARKED INFERRED, not asserted. The address is structurally sound and it
    # is the only candidate in the right place, but nothing has confirmed the
    # table is Gallon's rather than something else of his. If Gallon browses
    # as another character's animations, this is the line at fault.
    INFERRED = {0x13B494: "GA"}
    have = {ch for _, ch in tables}
    for addr, ch in INFERRED.items():
        if ch not in have:
            tables.append((addr, ch))
    tables.sort()
    if not tables:
        print("no <XX>_anim_table annotations found", file=sys.stderr)
        return 2

    # Names known for an index, from whichever characters are annotated.
    names: dict[int, dict[str, str]] = {}
    per_char = []
    for tab, ch in tables:
        addrs = anim_table_for(tab)
        per_char.append((ch, tab, addrs))
        for i, a in enumerate(addrs):
            # Labels are keyed by GHIDRA address; `a` is a hardware address.
            lbl = ann.get(ghidra_addr(a), {}).get("label")
            if lbl:
                names.setdefault(i, {})[ch] = lbl

    rows = []
    for ch, tab, addrs in per_char:
        entries = ", ".join(f"0x{a:06X}" for a in addrs)
        rows.append(f'  ["{ch}"] = {{ table_addr = 0x{tab:06X}, '
                    f'count = {len(addrs)},\n    addrs = {{ {entries} }} }},')

    # An index is only NAMED here if more than one character agrees on it --
    # a single annotation is that character's label, not evidence about the id.
    agreed = []
    for i in sorted(names):
        if len(names[i]) >= 2:
            shown = "; ".join(f"{c}={l}" for c, l in sorted(names[i].items()))
            agreed.append(f'  [{i}] = "{shown}",')

    INDEX_OUT.write_text(f'''--[[
  Animation index -> address, per character. DO NOT HAND-EDIT.
  Regenerate with: tools/anim_names_from_rom.py --write-index

  Each character's <XX>_anim_table is a run of 16-bit offsets FROM ITS OWN
  BASE. It is self-terminating: the table ends where its own data begins.

  THE INDEX IS STABLE ACROSS CHARACTERS. Demitri's index 0 is DE_idle and
  Bishamon's is BI_idle; index 2 is walk_forward for both. Two independent
  annotation efforts agreeing on the same indices is what makes a name
  learned on one character apply to the same index on all fifteen -- which
  matters because only Demitri and Bishamon are meaningfully annotated.

  NOT a complete animation list. Demitri has 111 named blocks against 49
  table entries, so this covers states reached BY INDEX -- movement, stances
  -- and not attacks, which hang off a separate Attacks table.

  AGREED_NAMES lists only indices where at least TWO characters carry a
  label. One character's label is that character's label; two agreeing is
  evidence about the index itself.
]]

local AnimIndex = {{}}

AnimIndex.BY_CHAR = {{
{chr(10).join(rows)}
}}

AnimIndex.AGREED_NAMES = {{
{chr(10).join(agreed) if agreed else "  -- none yet"}
}}

function AnimIndex.addr_for(char, index)
  local c = AnimIndex.BY_CHAR[char]
  return c and c.addrs[index + 1] or nil
end

return AnimIndex
''')
    print(f"wrote {INDEX_OUT}")
    print(f"  {len(per_char)} characters, "
          f"{sum(len(a) for _, _, a in per_char)} indexed animations")
    print(f"  {len(agreed)} index(es) named by two or more characters:")
    for line in agreed[:8]:
        print("   " + line.strip().rstrip(","))
    return 0



CANDIDATES_OUT = (Path(__file__).resolve().parent.parent
                  / "scripts" / "state" / "anim-candidates.lua")


# --- the character data tables, which live BELOW 0x100000 -------------------

CHAR_TABLE_KINDS = {
    0xBCE7A: "main", 0xBCEFA: "Attacks", 0xBCF7A: "Hurt",
    0xBCFFA: "Throw", 0xBD07A: "Projectile",
}

def char_table_owners(roster: list[str]) -> dict[int, tuple[str, str]]:
    """table base -> (character code, which kind of table it is).

    The five tables sit on a 0x80 stride and are each 32 longwords indexed by
    character ID -- the second sixteen repeat the first for the alternate
    roster. This is what turns "unowned" into a real answer: a run that is the
    exact base of BU's Hurt table is Bulleta's, not a candidate for cut
    content.
    """
    img = data_image()
    out: dict[int, tuple[str, str]] = {}
    for base, kind in CHAR_TABLE_KINDS.items():
        for i, code in enumerate(roster):
            off = base + i * 4
            p = int.from_bytes(img[off:off + 4], "big")
            if 0x100000 <= p <= 0x3FFFFF:
                out.setdefault(p, (code, kind))
    return out


def roster_from_main_table(owned: dict[int, str]) -> list[str]:
    """Character order, read from the ROM rather than assumed.

    Hand-written roster lists are how Lei-Lei and Jedah got the wrong tile
    page: Hyper Zabel is ID 0xB, not a seventeenth slot after Jedah, so a
    select-screen or PalMod ordering runs off by one from 0xB onward.
    """
    img = data_image()
    out = []
    for i in range(16):
        p = int.from_bytes(img[0xBCE7A + i * 4:0xBCE7A + i * 4 + 4], "big")
        out.append(owned.get(p))
    return out


def cmd_write_candidates(ann: dict[int, dict]) -> int:
    """Every anim_table-shaped run in the ROM, owned or not.

    Only sixteen characters have a table this project can name -- fifteen
    annotated plus Gallon, found by structure. The ROM contains many more
    runs with the same shape, and some of them are content nobody has looked
    at: Dark Gallon and Oboro have CHAR_IDs and graphics-bank rows but no
    annotated table, and PalMod lists Anita and Phobos as unused units.

    So this reports what the structure says exists rather than what the labels
    happen to cover. A candidate is a run of 16-bit offsets whose entries
    resolve to frame records pointing at 0x0002-headed sprite-list blocks --
    the same test that found Gallon.

    NOTHING HERE IS NAMED. Proximity to an annotated character is recorded as
    a hint and nothing more; the ~110-entry runs that recur near every
    character are a different structure (0x114366 is annotated `Hurt`), and
    guessing owners from adjacency is exactly how a plausible wrong answer
    gets into a table people then trust.
    """
    dumpf, u8f, u16f, u32f = _rom_data()
    img = dumpf(0, 0x400000)

    def score(tab: int) -> int:
        try:
            first = u16f(img, 0, tab)
        except IndexError:
            return 0
        if first == 0 or first % 2 or first > 0x2000 or first < 16:
            return 0
        n = 0
        for i in range(first // 2):
            w = u16f(img, 0, tab + i * 2)
            if w == 0 or w < first:
                break
            anim = tab + w
            if anim + 8 >= 0x400000:
                break
            lst = u32f(img, 0, anim + 4)
            if not (0x1000 < lst <= 0x3FFFFF) or u16f(img, 0, lst) != 0x0002:
                break
            n += 1
        return n

    owned = {}
    for a, v in ann.items():
        m = CHAR_TABLE.match(v.get("label", ""))
        if m:
            owned[true_addr(a)] = m.group(1)
    owned[0x13B494] = "GA"          # found by structure, see cmd_write_index

    found, a = [], 0x100000
    while a < 0x300000:
        n = score(a)
        if n >= 20:
            found.append((a, n))
            a += 0x40
        else:
            a += 2

    # THE REAL OWNERS, from the character data tables rather than adjacency.
    # 0xBCE7A and its four siblings say outright which character each table
    # belongs to and what kind it is. Before this, a run was "unowned" unless
    # it was a main anim_table, which described most of the roster's Attacks,
    # Hurt, Throw and Projectile data as unclaimed content.
    roster = roster_from_main_table(owned)
    table_owner = char_table_owners(roster)
    # Sorted table bases, so a run that is not a base itself can still be
    # placed INSIDE the data of the table that precedes it. Being 0x48 into
    # Gallon's Attacks table is ownership too -- just not base-address
    # ownership, which is the only kind an exact match can see.
    bases = sorted(table_owner)
    span_end = max(bases)

    def containing(a: int):
        if a > span_end:
            return None
        i = bisect.bisect_right(bases, a) - 1
        return table_owner[bases[i]] if i >= 0 else None

    rows = []
    for addr, n in found:
        who = owned.get(addr)
        tbl = table_owner.get(addr)
        nearest, dist = None, None
        for oa, oc in owned.items():
            d = abs(oa - addr)
            if dist is None or d < dist:
                nearest, dist = oc, d
        # The annotation AT the address, if any. Most "unowned" runs are not
        # orphans at all -- 0x114366 is annotated `Hurt` and is Bulleta's hurt
        # table. Calling those unowned implies content nobody has claimed,
        # which sent a reader looking for cut material in a labelled table.
        lbl = ann.get(ghidra_addr(addr), {}).get("label", "")
        inside = containing(addr) if not tbl else None
        tc = f'"{tbl[0]}"' if tbl and tbl[0] else "nil"
        tk = f'"{tbl[1]}"' if tbl else "nil"
        ic = f'"{inside[0]}"' if inside and inside[0] else "nil"
        ik = f'"{inside[1]}"' if inside else "nil"
        rows.append(f'  {{ addr = 0x{addr:06X}, entries = {n}, '
                    f'owner = {chr(34) + who + chr(34) if who else "nil"}, '
                    f'table_char = {tc}, table_kind = {tk}, '
                    f'inside_char = {ic}, inside_kind = {ik}, '
                    f'label = "{lbl}", '
                    f'nearest = "{nearest}", distance = 0x{dist:X} }},')

    unowned = sum(1 for a, _ in found if a not in owned)
    attributed = sum(1 for a, _ in found
                     if a not in owned and a in table_owner)
    inside_n = sum(1 for a, _ in found
                   if a not in owned and a not in table_owner
                   and containing(a))
    orphan = unowned - attributed - inside_n
    CANDIDATES_OUT.write_text(f'''--[[
  Every anim_table-shaped run in the ROM. DO NOT HAND-EDIT.
  Regenerate with: tools/anim_names_from_rom.py --write-candidates

  A candidate is a run of 16-bit offsets whose entries resolve to frame
  records pointing at 0x0002-headed sprite-list blocks -- the same structural
  test that found Gallon, who has no annotation at all.

  {len(found)} runs. {unowned} are not a main anim_table -- but that is a
  statement about which table they are, NOT about whether anyone owns them.

  {attributed} of those resolve to a character's OWN secondary table, read
  from the character data tables at 0xBCE7A and its four siblings (Attacks
  0xBCEFA, Hurt 0xBCF7A, Throw 0xBCFFA, Projectile 0xBD07A). Those tables say
  outright which character each belongs to, so `table_char` and `table_kind`
  are facts, not inferences -- 0x114366 is Bulleta's Hurt table, full stop.

  A further {inside_n} are not a table BASE but sit inside one character's
  table data (`inside_char` / `inside_kind`) -- still that character's, just
  reached partway in.

  That leaves {orphan} runs attributed to no character at all, and only those
  are candidates for content nobody has looked at. They sit well past Jedah:
  0x2776CA, 0x27775A, and the 0x2836C0 cluster.

  Why this matters: reading "unowned" as "unclaimed" sent a reader hunting for
  cut content in the ordinary hurt animations of half the roster. The runs are
  spread across all sixteen characters, so a sprite from any of them can turn
  up in a raw browse -- it is not one character's quirk.

  `nearest` and `distance` are HINTS ONLY. Adjacency is not ownership.
]]

local AnimCandidates = {{}}

AnimCandidates.RUNS = {{
{chr(10).join(rows)}
}}

--[[ Runs attributed to no character at all -- the actual leads.

  Distinct from unowned(), which merely means "not a main anim_table" and
  includes most of the roster's ordinary secondary animation data.
]]
function AnimCandidates.orphans()
  local out = {{}}
  for _, r in ipairs(AnimCandidates.RUNS) do
    if not r.owner and not r.table_char and not r.inside_char then
      out[#out + 1] = r
    end
  end
  return out
end

function AnimCandidates.unowned()
  local out = {{}}
  for _, r in ipairs(AnimCandidates.RUNS) do
    if not r.owner then out[#out + 1] = r end
  end
  return out
end

return AnimCandidates
''')
    print(f"wrote {CANDIDATES_OUT}")
    print(f"  {len(found)} runs, {unowned} with no owner")
    return 0


def _write_sibling_index(ann: dict[int, dict], kind: str, out_path: Path,
                          lua_var: str, header_doc: str) -> int:
    """Shared body for cmd_write_attacks/cmd_write_throw/cmd_write_projectile.

    Same shape as anim-index.lua's main-table index (BY_CHAR/addr_for), just
    sourced from one of the four sibling tables (0xBCEFA Attacks, 0xBCFFA
    Throw, 0xBD07A Projectile -- Hurt is deliberately never called this way,
    see cmd_write_attacks) instead of the main table at 0xBCE7A. Factored out
    once three of these existed, so a fix to the walk or the emitted shape
    only has to happen in one place.
    """
    owned = {}
    for a, v in ann.items():
        m = CHAR_TABLE.match(v.get("label", ""))
        if m:
            owned[true_addr(a)] = m.group(1)
    owned[0x13B494] = "GA"          # found by structure, see cmd_write_index

    roster = roster_from_main_table(owned)
    table_owner = char_table_owners(roster)
    bases = sorted((tab, ch) for tab, (ch, k) in table_owner.items() if k == kind)
    if not bases:
        print(f"no {kind} tables found via char_table_owners()", file=sys.stderr)
        return 2

    rows = []
    per_char = []
    for tab, ch in bases:
        addrs = anim_table_for(tab)
        per_char.append((ch, tab, addrs))
        entries = ", ".join(f"0x{a:06X}" for a in addrs)
        rows.append(f'  ["{ch}"] = {{ table_addr = 0x{tab:06X}, '
                    f'count = {len(addrs)},\n    addrs = {{ {entries} }} }},')

    out_path.write_text(f'''--[[
{header_doc}
]]

local {lua_var} = {{}}

{lua_var}.BY_CHAR = {{
{chr(10).join(rows)}
}}

function {lua_var}.addr_for(char, index)
  local c = {lua_var}.BY_CHAR[char]
  return c and c.addrs[index + 1] or nil
end

return {lua_var}
''')
    print(f"wrote {out_path}")
    print(f"  {len(per_char)} characters, "
          f"{sum(len(a) for _, _, a in per_char)} indexed {kind.lower()} animations")
    for ch, tab, addrs in per_char:
        print(f"   {ch}: 0x{tab:06X}  {len(addrs)} entries")
    return 0


ATTACKS_DOC = '''  Attacks-table animation index -> address, per character. DO NOT HAND-EDIT.
  Regenerate with: tools/anim_names_from_rom.py --write-attacks

  Same shape as anim-index.lua, for the table anim-index.lua's own docstring
  names as the gap: "attacks hang off a separate Attacks table." Each
  character's Attacks table is a run of 16-bit offsets FROM ITS OWN BASE,
  self-terminating -- identical structure to the main table, just a
  different source table (0xBCEFA and its per-character entries, not
  0xBCE7A).

  DELIBERATELY NOT FOLDED INTO AnimIndex.BY_CHAR. Index 0 in the main table
  means idle; index 0 in an Attacks table means something else entirely.
  Conflating the two under one name would repeat the exact kind of
  phase-dependent-address collapse this project has otherwise gone out of
  its way to avoid (see memory-map.lua's own list-per-address handling of
  0xFF8004/8/A).

  SCOPED TO ATTACKS ONLY at first. Hurt scores a structurally impossible ~110
  "entries" against a table physically 246 bytes wide (see
  anim-candidates.lua's own generator warning) -- guessing owners from
  adjacency there is exactly the failure this project corrected earlier.
  Throw and Projectile share Attacks' clean shape and are now indexed the
  same way -- see anim-throw.lua / anim-projectile.lua.

  NO AGREED_NAMES. Cross-character index alignment is proven for movement
  states, never verified for attacks -- attack move lists differ per
  character in count and kind, so "same index, same kind of move" is not a
  safe assumption yet. A human should check a handful of matched moves
  between Demitri and Bishamon (both annotated here) before adding one.'''

THROW_DOC = '''  Throw-table animation index -> address, per character. DO NOT HAND-EDIT.
  Regenerate with: tools/anim_names_from_rom.py --write-throw

  Same structure as anim-attacks.lua, sourced from 0xBCFFA instead of
  0xBCEFA. Header-value distribution checked across all 16 characters before
  trusting this walk: {0x0002: 713, 0x000A: 11} plus exactly ONE outright
  garbage value (Lilith, one entry reading 0x3100) that anim_table_for's own
  header check already rejects and stops at -- not a value this file's data
  had to work around by hand.

  Hyper Zabel has no Throw table (missing from char_table_owners() entirely,
  same as Projectile -- he lacks a distinct CHAR_ID row for several of these
  tables, matching the established finding that he falls back to Zabel's
  data elsewhere).

  NO AGREED_NAMES, same reasoning as anim-attacks.lua: cross-character index
  alignment for throws has not been checked.'''

PROJECTILE_DOC = '''  Projectile-table animation index -> address, per character. DO NOT HAND-EDIT.
  Regenerate with: tools/anim_names_from_rom.py --write-projectile

  Same structure as anim-attacks.lua, sourced from 0xBD07A. LESS CLEAN than
  Attacks or Throw, and that is stated here rather than smoothed over:

  Header-value distribution across all 16 characters: 261 entries read
  0x0002, 51 read 0x000A, and two are outright garbage (Zabel: a single
  entry reading 0x3125; Morrigan: a single entry reading 0x0000) that
  anim_table_for's header check already rejects and stops at.

  0x000A here is NOT the same shape as Demitri's Attacks-table exception
  (Demon_Billion_2: a unique address, its own Ghidra label, real distinct
  byte content). For Victor and Bulleta specifically, MOST of the table's
  entries collapse onto one single, unannotated 0x000A-headed block, repeated
  many times over. [TENTATIVE] Read as bytes, that shared block is fully
  well-formed by the same layout every 0x0002 block uses -- header, the
  +0x02 word, a plausible piece count (43 for Victor's, 21 for Bulleta's),
  and an arrangement pointer in-range -- and the repetition itself matches
  an ALREADY-ACCEPTED pattern in this project's own main-table index (BU's
  own anim-index.lua entries repeat the same placeholder address many times
  in its tail). Read together, this is most likely a real, reused
  "no active projectile" placeholder animation rather than noise -- but
  unlike Demon_Billion_2, nothing here is independently confirmed by a
  Ghidra label, so treat it as TENTATIVE, not ROM-confirmed fact.

  Hyper Zabel has no Projectile table (see anim-throw.lua's note -- same
  missing-CHAR_ID-row reason).

  NO AGREED_NAMES, same reasoning as anim-attacks.lua.'''


def cmd_write_attacks(ann: dict[int, dict]) -> int:
    """Emit scripts/state/anim-attacks.lua -- every character's ATTACKS table,
    indexed the way anim-index.lua indexes the main table. See ATTACKS_DOC
    (written into the generated file itself) for the full rationale.
    """
    return _write_sibling_index(ann, "Attacks", ATTACKS_OUT, "AttacksIndex", ATTACKS_DOC)


def cmd_write_throw(ann: dict[int, dict]) -> int:
    """Emit scripts/state/anim-throw.lua. See THROW_DOC."""
    return _write_sibling_index(ann, "Throw", THROW_OUT, "ThrowIndex", THROW_DOC)


def cmd_write_projectile(ann: dict[int, dict]) -> int:
    """Emit scripts/state/anim-projectile.lua. See PROJECTILE_DOC -- notably
    less clean than Attacks/Throw; read that docstring before trusting
    0x000A-headed entries in this file at face value."""
    return _write_sibling_index(ann, "Projectile", PROJECTILE_OUT, "ProjectileIndex",
                                PROJECTILE_DOC)


FRAME_SIZE = 0x18
FLAG_END = 0x40          # end of animation; this frame's duration counts
FLAG_GOTO = 0x80         # jump to the long at record+0x18; duration does not
GOTO_OPERAND = 0x18


def walk_terminator(img, u8f, ptr: int, max_frames: int = 64):
    """Walk one animation block and say HOW it ends.

    The rule is scripts/state/anim-block.lua's, and this is deliberately a
    SECOND implementation of it rather than a shared one -- same reason
    --check-phases exists in box_tables_from_rom.py. Two walks of the same
    bytes written separately is a cross-check; one walk called twice is not.

    `[ROM]` docs/move-extent-decoded.md section 2, from the player's frame
    stepper at 0x01505A (NOT Ghidra's `ReduceAnimationTimer` at 0x015030,
    which is a byte-identical copy stepping 8-byte records):

        flags & 0x80 -> movea.l 0x18(a0),a0   follow a POINTER; keep animating
        flags & 0x40 -> st.b 0x21(a6) / rts   raise ANIM_NEW_FLAG; the end
        flags == 0   -> lea.l 0x18(a0),a0     the next record

    The sign test comes FIRST in the ROM (`bmi` at 0x01506A, before the
    `btst #6`), so a frame carrying both bits jumps.

    Returns (kind, frames, total, next_ptr) where kind is one of
    "END" / "GOTO-SELF" / "GOTO-AWAY" / "RUNAWAY".
    """
    frames, total = [], 0
    for i in range(max_frames):
        at = ptr + i * FRAME_SIZE
        try:
            dur = u8f(img, 0, at)
            flags = u8f(img, 0, at + 0x01)
            slot = u8f(img, 0, at + 0x0A)
        except IndexError:
            return "RUNAWAY", frames, None, None
        frames.append((at, dur, flags, slot))
        if flags & FLAG_GOTO:
            o = at + GOTO_OPERAND
            try:
                nxt = ((u8f(img, 0, o) << 24) | (u8f(img, 0, o + 1) << 16)
                       | (u8f(img, 0, o + 2) << 8) | u8f(img, 0, o + 3))
            except IndexError:
                return "RUNAWAY", frames, None, None
            lo, hi = ptr, ptr + len(frames) * FRAME_SIZE
            kind = "GOTO-SELF" if lo <= nxt < hi else "GOTO-AWAY"
            return kind, frames, total, nxt
        total += dur                      # a GOTO frame is never spent
        if flags & FLAG_END:
            return "END", frames, total, None
    return "RUNAWAY", frames, None, None


def cmd_terminators(ann: dict[int, dict], kind: str, chars, check: bool) -> int:
    """Census every block in a sibling table by HOW IT ENDS.

    About a third of the game's attack blocks never terminate on their own,
    which is why phobos/scripts/state/phase-model.lua published a confident
    wrong time-to-actionable for every special move. This is the table in
    docs/move-extent-decoded.md section 4, re-derived rather than trusted.

    --check validates the DECODE rather than a stored baseline, so there is no
    second copy to go stale: every GOTO operand must be an even address inside
    the ROM, and must itself walk to a real terminator. A misread pointer fails
    all three loudly -- walking from a guessed block address yielded an operand
    of 0x5D3E3D19, which is exactly what this catches.
    """
    owned = {}
    for a, v in ann.items():
        m = CHAR_TABLE.match(v.get("label", ""))
        if m:
            owned[true_addr(a)] = m.group(1)
    owned[0x13B494] = "GA"

    roster = roster_from_main_table(owned)
    table_owner = char_table_owners(roster)
    bases = sorted((tab, ch) for tab, (ch, k) in table_owner.items() if k == kind)
    if not bases:
        print(f"no {kind} tables found via char_table_owners()", file=sys.stderr)
        return 2

    dumpf, u8f, _u16f, _u32f = _rom_data()
    img = dumpf(0, 0x400000)

    grand = {"END": 0, "GOTO-SELF": 0, "GOTO-AWAY": 0, "RUNAWAY": 0}
    bad = []
    if not check:
        print(f"{kind} tables -- how each animation block ENDS  "
              f"[ROM, docs/move-extent-decoded.md]\n")
        print(f"{'char':<6}{'blocks':>7}{'END':>6}{'GOTO-SELF':>11}"
              f"{'GOTO-AWAY':>11}{'RUNAWAY':>9}   never ends")

    for tab, ch in bases:
        if chars and ch not in chars:
            continue
        addrs = sorted(set(anim_table_for(tab)))
        c = {"END": 0, "GOTO-SELF": 0, "GOTO-AWAY": 0, "RUNAWAY": 0}
        for a in addrs:
            k, _frames, _total, nxt = walk_terminator(img, u8f, a)
            c[k] += 1
            grand[k] += 1
            if nxt is not None:
                # The operand must be a plausible block, and must itself end.
                why = None
                if not (0x100000 <= nxt < 0x400000):
                    why = f"operand 0x{nxt:08X} is outside the ROM"
                elif nxt % 2:
                    why = f"operand 0x{nxt:06X} is odd -- not a record boundary"
                else:
                    tk, _tf, _tt, _tn = walk_terminator(img, u8f, nxt)
                    if tk == "RUNAWAY":
                        why = f"operand 0x{nxt:06X} does not walk to a terminator"
                if why:
                    bad.append(f"{ch} 0x{a:06X}: {why}")
        tot = sum(c.values())
        if tot and not check:
            ne = tot - c["END"]
            print(f"{ch:<6}{tot:>7}{c['END']:>6}{c['GOTO-SELF']:>11}"
                  f"{c['GOTO-AWAY']:>11}{c['RUNAWAY']:>9}   "
                  f"{ne:>4} ({100 * ne / tot:4.1f}%)")

    tot = sum(grand.values())
    ne = tot - grand["END"]
    if check:
        n_goto = grand["GOTO-SELF"] + grand["GOTO-AWAY"]
        if bad:
            for b in bad:
                print(f"FAIL {b}", file=sys.stderr)
            print(f"\n{len(bad)} of {n_goto} GOTO operands do not decode",
                  file=sys.stderr)
            return 1
        # A pass that could not have failed is worth nothing: say what was
        # actually exercised, so "0 bad" and "nothing checked" cannot look alike.
        if n_goto == 0:
            print("FAIL no GOTO terminators found at all -- the walk is not "
                  "exercising the rule it claims to check", file=sys.stderr)
            return 1
        print(f"OK {n_goto} GOTO operands all decode "
              f"(in ROM, even, and walking to a terminator); "
              f"{ne} of {tot} blocks never terminate on their own")
        return 0

    print(f"\n{'ALL':<6}{tot:>7}{grand['END']:>6}{grand['GOTO-SELF']:>11}"
          f"{grand['GOTO-AWAY']:>11}{grand['RUNAWAY']:>9}   "
          f"{ne:>4} ({100 * ne / tot:4.1f}%)")
    print(f"\n{ne} of {tot} blocks never terminate on their own. A GOTO-SELF "
          f"is an infinite\nloop with NO end to compute -- see "
          f"docs/move-extent-decoded.md section 6.")
    return 0


def read_ptrs(path: Path) -> dict[int, int]:
    """anim_ptr -> count, from an ndjson capture. Tolerant of nesting."""
    out: dict[int, int] = {}
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            rec = json.loads(line)
        except json.JSONDecodeError:
            continue
        for scope in (rec, rec.get("d") or {}):
            if isinstance(scope, dict):
                for key in ("anim_ptr", "animptr", "anim_pointer"):
                    v = scope.get(key)
                    if isinstance(v, int) and v:
                        out[v] = out.get(v, 0) + 1
    return out


def cmd_coverage(n: Namer) -> int:
    print(f"{'char':<6}{'region':<22}{'blocks':>7}{'frames':>8}   richest")
    for lo, hi, c in n.regions:
        got = [b for b in n.blocks if lo <= b[0] < hi]
        frames = sum(s // FRAME for _, s, _ in got)
        top = max(got, key=lambda b: b[1])[2] if got else "-"
        span = f"0x{lo:06X}-0x{hi:06X}" if hi < (1 << 30) else f"0x{lo:06X}-"
        print(f"{c:<6}{span:<22}{len(got):>7}{frames:>8}   {top}")
    print(f"\n{len(n.blocks)} named blocks total, "
          f"{sum(s // FRAME for _, s, _ in n.blocks)} frames")
    print("Coverage is uneven by design of the annotation effort, not a bug -- "
          "work the richly\nannotated characters first, and expect zero "
          "matches when capturing the others.")
    return 0


def cmd_char(n: Namer, char: str) -> int:
    span = next((r for r in n.regions if r[2] == char.upper()), None)
    if span is None:
        print(f"no anim_table for {char!r}. known: "
              f"{', '.join(c for _, _, c in n.regions)}", file=sys.stderr)
        return 2
    lo, hi, c = span
    got = [b for b in n.blocks if lo <= b[0] < hi]
    print(f"{c}  0x{lo:06X}  {len(got)} named blocks\n")
    print(f"{'addr':<10}{'frames':>7}  label")
    prev_end = None
    for addr, size, label in got:
        if prev_end is not None and addr > prev_end:
            print(f"{'':<10}{'':>7}  ... {(addr - prev_end)} bytes unnamed")
        print(f"0x{addr:06X}{size // FRAME:>7}  {label}")
        prev_end = addr + size
    return 0


def cmd_ptr(n: Namer, ptr: int) -> int:
    hit = n.name(ptr)
    if not hit:
        print(f"0x{ptr:06X}  UNNAMED  (region {n.char_of(ptr)})")
        return 1
    label, addr, frames, idx = hit
    print(f"0x{ptr:06X}  {label}  frame {idx + 1}/{frames}  "
          f"(block 0x{addr:06X}, char {n.char_of(addr)})")
    return 0


def cmd_join(n: Namer, path: Path) -> int:
    ptrs = read_ptrs(path)
    if not ptrs:
        print(f"no anim_ptr values found in {path}", file=sys.stderr)
        return 2
    named: dict[str, set[int]] = {}
    unnamed: list[int] = []
    for p in sorted(ptrs):
        hit = n.name(p)
        if hit:
            named.setdefault(hit[0], set()).add(hit[3])
        else:
            unnamed.append(p)
    print(f"{path.name}: {len(ptrs)} distinct pointers, "
          f"{len(ptrs) - len(unnamed)} named, {len(unnamed)} unnamed\n")
    for label, idxs in sorted(named.items(), key=lambda kv: -len(kv[1])):
        print(f"  {label:<34} frames {sorted(i + 1 for i in idxs)}")
    if unnamed:
        regions = {n.char_of(p) for p in unnamed}
        print(f"\n  {len(unnamed)} unnamed, in region(s): "
              f"{', '.join(sorted(regions))}")
        print(f"  range 0x{min(unnamed):06X}-0x{max(unnamed):06X}")
        if not named:
            print("  ALL unnamed -- check which character the capture ran on "
                  "before\n  concluding the annotations are thin (see --coverage).")
    return 0


def cmd_audit(n: Namer, ann: dict[int, dict]) -> int:
    bad = 0
    overlaps = [(a, b) for a, b in zip(n.blocks, n.blocks[1:])
                if a[0] + a[1] > b[0]]
    for a, b in overlaps:
        print(f"  OVERLAP 0x{a[0]:06X}+{a[1]} ({a[2]}) into 0x{b[0]:06X} ({b[2]})")
        bad += 1

    # The size filter admits only multiples of 24; anything sized like a frame
    # run but NOT a multiple is the interesting failure, so look at the raw set
    # -- but only INSIDE a character animation region. Unscoped, this flags
    # every 32-byte palette in the image as a broken animation.
    lo = min(r[0] for r in n.regions)
    hi = max(r[1] for r in n.regions)
    odd = [(a, v["size"], v["label"]) for a, v in ann.items()
           if lo <= a < hi and v.get("size", 0) > FRAME and v["size"] % FRAME
           and not MARKER.search(v["label"])]
    for a, s, lb in sorted(odd):
        print(f"  NOT A MULTIPLE OF {FRAME}: 0x{a:06X} size={s} {lb}")
        bad += 1

    mismatched = [(a, s, lb) for a, s, lb in n.blocks
                  if (m := re.match(r"^([A-Z]{2,3})_", lb))
                  and m.group(1) != n.char_of(a)
                  and m.group(1) in {c for _, _, c in n.regions}]
    for a, _, lb in mismatched:
        print(f"  PREFIX/REGION MISMATCH: 0x{a:06X} {lb} sits in {n.char_of(a)}'s span")

    print(f"\n{len(n.blocks)} blocks: {len(overlaps)} overlaps, "
          f"{len(odd)} bad sizes, {len(mismatched)} prefix/region mismatches")
    if mismatched:
        print("Mismatches are reported, not resolved -- 15 anim_tables cover 19 "
              "units, so a\nspan boundary is an approximation. Trust the label, "
              "not the span.")
    return 1 if bad else 0


def cmd_decode(n: Namer, addr: int) -> int:
    try:
        from ghidra_rom import dump, GhidraNotFound  # noqa: E402
    except ImportError as e:  # pragma: no cover
        print(f"error: {e}", file=sys.stderr)
        return 2
    hit = next((b for b in n.blocks if b[0] == addr), None)
    if hit is None:
        print(f"0x{addr:06X} is not the start of a named block", file=sys.stderr)
        return 2
    _, size, label = hit
    try:
        b = dump(addr, addr + size)
    except GhidraNotFound as e:
        print(f"error: {e}\n(set GHIDRA_PROJECT=vsavj -- revsav.gpr sits beside "
              f"it and reads a different image)", file=sys.stderr)
        return 2
    print(f"{label}  0x{addr:06X}  {size} bytes = {size // FRAME} frames\n")
    print(f"{'#':>3}  {'type':>4} {'flags':>5}  {'sprite-list':>11}  raw")
    for i in range(size // FRAME):
        e = b[i * FRAME:(i + 1) * FRAME]
        block = int.from_bytes(e[4:8], "big")
        print(f"{i + 1:>3}  0x{e[0]:02X}   0x{e[1]:02X}   0x{block:08X}  "
              f"{' '.join(f'{x:02X}' for x in e)}")
    print("\n+0x00 type marker, +0x01 flags (0x80 = tile-group switch / end),")
    print("+0x04 longword -> the sprite-list block that draws this pose.")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--annotations", help="override the annotations JSON")
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--char", help="list one character's named animations")
    g.add_argument("--ptr", help="name a single animation pointer (hex ok)")
    g.add_argument("--join", type=Path, help="join an ndjson capture's anim_ptr values")
    g.add_argument("--audit", action="store_true", help="check the invariants")
    g.add_argument("--decode", help="dump a named block's frame records from ROM")
    g.add_argument("--write", action="store_true",
                   help="regenerate scripts/state/anim-names.lua from ROM")
    g.add_argument("--write-inputs", action="store_true",
                   help="regenerate scripts/state/input-checks.lua")
    g.add_argument("--write-candidates", action="store_true",
                   help="regenerate scripts/state/anim-candidates.lua (all runs)")
    g.add_argument("--write-index", action="store_true",
                   help="regenerate scripts/state/anim-index.lua (animation ids)")
    g.add_argument("--write-attacks", action="store_true",
                   help="regenerate scripts/state/anim-attacks.lua (Attacks-table ids)")
    g.add_argument("--write-throw", action="store_true",
                   help="regenerate scripts/state/anim-throw.lua (Throw-table ids)")
    g.add_argument("--write-projectile", action="store_true",
                   help="regenerate scripts/state/anim-projectile.lua (Projectile-table ids)")
    g.add_argument("--write-banks", action="store_true",
                   help="regenerate scripts/state/gfx-banks.lua (per-character page)")
    g.add_argument("--export", action="store_true",
                   help="write docs/vsav-animations.json: every frame, structured")
    g.add_argument("--arrange", type=Path, metavar="OBS.json",
                   help="correlate observed piece offsets against the +0x06 data")
    g.add_argument("--confirm", type=Path, metavar="OBS.json",
                   help="fold live observations into the confirmed flags")
    g.add_argument("--terminators", action="store_true",
                   help="census every block by HOW IT ENDS (END / GOTO-SELF / "
                        "GOTO-AWAY) -- docs/move-extent-decoded.md section 4")
    ap.add_argument("--table", default="Attacks",
                    help="which sibling table --terminators walks "
                         "(Attacks, Throw, Projectile; default Attacks)")
    ap.add_argument("--check", action="store_true",
                    help="with --terminators: validate every GOTO operand "
                         "instead of printing the census; exit 1 on any bad one")
    ap.add_argument("--only", help="restrict --write to these chars, e.g. DE,BI")
    ap.add_argument("--apply", action="store_true",
                    help="with --confirm: actually set the flags (default: report)")
    a = ap.parse_args()

    path = Path(a.annotations) if a.annotations else find_annotations()
    if not path or not path.is_file():
        print("annotations not found -- set $VSAV_ANNOTATIONS to "
              "<checkout>/annotations/vsavj.json", file=sys.stderr)
        return 2
    ann = load_annotations(path)
    n = Namer(ann)

    if a.char:
        return cmd_char(n, a.char)
    if a.ptr:
        return cmd_ptr(n, int(a.ptr, 0))
    if a.join:
        return cmd_join(n, a.join)
    if a.audit:
        return cmd_audit(n, ann)
    if a.decode:
        return cmd_decode(n, int(a.decode, 0))
    if a.terminators:
        chars = [c.strip().upper() for c in a.only.split(",")] if a.only else None
        return cmd_terminators(ann, a.table, chars, a.check)
    if a.write:
        chars = [c.strip().upper() for c in a.only.split(",")] if a.only else None
        return cmd_write(n, chars)
    if a.write_inputs:
        return cmd_write_inputs(ann)
    if a.write_candidates:
        return cmd_write_candidates(ann)
    if a.write_index:
        return cmd_write_index(ann)
    if a.write_attacks:
        return cmd_write_attacks(ann)
    if a.write_throw:
        return cmd_write_throw(ann)
    if a.write_projectile:
        return cmd_write_projectile(ann)
    if a.write_banks:
        return cmd_write_banks()
    if a.export:
        chars = [c.strip().upper() for c in a.only.split(",")] if a.only else None
        return cmd_export(n, chars, EXPORT_OUT)
    if a.arrange:
        return cmd_arrange(a.arrange)
    if a.confirm:
        return cmd_confirm(a.confirm, a.apply)
    print(f"annotations: {path}  ({len(ann)} entries)\n")
    return cmd_coverage(n)


if __name__ == "__main__":
    raise SystemExit(main())
