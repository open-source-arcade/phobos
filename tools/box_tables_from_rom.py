#!/usr/bin/env python3
"""Derive every character's five box tables from the ROM, no emulator needed.

WHY THIS EXISTS
---------------
`player+0x8C` (the attack-box / per-move-properties table that
docs/move-record-handoff.md decodes) was only ever obtained by running the
game and reading the live player struct -- one character per savestate, per
run. That made "generalize beyond Demitri" an emulator-bound chore, and it
was blocked outright while savestate.load() was broken.

It never needed the emulator. `loadPlayerBoxes` (0x028DD4) computes all five
pointers from ROM data indexed by CHAR_ID, so they can be derived directly.

WHY A PLAIN BYTE SEARCH FINDS NOTHING
-------------------------------------
Searching the ROM for Demitri's 0x093EF4 as a big-endian longword returns
ZERO hits (verified with a working control -- the hurtbox pointer 0x093B6A
IS found, 4 times). The pointers are not stored; they are computed from
SELF-RELATIVE 16-BIT OFFSETS. Anyone looking for a pointer array will not
find one.

THE MECHANISM, decoded from instructions at 0x028DD4  [ROM]
-----------------------------------------------------------
    MOVE.B  $382(A6),D0        ; CHAR_ID
    EXT.W   D0 / ADD.W D0,D0 / ADD.W D0,D0      ; -> CHAR_ID*4
    MOVEA.L #$000BD97A,A0      ; per-character box-directory table
    MOVEA.L (A0,D0.W),A0       ; A0 = directory base for this character
    MOVEA.L A0,A1
    MOVE.L  A1,$60(A6)
    MOVE.W  (A1),D1   / LEA (A1,D1.W),A0 / MOVE.L A0,$80(A6)   ; head
    MOVE.W  $2(A1),D1 / LEA (A1,D1.W),A0 / MOVE.L A0,$84(A6)   ; body
    MOVE.W  $4(A1),D1 / LEA (A1,D1.W),A0 / MOVE.L A0,$88(A6)   ; foot
    MOVE.W  $6(A1),D1 / LEA (A1,D1.W),A0 / MOVE.L A0,$90(A6)   ; push
    MOVE.W  $8(A1),D1 / LEA (A1,D1.W),A0 / MOVE.L A0,$8C(A6)   ; ATTACK
    RTS

So: table = directory[CHAR_ID] + u16(directory[CHAR_ID] + slot*2).

NOTE THE SLOT ORDER. The directory runs head, body, foot, **push, attack** --
but the player struct runs +0x80 head, +0x84 body, +0x88 foot, **+0x8C
attack, +0x90 push**. Slots 3 and 4 are swapped between the two. Reading the
directory in struct order silently gives every character a pushbox where the
attack table should be, and the result still looks like a plausible table.

VERIFICATION
------------
`--verify` checks the derived attack tables against the two values captured
live from a running game (Demitri 0x093EF4, Morrigan 0x09F390) and exits
non-zero on any mismatch. That is the check that can actually fail; run it
before trusting new output.

Addresses are hardware addresses. All reads use dump_data() -- these tables
live below 0x100000, where the instruction view is different bytes entirely.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import ghidra_rom as g
# Don't restate the char_id map -- anim_names_from_rom.py owns the Python copy
# (scripts/utilities/game_memory.lua owns the Lua one). A hand-written
# duplicate here is exactly how Demitri and Morrigan once got inverted.
from anim_names_from_rom import CHAR_NAMES as _CSS_CHAR_NAMES

# Index 0x0B is PHASE-DEPENDENT and the shared map is wrong for this table.
# game_memory.lua calls 0x0B "Random Select" (true on the character-select
# screen); charMoves.lua calls it "Zabel"; CLAUDE.md records the disagreement
# as an unresolved quirk. These box tables are read MID-MATCH, off
# player+0x382, where "Random Select" cannot occur -- and the ROM settles it:
# the sibling per-character table at 0xBCE7A holds 0x167326 at index 0x0B,
# which anim-index.lua independently names HZ (Hyper Zabel, i.e. Dark-Force
# Zabel -- "technically his own character, the 16th" per the wiki). Every
# other index in that table agrees with anim-index.lua too, so the ordering
# is not in doubt.  [ROM]
CHAR_NAMES = dict(_CSS_CHAR_NAMES)
CHAR_NAMES[0x0B] = "Hyper Zabel"

BOX_DIRECTORY_TABLE = 0x0BD97A          # [ROM] 0x028DD4's MOVEA.L immediate
SCHEMES_TABLE = 0x0BD9FA                # [ROM] same routine, -> player+0x64

# (directory slot index, player struct offset, name). Slot order != struct
# order for push/attack -- see the module docstring.
SLOTS = [
    (0, 0x80, "head"),
    (1, 0x84, "body"),
    (2, 0x88, "foot"),
    (3, 0x90, "push"),
    (4, 0x8C, "attack"),
]

# Captured live from a running game, from the player struct itself
# (investigate_move_advantage_sweep.lua's table_ptr column). The ONLY
# independent check on the derivation.
LIVE_CONFIRMED = {0x01: 0x093EF4, 0x05: 0x09F390}

NUM_ENTRIES = 16

# The attack table is indexed `table_ptr + (box_id << 5)` -- 32 bytes per move
# record (docs/move-record-handoff.md).
RECORD_SIZE = 32

# WHERE EACH ATTACK TABLE ENDS  [ROM]
# ----------------------------------
# Per-move records live in per-character tables whose extent was UNKNOWN, and
# that did real damage: a survey of "936 records" was used to claim
# +0x0C/+0x0D/+0x19 are separable fields, then half-retracted when divergence
# was seen climbing 6% -> 16% -> 32% -> 35% with box id -- consistent with
# reading past each table's end. "Past the table end" and "a non-normal move"
# were indistinguishable, and both the claim and the retraction depended on
# telling them apart.
#
# TWO BOUNDS, and the tighter one wins.
#
# 1. THE NEXT CHARACTER'S BLOCK is an upper bound. The five box tables live in
#    one per-character block, and -- checked here for all 16, not just the two
#    that were spot-checked before -- the attack table is the HIGHEST-ADDRESSED
#    of the five. The directory bases are also strictly ascending in CHAR_ID
#    order, so character N's attack table cannot reach past directory[N+1].
#    That bound is real but loose (227 records for Demitri).
#
# 2. THE TERMINATOR, which tightens it enormously: the attack table is followed
#    immediately by an OFFSET TABLE, and it is unmistakable. For all 15
#    characters that have one, its first u16 is 0x0040 (0x0080 for Zabel) and
#    the entries ascend by a per-character stride. That is a positively
#    IDENTIFIED next structure, not a "this stopped looking like a record"
#    heuristic -- which matters, because heuristics on this data are exactly
#    what failed before.
#
# AN EARLIER BOUNDING ATTEMPT FAILED; DO NOT REPEAT IT. `+0x10 == 1` holds for
# all 13 confirmed-valid records but non-conforming records are INTERLEAVED with
# conforming ones well inside the plausible range (Morrigan ids 0x0D-0x0F,
# 0x13). It is not a terminator. Recorded as a negative result in
# docs/move-record-notes.md.
#
# GEOMETRY RANGE CHECKS ALSO FAIL, and this one was found here: rejecting
# records whose rad_x/rad_y look too large cuts Bulleta at 0x36 and Lei-Lei at
# 0x35, both WRONG -- the records after them are plainly still moves. Bulleta
# has a legitimate rad_x of 0x0FFF (a full-width hitbox) and Lei-Lei one of
# 0x0190. A "looks implausible" test on real game data mostly measures the
# tester's imagination.
#
# WHAT IS ACTUALLY USED: +0x0A/+0x0B are zero in every genuine record (the
# struct's `_zero_0A_0B`), and the following offset table's entries are large
# enough that its bytes land nonzero there. The scan stops at the first record
# failing that, and then CORROBORATES the stop by checking the bytes there
# really are an ascending offset table. Both are reported.
TERMINATOR_FIRST_VALUES = (0x0040, 0x0080)

# How far past the boundary to look for corroborating ascending entries. Only
# evidence for the report; the stop itself does not depend on it.
TERMINATOR_PROBE_ENTRIES = 48


def _u32(b: list[int], i: int) -> int:
    return (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]


def _u16(b: list[int], i: int) -> int:
    return (b[i] << 8) | b[i + 1]


def directory_bases() -> list[int]:
    """The 16 per-character box-directory pointers, as stored."""
    raw = g.dump_data(BOX_DIRECTORY_TABLE, BOX_DIRECTORY_TABLE + NUM_ENTRIES * 4)
    return [_u32(raw, i * 4) for i in range(NUM_ENTRIES)]


def boxes_for(char_id: int) -> dict[str, int]:
    """All five box-table addresses for one character, derived like the ROM does."""
    base = directory_bases()[char_id]
    hdr = g.dump_data(base, base + len(SLOTS) * 2)
    out = {"directory": base}
    for slot, _struct_off, name in SLOTS:
        out[name] = base + _u16(hdr, slot * 2)
    return out


def all_boxes() -> dict[int, dict[str, int]]:
    return {i: boxes_for(i) for i in range(NUM_ENTRIES)}


# ---------------------------------------------------------------------
# Extents
# ---------------------------------------------------------------------

def _ascending_run(raw: list[int], off: int, limit: int) -> int:
    """How many u16s from `off` ascend strictly. Evidence for the terminator."""
    n = 0
    prev = None
    for i in range(limit):
        j = off + i * 2
        if j + 1 >= len(raw):
            break
        v = _u16(raw, j)
        if prev is not None and v <= prev:
            break
        prev = v
        n += 1
    return n


_EXTENT_CACHE: dict[int, dict] = {}


def attack_extent(char_id: int) -> dict:
    """Where character `char_id`'s attack table ends, and the evidence for it.

    Returns start / end / extent (records) / method / evidence / cap.
    `method` is "terminator" when the following offset table was found, and
    "next-block" when the table runs to the next character's block with no
    terminator in between (true for Hyper Zabel, whose block is only 24 records
    wide and every one of them a valid record).
    """
    if char_id in _EXTENT_CACHE:
        return _EXTENT_CACHE[char_id]

    start = boxes_for(char_id)["attack"]
    bases = directory_bases()
    if char_id + 1 < NUM_ENTRIES:
        cap = bases[char_id + 1]
        cap_why = f"{CHAR_NAMES.get(char_id + 1, '?')}'s block at 0x{cap:06X}"
    else:
        # The last character has no next block. Scan a generous window; the
        # terminator is what actually stops it, and if one is not found that is
        # reported rather than papered over.
        cap = start + 0x8000
        cap_why = f"no next block (last character); scanned to 0x{cap:06X}"

    raw = g.dump_data(start, cap)
    max_records = (cap - start) // RECORD_SIZE

    boundary = None
    for i in range(max_records):
        o = i * RECORD_SIZE
        if raw[o + 0x0A] or raw[o + 0x0B]:
            boundary = i
            break

    if boundary is None:
        out = {
            "char_id": char_id, "start": start, "extent": max_records,
            "end": start + max_records * RECORD_SIZE,
            "method": "next-block", "cap": cap,
            "evidence": (f"no terminator before {cap_why}; all {max_records} "
                         f"records structurally valid, so the block bound is "
                         f"the extent"),
        }
    else:
        end = start + boundary * RECORD_SIZE
        first = _u16(raw, boundary * RECORD_SIZE)
        run = _ascending_run(raw, boundary * RECORD_SIZE, TERMINATOR_PROBE_ENTRIES)
        looks_like_table = first in TERMINATOR_FIRST_VALUES and run >= 4
        ev = (f"offset table at 0x{end:06X} -- u16[0]=0x{first:04X}, "
              f"{run} strictly ascending entries")
        if not looks_like_table:
            # Say so rather than quietly reporting the number. An unrecognised
            # boundary is a weaker claim and the reader must be able to see that.
            ev += ("  [WEAK: does not match the usual 0x0040/0x0080 + ascending "
                   "shape -- treat this extent as unconfirmed]")
        out = {
            "char_id": char_id, "start": start, "extent": boundary, "end": end,
            "method": "terminator" if looks_like_table else "terminator?",
            "cap": cap, "evidence": ev,
            "cap_note": (f"block bound would allow {max_records} "
                         f"({cap_why}); the terminator tightens it by "
                         f"{max_records - boundary}"),
        }

    _EXTENT_CACHE[char_id] = out
    return out


def all_extents() -> dict[int, dict]:
    return {i: attack_extent(i) for i in range(NUM_ENTRIES)}


def locate(addr: int) -> dict | None:
    """Which character's attack table an address falls in, and whether it is in
    bounds. Returns None when the address is in no attack table at all.

    This is what turns a raw dump into a PROVENANCED one: an out-of-bounds read
    must say so rather than return plausible-looking bytes.
    """
    # Narrow to one character FIRST, from the cheap tables, so a single lookup
    # does not force all 16 extent scans.
    bases = directory_bases()
    owner = None
    for char_id in range(NUM_ENTRIES):
        start = boxes_for(char_id)["attack"]
        cap = bases[char_id + 1] if char_id + 1 < NUM_ENTRIES else start + 0x8000
        # Bounded above by the block cap, not by the extent -- an address past
        # the extent but still inside this character's block is exactly the case
        # worth warning about, and it has to be attributed to report it.
        if start <= addr < cap:
            owner = char_id
            break
    if owner is None:
        return None

    for char_id in (owner,):
        ext = attack_extent(char_id)
        off = addr - ext["start"]
        box_id, within = divmod(off, RECORD_SIZE)
        return {
            "char_id": char_id,
            "character": CHAR_NAMES.get(char_id, "?"),
            "table": ext["start"],
            "box_id": box_id,
            "byte_in_record": within,
            "extent": ext["extent"],
            "in_bounds": box_id < ext["extent"],
            "aligned": within == 0,
            "method": ext["method"],
            "source": "ROM",
            "live_confirmed": char_id in LIVE_CONFIRMED,
        }
    return None


def bounds_report() -> int:
    print("Attack-table extents, derived from the ROM.\n")
    print(f"{'char':12s} {'id':4s} {'table':9s} {'extent':>8s} {'end':9s}  method")
    weak = 0
    for char_id, e in sorted(all_extents().items()):
        name = CHAR_NAMES.get(char_id, "?")
        star = " *" if char_id in LIVE_CONFIRMED else ""
        print(f"{name:12s} 0x{char_id:02X} 0x{e['start']:06X} "
              f"{e['extent']:6d}   0x{e['end']:06X}  {e['method']}{star}")
    print("\nEvidence, per character -- a bound without its evidence is a number "
          "to be re-derived later:")
    for char_id, e in sorted(all_extents().items()):
        print(f"\n  {CHAR_NAMES.get(char_id, '?')} (0x{char_id:02X})")
        print(f"    table  0x{e['start']:06X} .. 0x{e['end']:06X} "
              f"= {e['extent']} records (box ids 0x00..0x{e['extent'] - 1:02X})")
        print(f"    bound  {e['evidence']}")
        if e.get("cap_note"):
            print(f"    cap    {e['cap_note']}")
        if "WEAK" in e["evidence"]:
            weak += 1
    print("\n* attack table independently confirmed against a live player struct")
    if weak:
        print(f"\n{weak} extent(s) rest on an unrecognised boundary -- see [WEAK] above.")
    return 0


def verify() -> int:
    """Cross-check derived attack tables against live-captured ground truth."""
    bad = 0
    for char_id, expect in sorted(LIVE_CONFIRMED.items()):
        got = boxes_for(char_id)["attack"]
        name = CHAR_NAMES.get(char_id, "?")
        ok = got == expect
        bad += not ok
        print(f"  {name:10s} (id 0x{char_id:02X})  derived 0x{got:06X}  "
              f"live 0x{expect:06X}  {'ok' if ok else 'MISMATCH'}")
    if bad:
        print(f"\n{bad} mismatch(es) -- the derivation is wrong, do not use its output.")
    else:
        print(f"\n{len(LIVE_CONFIRMED)}/{len(LIVE_CONFIRMED)} match. "
              "Only 2 characters have live ground truth; the other 14 are "
              "derived by the same rule but unconfirmed against a running game.")

    # -- extents ---------------------------------------------------------
    # Each of these can actually fail, which is the point: they pin the two
    # assumptions the bound rests on, and a box id known to be real from a live
    # capture must land inside the extent it was measured in.
    print("\nExtents:")
    for char_id in range(NUM_ENTRIES):
        e = attack_extent(char_id)
        if e["extent"] <= 0:
            bad += 1
            print(f"  {CHAR_NAMES.get(char_id, '?'):12s} EMPTY extent -- derivation broken")
        elif "WEAK" in e["evidence"]:
            bad += 1
            print(f"  {CHAR_NAMES.get(char_id, '?'):12s} unrecognised boundary shape")

    # The attack table must be the highest-addressed of the five, or "the next
    # block bounds it" is not a valid argument at all.
    for char_id in range(NUM_ENTRIES):
        b = boxes_for(char_id)
        highest = max(b[n] for _, _, n in SLOTS)
        if b["attack"] != highest:
            bad += 1
            print(f"  {CHAR_NAMES.get(char_id, '?'):12s} attack is NOT the highest "
                  f"box table -- the block bound does not hold")

    # Directory bases must ascend with CHAR_ID, for the same reason.
    bases = directory_bases()
    if bases != sorted(bases):
        bad += 1
        print("  directory bases are NOT ascending -- the block bound does not hold")

    # Live ground truth: box ids captured from a running game must be in bounds.
    # Demitri's Demon Cradle is 0x25 (docs/move-record-notes.md); the sweep has
    # captured 0x02/0x04/0x07 for his normals.
    LIVE_BOX_IDS = {0x01: [0x02, 0x04, 0x07, 0x25]}
    for char_id, ids in sorted(LIVE_BOX_IDS.items()):
        e = attack_extent(char_id)
        for box_id in ids:
            if box_id >= e["extent"]:
                bad += 1
                print(f"  {CHAR_NAMES.get(char_id, '?'):12s} live-observed box id "
                      f"0x{box_id:02X} is OUTSIDE the derived extent "
                      f"({e['extent']}) -- the bound is too tight")

    if not bad:
        print(f"  all {NUM_ENTRIES} extents derived; attack is the highest table "
              f"for every character; directory bases ascend; every live-observed "
              f"box id is in bounds.")
    return 1 if bad else 0


# ---------------------------------------------------------------------
# Inventory: everything known about one character's moves, in one place
# ---------------------------------------------------------------------
#
# Assembled rather than discovered -- every part below already existed, in a
# different file, in a different address convention, behind a different tool.
# Answering "what do we know about Bishamon's moves" meant joining four sources
# by hand, which is how the same facts kept getting re-derived.

MOVE_RECORD = {          # mirrors scripts/state/memory-map.lua MemoryMap.MoveRecord
    "red": 0x08, "white": 0x09, "tier_a": 0x0C, "tier_b": 0x0D, "tier_c": 0x19,
    "f14": 0x14, "f16": 0x16, "f17": 0x17, "f1a": 0x1A, "renda": 0x1C,
    "f1e": 0x1E, "f1f": 0x1F,
}

# The near/far dispatch, decoded at 0x048612. See docs/move-record-notes.md
# Phase 17. `cmp.w 0x130(a6),d1` compares the live distance to the opponent
# against THRESHOLD_TABLE[attack strength]; beyond it, the move index gains 1
# and the FAR variant loads instead.
# `cmp.w 0x130(a6),Dn` for every data register, not just D1. Scanning only D1
# reports Zabel as having no proximity dispatch at all -- his is fused (one
# site serving punches and kicks) and uses D2.
_NEARFAR_CMP = [bytes([0xB0 + 2 * n, 0x6E, 0x01, 0x30]) for n in range(8)]

# `move.w d16(pc,Dx.w),Dn` -- the threshold-table load, likewise any register.
_NEARFAR_TBL = [bytes([0x30 + 2 * n, 0x3B]) for n in range(8)]

# The two animation loaders, and the difference is the classification:
#   0x027E86 LoadCancelableAttackAnimation -> standing normals (chain timers)
#   0x027EB8 LoadAttackAnimation           -> dash attacks (no cancel timers)
# 0x027E86 falls through into 0x027EB8; the entry point chosen IS the meaning.
_LOADERS = {0x86: "standing", 0xB8: "dash"}

_ANNS: dict | None = None


def _anns() -> dict:
    """The Ghidra annotations, via the resolver that already exists.

    Note the module-level `annotations` name is `from __future__ import
    annotations`, not a function -- hence the underscore. Resolved by content
    through annotations_xref rather than by a hardcoded path, because paths
    between these checkouts have broken every time they were hardcoded.
    """
    global _ANNS
    if _ANNS is None:
        from annotations_xref import find_annotations, load_annotations
        p = find_annotations()
        _ANNS = load_annotations(p) if p else {}
    return _ANNS


def _handle_special_anchors() -> list[tuple[int, str]]:
    """(address, 2-letter code) for each <XX>_Handle_Special_Attempt, ascending.

    These are the only one-per-character code anchors in the annotations, and
    they are what makes near/far attribution checkable instead of guessed: a
    site belongs to the character whose anchor is the NEXT ONE ABOVE it. That
    rule is not assumed -- it is what puts the [28,32,36]/[40,52,60] pair in
    Demitri's block, and Demitri is the one character whose thresholds are
    independently published (5MP@32, 5HP@36, 5MK@52 -- all three match).
    """
    out = []
    for a, v in _anns().items():
        lbl = v.get("label", "")
        if len(lbl) > 3 and lbl[2:] == "_Handle_Special_Attempt":
            out.append((a, lbl[:2]))
    return sorted(out)


def near_far_thresholds() -> dict[int, list[dict]]:
    """char_id -> [{'site','table','thresholds'}], punches first then kicks.

    Reads the TRUE (decrypted) image: these are instructions, and below
    0x100000 the data view is a different set of bytes entirely.
    """
    from ghidra_rom import dump as _true_dump
    img = bytes(_true_dump(0x000000, 0x100000, view="code"))
    code_for = {c: i for i, c in enumerate(
        ["BU", "DE", "GA", "VI", "ZA", "MO", "AN", "FE",
         "BI", "AU", "SA", "HZ", "QB", "LE", "LI", "JE"])}
    anchors = _handle_special_anchors()

    sites = sorted({i for pat in _NEARFAR_CMP
                    for i in _find_all(img, pat)})

    out: dict[int, list[dict]] = {}
    for i in sites:
        tbl = None
        for back in range(2, 24):                 # the table read sits just above
            j = i - back
            if any(img[j:j + 2] == p for p in _NEARFAR_TBL):
                # BRIEF EXTENSION WORD: the displacement is the LOW 8 BITS and
                # is SIGNED. The upper byte is index register / size / scale.
                #
                # Reading all 16 bits agrees by luck wherever the high byte is
                # zero, which is every standing-normal site -- so this was
                # invisible until Zabel's fused site, whose `34 3B 10 18` was
                # decoded as +0x1018 and pointed 0x10000 past the real table.
                ext = int.from_bytes(img[j + 2:j + 4], "big")
                disp = ext & 0xFF
                if disp & 0x80:
                    disp -= 0x100
                tbl = j + 2 + disp
                break
        if tbl is None:
            continue

        # THE DISCRIMINATOR, and it is load-bearing. `cmp.w 0x130(a6),d1` alone
        # matches 30 places, and 12 of them are not proximity dispatch at all:
        # a camera/screen-edge test in shared engine code (a6 = SYSTEM_BASE
        # there, not a player) sits right above a `jmp (pc,d1.w)` switch whose
        # offset entries read as a plausible 3-word table. Taking those on
        # faith published "Bulleta 6/6/18", which is a jump table.
        #
        # A real site ends by jumping to one of the two animation loaders.
        # Requiring that removes every false positive and keeps every real one.
        kind = None
        for t, name in _LOADERS.items():
            if img[i:i + 44].find(bytes([0x4E, 0xF9, 0x00, 0x02, 0x7E, t])) >= 0:
                kind = name
                break
        if kind is None:
            continue

        owner = next((c for a, c in anchors if a > i), None)
        cid = code_for.get(owner)
        if cid is None:
            continue
        out.setdefault(cid, []).append({
            "site": i, "table": tbl, "kind": kind,
            "thresholds": [int.from_bytes(img[tbl + 2 * k:tbl + 2 * k + 2], "big")
                           for k in range(3)],
        })
    return out


def _find_all(hay: bytes, needle: bytes):
    at = hay.find(needle)
    while at >= 0:
        yield at
        at = hay.find(needle, at + 1)


def record_names(char_id: int) -> dict[int, str]:
    """slot -> annotated move name, for characters whose RECORDS are named.

    Coverage is uneven per STRUCTURE, not just per character: Morrigan has 85
    named records and no named animations; Demitri is the exact mirror. Looking
    for one and concluding "undocumented" is a mistake this repo has made twice.
    """
    e = attack_extent(char_id)
    base, out = e["start"], {}
    for a, v in _anns().items():
        if base <= a < e["end"] and (a - base) % RECORD_SIZE == 0:
            lbl = v.get("label", "")
            if lbl:
                out[(a - base) // RECORD_SIZE] = lbl
    return out


def inventory(char_id: int) -> dict:
    """Everything this project knows about one character's move records."""
    from ghidra_rom import dump_data
    e = attack_extent(char_id)
    raw = dump_data(e["start"], e["end"])          # DATA view: tables, not code
    names = record_names(char_id)
    slots = []
    for s in range(e["extent"]):
        o = s * RECORD_SIZE
        slots.append({"slot": s, "name": names.get(s, ""),
                      **{k: raw[o + off] for k, off in MOVE_RECORD.items()}})
    return {"char_id": char_id, "name": CHAR_NAMES.get(char_id, "?"),
            "table": e["start"], "extent": e["extent"], "end": e["end"],
            "bound_method": e["method"], "bound_evidence": e["evidence"],
            "near_far": near_far_thresholds().get(char_id, []),
            "named_records": len(names), "slots": slots}


def inventory_report(want: int | None, as_json: str | None) -> int:
    ids = [want] if want is not None else sorted(all_extents())
    data = [inventory(c) for c in ids]

    if as_json:
        import json as _json
        with open(as_json, "w") as fh:
            _json.dump(data, fh, indent=1)
        print(f"wrote {as_json} ({len(data)} character(s))")
        return 0

    for d in data:
        print(f"\n{'=' * 72}\n{d['name']}  (id 0x{d['char_id']:02X})")
        print(f"  attack table 0x{d['table']:06X} .. 0x{d['end']:06X}  "
              f"{d['extent']} slots  (bound: {d['bound_method']})")
        nf = d["near_far"]
        if nf:
            seen: dict[str, int] = {}
            for p in nf:
                n = seen.get(p["kind"], 0)
                seen[p["kind"]] = n + 1
                # Standing sites come punch-then-kick. A fused site (Zabel)
                # serves both from one comparison, so don't label it either.
                slot = ("punches", "kicks")[n] if p["kind"] == "standing" and n < 2 \
                    else f"#{n + 1}"
                print(f"  {p['kind']:8s} {slot:8s} L/M/H = "
                      + "/".join(str(x) for x in p["thresholds"])
                      + f"   (site 0x{p['site']:06X}, table 0x{p['table']:06X})")
        else:
            print("  proximity  NO DISPATCH SITE -- this character has no "
                  "near/far normals [ROM]")
        print(f"  named records: {d['named_records']}"
              + ("" if d["named_records"] else "   (none -- try the animation blocks)"))
        print(f"\n  {'slot':>5} {'red':>4} {'wht':>4} {'tier':>5} {'renda':>6} "
              f"{'f16':>4} {'f1a':>4} {'f1e':>4} {'f1f':>4}   name")
        for s in d["slots"]:
            if not (s["red"] or s["white"] or s["name"]):
                continue                            # unused slot, not padding
            print(f"  0x{s['slot']:02X} {s['red']:>6} {s['white']:>4} "
                  f"{s['tier_a']:>5} {s['renda']:>6} {s['f16']:>4} {s['f1a']:>4} "
                  f"{s['f1e']:>4} {s['f1f']:>4}   {s['name']}")
    return 0


LUA_OUT = Path(__file__).resolve().parent.parent / "scripts" / "state" / "move-data.lua"

# Pushback-curve offset table. `lea.l 0x285DE(pc),a0` at 0x027DF0, indexed by
# the defender's Received Hit Strength (player+0x59) doubled; the u16 there is
# SELF-RELATIVE to this base.  [ROM]
PUSHBACK_TABLE = 0x0285DE
_PB_HDR = None



def _anim_windows(char_id: int) -> dict[int, dict]:
    """Every attack animation's ACTIVE WINDOWS, in ticks, from ROM.

    `_anim_phases` returns one (startup, active, recovery) triple and skips
    multi-hit moves, because that shape cannot describe them: spanning
    first-active to last-active counts the gaps BETWEEN hits as active. Morrigan
    0x1800E8 would report ~42 ticks active for a move active on thirteen
    separate frames.

    This is the shape the data actually supports:

        {block_addr: {"first_box": the +0x0A of the first active frame,
                      "startup":  ticks before the first active frame,
                      "windows":  [{"ticks": n,
                                    "boxes": [(box_id, ticks), ...]}, ...],
                      "gaps":     [ticks between consecutive windows],
                      "recovery": ticks after the last active frame,
                      "total":    ticks in the whole block}}

    A window is a maximal run of consecutive frames carrying a non-zero +0x0A.
    Single-window moves degenerate to the old triple exactly -- asserted below
    against `_anim_phases`, which is the only anchor available without a
    running game.

    KEYED BY BLOCK ADDRESS, and it used to be keyed by `first_box_id` through a
    `setdefault`. Two reasons that had to change, and the second is the one that
    matters:

      * It was LOSSY. Morrigan has 86 distinct animation blocks and that keying
        left 35 entries; Demitri 97 and 44. Some of the difference is the ~half
        of every character's blocks that carry no attack box at all, but not all
        of it -- a later block sharing an earlier one's first box id was
        silently dropped, with `setdefault` making the loss invisible.
      * A LIVE CONSUMER HOLDS AN ADDRESS, NEVER A BOX ID. `ANIM_FRAME_PTR`
        (player+0x1C) points into the block; the box id is a byte *inside* the
        frame the cursor happens to be on, and during startup it is zero. So
        the old key could not be computed from what the game publishes at the
        moment you need to look the move up.

    `first_box` is kept as a field because it is what names a move to a human,
    and it is what the published Demitri frame data is indexed by.

    WHAT THIS DELIBERATELY DOES NOT REPORT: a hit COUNT. Inside one contiguous
    window the box id can change every frame -- Morrigan 0x180794 runs
    0x49,0x4A,0x4B,0x4C on four consecutive 2-tick frames -- and from the frame
    records alone "one 8-tick window whose hitbox changes shape each frame" and
    "four 2-tick hits" are the same bytes. Deciding between them needs the move
    records those ids index, and that is a separate claim. The box ids are
    listed per window so the question stays answerable; it is not answered here.
    """
    from anim_names_from_rom import anim_table_for
    d = g.dump_data(0x0BCEFA, 0x0BCEFA + NUM_ENTRIES * 4)
    tbl = _u32(d, char_id * 4)
    ptrs = list(dict.fromkeys(anim_table_for(tbl)))
    if not ptrs:
        return {}
    lo, hi = min(ptrs) - 0x40, max(ptrs) + 0x4000
    anim = g.dump_data(lo, hi)

    out: dict[int, dict] = {}
    for pt in ptrs:
        dur, slot, terminated = [], [], False
        for i in range(64):
            fr = anim[pt + i * 24 - lo: pt + i * 24 + 24 - lo]
            if len(fr) < 24:
                break
            if fr[0x01] & 0x80:
                terminated = True
                break
            dur.append(fr[0x00])
            slot.append(fr[0x0A])
            if fr[0x01] & 0x40:
                terminated = True
                break
        if not terminated or not any(slot):
            continue

        windows, i = [], 0
        while i < len(slot):
            if not slot[i]:
                i += 1
                continue
            j = i
            boxes: list[tuple[int, int]] = []
            while j < len(slot) and slot[j]:
                if boxes and boxes[-1][0] == slot[j]:
                    boxes[-1] = (boxes[-1][0], boxes[-1][1] + dur[j])
                else:
                    boxes.append((slot[j], dur[j]))
                j += 1
            windows.append({"ticks": sum(dur[i:j]), "boxes": boxes,
                            "_i": i, "_j": j})
            i = j

        first, last = windows[0]["_i"], windows[-1]["_j"]
        gaps = [sum(dur[windows[k]["_j"]:windows[k + 1]["_i"]])
                for k in range(len(windows) - 1)]
        for w in windows:
            del w["_i"], w["_j"]
        # Plain assignment, not setdefault: the key is the block's own address
        # and two blocks cannot share one, so a collision here would be a bug in
        # the pointer walk rather than a duplicate to absorb quietly.
        out[pt] = {
            "first_box": slot[first],
            "startup": sum(dur[:first]),
            "windows": windows,
            "gaps": gaps,
            "recovery": sum(dur[last:]),
            "total": sum(dur),
        }
    return out


def _anim_phases(char_id: int) -> dict[int, tuple[int, int, int]]:
    """slot -> (startup, active, recovery) in raw ticks, from the animation.

    A move's phases are sums of its animation frames' +0x00 durations, split
    by which frames carry a non-zero attack slot at +0x0A -- because
    SetPlayerAnimation (0x015092) loads that byte into the frame timer. There
    is no move-record field for recovery; it was never in that structure.

    Walks the character's ATTACKS animation table (0x0BCEFA, CHAR_ID*4), not
    the named blocks -- naming covers 4 characters, the table covers all 16.
    anim_table_for wants a HARDWARE address and returns 0 entries, silently,
    if handed a Ghidra one.
    """
    from anim_names_from_rom import anim_table_for
    d = g.dump_data(0x0BCEFA, 0x0BCEFA + NUM_ENTRIES * 4)
    tbl = _u32(d, char_id * 4)
    # DO NOT RESTORE THE BARE `except Exception: return {}` THAT WAS HERE.
    # It swallowed an AmbiguousView raised by anim_table_for -- which calls
    # dumpf(0, 0x400000) without saying which image view it wants -- so this
    # function returned {} for all 16 characters, every time, since the view
    # guard was added. Nothing published was wrong, because it has no callers;
    # the cost was that it looked like "this character has no phase data"
    # instead of "this code cannot run".
    #
    # The irony is the point: the AmbiguousView guard exists precisely to stop
    # a silently-wrong read, and a bare except converted it straight back into
    # silence one layer up. An exception you catch without reporting is the
    # same failure as a cap you print as a count -- docs/measurement.md #9.
    try:
        ptrs = list(dict.fromkeys(anim_table_for(tbl)))
    except Exception as exc:
        raise RuntimeError(
            f"_anim_phases({char_id:#04x}) cannot read the animation table at "
            f"0x{tbl:06X}: {type(exc).__name__}: {exc}. anim_table_for must be "
            f"given an explicit image view before this function can work."
        ) from exc
    if not ptrs:
        return {}
    lo, hi = min(ptrs) - 0x40, max(ptrs) + 0x4000
    anim = g.dump_data(lo, hi)
    res: dict[int, tuple[int, int, int]] = {}
    unterminated = 0
    multi_window = 0
    for pt in ptrs:
        dur, slot = [], []
        # 64 is a RUNAWAY GUARD, not the length. Blocks end at +0x17 == 0xFF,
        # and a block that does not is not a short block -- it is a pointer we
        # have misread. Reaching the guard used to fall out of the loop and
        # contribute a startup/active/recovery triple summed over 64 frames of
        # whatever followed in ROM: a clean, plausible, entirely invented answer,
        # in a function that is otherwise careful enough to drop slots its own
        # animations disagree about. See docs/measurement.md #9.
        # THE TERMINATOR IS +0x01, NOT +0x17. This walk used `fr[0x17] == 0xFF`
        # and that byte is not a terminator at all -- on Morrigan's roll-away
        # block 0x17B60C it reads 0xFF on EVERY frame including the first, so
        # the walk stopped at frame 0 and produced a one-frame move; on blocks
        # where it is never 0xFF the walk ran to the guard instead. Neither
        # outcome errored.
        #
        # The real terminators are in the flags byte, verified against block
        # lengths measured live: 0x40 loops and its own frame's duration COUNTS,
        # 0x80 stops and its duration does NOT (it is the sign bit the roll
        # handler branches on). Morrigan 0x45 = 2+2+2+3 = 9, 0x46 = 4*5 = 20.
        # tools/wakeup_tables_from_rom.py:anim_length is the reference.
        terminated = False
        for i in range(64):
            fr = anim[pt + i * 24 - lo: pt + i * 24 + 24 - lo]
            if len(fr) < 24:
                break
            if fr[0x01] & 0x80:          # stop: this frame is not spent
                terminated = True
                break
            dur.append(fr[0x00])
            slot.append(fr[0x0A])
            if fr[0x01] & 0x40:          # loop: this frame IS spent
                terminated = True
                break
        if not terminated:
            unterminated += 1
            continue
        act = [i for i, sl in enumerate(slot) if sl]
        if not act:
            continue
        # ONE ACTIVE WINDOW, OR NO TRIPLE. `ph` below spans first-active to
        # last-active, which is only "active" if the non-zero frames are
        # contiguous. MEASURED across the cast: they usually are -- Demitri 43
        # of 44 attacking blocks, Morrigan 37 of 41 -- and the exceptions are
        # MULTI-HIT moves, where each hit carries its OWN ascending box id.
        # Morrigan 0x1800E8 has thirteen (0x37..0x43) spread over 43 frames; a
        # merged triple would report ~42 ticks of "active" for a move that is
        # active on thirteen separate frames, and the gaps between hits are
        # recovery-then-startup, not active.
        #
        # Skipped and counted rather than merged, matching how this function
        # already treats slots its own animations disagree about: the caller
        # sees nothing rather than a confident wrong number. Splitting these
        # into per-hit windows is real work and is [OPEN].
        if act != list(range(act[0], act[-1] + 1)):
            multi_window += 1
            continue
        f0, f1 = act[0], act[-1]
        ph = (sum(dur[:f0]), sum(dur[f0:f1 + 1]), sum(dur[f1 + 1:]))
        res.setdefault(slot[f0], []).append(ph)

    # A slot can appear in MORE THAN ONE animation -- a move and a fragment of
    # it, a dash version, a chain follow-up. Where those disagree there is no
    # single answer, and picking the first one silently is how you publish a
    # recovery of 12 for a move whose real recovery is 24. Emit only slots
    # every animation agrees on; the caller sees nothing rather than a guess.
    out, dropped = {}, 0
    for slot_id, seen in res.items():
        uniq = set(seen)
        if len(uniq) == 1:
            out[slot_id] = seen[0]
        else:
            dropped += 1
    if dropped:
        _AMBIGUOUS[char_id] = dropped
    if multi_window:
        _MULTI_WINDOW[char_id] = multi_window
    if unterminated:
        # Reported, never swallowed: an unterminated block means a misread
        # pointer, and staying silent about it is what would let the number of
        # moves we describe quietly shrink.
        _UNTERMINATED[char_id] = unterminated
    return out


# slot -> how many characters had a slot used by animations that disagreed.
_UNTERMINATED: dict[int, int] = {}
_MULTI_WINDOW: dict[int, int] = {}
_AMBIGUOUS: dict[int, int] = {}


# THE ONLY EXTERNAL ANCHOR THIS FILE HAS.  [MEASURED, not by us]
# ---------------------------------------------------------------
# Nine of Demitri's normals as published in the community frame data on the
# wiki's Demitri page -- data nobody in this project produced, which is the
# whole point of it. `docs/move-record-notes.md` ("Validated 9/9 against an
# independent source") carries the working.
#
#     box id -> (startup, active, recovery) IN TICKS, as this tool derives them
#
# WHY THE ROM COLUMN AND NOT THE PUBLISHED ONE. The published numbers differ by
# a CONSTANT (+1 startup, +2 recovery) across all nine moves and both proximity
# variants; active frames match EXACTLY, nine times out of nine. A wrong
# decomposition does not produce a constant offset across nine moves, so the
# split is right and the offset is a separate question -- and it is still
# [OPEN]: either a counting convention (numbering from the input frame, plus
# two frames of returning to neutral) or three real ticks outside the block.
# `scripts/probes/wakeup/investigate_attacker_actionable.lua` separates them.
# Anchoring on the published numbers would bake that unsettled offset into a
# regression check; anchoring here pins what this tool must reproduce.
#
# These are what a change to the terminator rule, the +0x0A split or the
# pointer walk would break -- and did break, before the +0x01 rule landed:
# `+0x17 == 0xFF` gave 5HP a recovery of 12 against the real 24.
PUBLISHED_DEMITRI = {
    0x01: (3, 3, 5),    # 5LP near   published 4/3/7
    0x02: (3, 3, 5),    # 5LP far    published 4/3/7
    0x03: (5, 3, 17),   # 5MP near   published 6/3/19
    0x04: (6, 3, 18),   # 5MP far    published 7/3/20
    0x05: (7, 5, 24),   # 5HP near   published 8/5/26
    0x07: (8, 3, 24),   # 5HP far    published 9/3/26
    0x08: (4, 3, 6),    # 5LK        published 5/3/8
    0x0A: (5, 3, 20),   # 5MK near   published 6/3/22
    0x0B: (6, 4, 22),   # 5MK far    published 7/4/24
    0x0C: (9, 3, 26),   # 5HK        published 10/3/28
}


def _single_window_triples(char_id: int) -> dict[int, tuple[int, int, int]]:
    """first_box -> (startup, active, recovery), single-window blocks only.

    The bridge between `_anim_windows`' block-keyed output and the box-keyed
    anchor above. A box id reached by more than one block with DIFFERENT timing
    is dropped rather than resolved -- same rule `_anim_phases` applies, and for
    the same reason: picking the first silently is how a recovery of 12 gets
    published for a move whose real recovery is 24.
    """
    seen: dict[int, set[tuple[int, int, int]]] = {}
    for rec in _anim_windows(char_id).values():
        if len(rec["windows"]) != 1:
            continue
        trip = (rec["startup"], rec["windows"][0]["ticks"], rec["recovery"])
        seen.setdefault(rec["first_box"], set()).add(trip)
    return {b: next(iter(t)) for b, t in seen.items() if len(t) == 1}


def check_phases() -> int:
    """Audit the derived attack phases against the published Demitri data.

    MADE TO FAIL ONCE: perturbing 5HP far's recovery 24 -> 23 in
    PUBLISHED_DEMITRI reports FAIL and exits 1. A check that cannot fail reads
    exactly like a passing one (docs/measurement.md).
    """
    trips = _single_window_triples(0x01)
    wrong, missing = [], []
    for box, want in sorted(PUBLISHED_DEMITRI.items()):
        got = trips.get(box)
        if got is None:
            missing.append(box)
        elif got != want:
            wrong.append((box, want, got))

    for box, want, got in wrong:
        print(f"FAIL  box 0x{box:02X}  want {want[0]}/{want[1]}/{want[2]}  "
              f"got {got[0]}/{got[1]}/{got[2]}", file=sys.stderr)
    for box in missing:
        print(f"FAIL  box 0x{box:02X}  not derived at all "
              f"(no single-window block, or blocks disagree)", file=sys.stderr)

    ok = len(PUBLISHED_DEMITRI) - len(wrong) - len(missing)
    print(f"published Demitri anchors: {ok}/{len(PUBLISHED_DEMITRI)} exact, "
          f"{len(wrong)} wrong, {len(missing)} not derived")

    # A SECOND, INDEPENDENT LEG. The anchor above covers one character; this
    # covers all sixteen, and it is the check docs/wakeup-decoded.md #22
    # reports as 74/74. The two functions walk the same block separately and
    # only one of them segments, so agreement is not tautological.
    # BOUNDED AT NUM_ENTRIES. CHAR_NAMES comes from the CSS map and carries
    # slots past the 16 this ROM table holds; indexing it with those walked off
    # the end of the dump.
    agree = disagree = 0
    for cid in sorted(c for c in CHAR_NAMES if c < NUM_ENTRIES):
        try:
            phases = _anim_phases(cid)
        except RuntimeError as exc:
            print(f"FAIL  {CHAR_NAMES[cid]}: {exc}", file=sys.stderr)
            return 1
        trips = _single_window_triples(cid)
        for box, want in phases.items():
            got = trips.get(box)
            if got is None:
                continue          # multi-window or ambiguous; not this leg's business
            if got == want:
                agree += 1
            else:
                disagree += 1
                print(f"FAIL  {CHAR_NAMES[cid]} box 0x{box:02X}  "
                      f"_anim_phases {want}  _anim_windows {got}", file=sys.stderr)
    print(f"single-window agreement with _anim_phases: {agree} agree, "
          f"{disagree} disagree")

    if wrong or missing or disagree:
        return 1
    print("OK")
    return 0


def bit7_report(want: int | None) -> int:
    """Census of bit 7 in the move records' +0x08 / +0x09, all sixteen.

    WHAT IS ALREADY KNOWN, and is not re-derived here (docs/wakeup-decoded.md
    #23): bit 7 is set on 27 of 100 Morrigan records and 23 of 100 Demitri,
    clustered in the high box ids where specials and supers live. Morrigan's
    13-box super sums to 1552 permanent damage if every record applied, which no
    super deals -- and twelve of the thirteen carry 0x81/0x80 while only the last
    carries a plain 0x04/0x06.

    So it is NOT damage. The standing hypothesis is "does not damage on its own /
    continues the previous box", which would settle the hit-count question #22
    and #23 left open. That hypothesis is fitted to TWO characters, which is the
    exact shape of claim this project has had to retract before -- hence a census
    over all sixteen, and hence the contiguity check below, which is a PREDICTION
    the hypothesis makes rather than a restatement of it.

    IN-BOUNDS RECORDS ONLY, and that is load-bearing rather than tidy. A survey
    of "936 records" was once used to claim +0x0C/+0x0D/+0x19 are separable
    fields, then half-retracted when divergence climbed 6% -> 16% -> 32% with box
    id -- which is exactly what reading past each table's end looks like.
    attack_extent() is the bound, and it is derived per character.
    """
    ext = all_extents()
    print(f"{'char':11s} {'recs':>5s} {'bit7':>5s} {'pct':>5s}   first..last box id")
    totals = [0, 0]
    for cid in sorted(c for c in CHAR_NAMES if c < NUM_ENTRIES):
        if want is not None and cid != want:
            continue
        e = ext[cid]
        base, n = e["start"], e["extent"]
        raw = g.dump_data(base, base + n * 0x20)
        hits = []
        for slot in range(n):
            r = raw[slot * 0x20:(slot + 1) * 0x20]
            if len(r) < 0x20:
                break
            if (r[0x08] & 0x80) or (r[0x09] & 0x80):
                hits.append(slot)
        totals[0] += n
        totals[1] += len(hits)
        pct = (100.0 * len(hits) / n) if n else 0.0
        span = f"0x{hits[0]:02X}..0x{hits[-1]:02X}" if hits else "-"
        print(f"{CHAR_NAMES.get(cid, '?'):11s} {n:5d} {len(hits):5d} {pct:4.0f}%   {span}")
    if want is None and totals[0]:
        print(f"\n{'TOTAL':11s} {totals[0]:5d} {totals[1]:5d} "
              f"{100.0 * totals[1] / totals[0]:4.0f}%")

    # THE PREDICTION THE HYPOTHESIS MAKES, and the reason it can barely be
    # tested at all.
    #
    # If bit 7 means "continues the previous box", then inside a multi-box active
    # window every box except the LAST should carry it.
    #
    # ONLY WINDOWS THAT CARRY BIT 7 AT ALL ARE SCORED, and getting that wrong is
    # what this check taught. The first version scored every multi-box window and
    # reported 153 of 154 "against" -- which looked like a decisive refutation
    # and was nothing of the kind. Bit 7 is set on only 9% of records, so 151 of
    # those windows contained no bit-7 box anywhere: the pattern does not apply
    # to them, and counting them as evidence against it measures the check
    # rather than the game. A window where the hypothesis says nothing cannot
    # refute the hypothesis.
    #
    # What is left is the honest sample, and it is TINY.
    print("\nmulti-box windows -- does bit 7 mark all but the LAST box?")
    scored, all_but_last, all_boxes, other, inapplicable = 0, 0, 0, 0, 0
    rows = []
    for cid in sorted(c for c in CHAR_NAMES if c < NUM_ENTRIES):
        if want is not None and cid != want:
            continue
        e = ext[cid]
        base, n = e["start"], e["extent"]
        raw = g.dump_data(base, base + n * 0x20)

        def bit7(slot: int):
            if slot >= n:
                return None
            r = raw[slot * 0x20:(slot + 1) * 0x20]
            if len(r) < 0x20:
                return None
            return bool((r[0x08] & 0x80) or (r[0x09] & 0x80))

        for rec in _anim_windows(cid).values():
            for w in rec["windows"]:
                boxes = [b for b, _ in w["boxes"]]
                if len(boxes) < 2:
                    continue           # a single box cannot exhibit the pattern
                flags = [bit7(b) for b in boxes]
                if any(f is None for f in flags):
                    continue           # a box id outside this table's bounds
                if not any(flags):
                    inapplicable += 1  # says nothing either way
                    continue
                scored += 1
                if all(flags):
                    all_boxes += 1
                    verdict = "ALL boxes"
                elif all(flags[:-1]) and not flags[-1]:
                    all_but_last += 1
                    verdict = "all but last  <- as predicted"
                else:
                    other += 1
                    verdict = "neither"
                rows.append("  %-11s %-24s %-28s %s" % (
                    CHAR_NAMES.get(cid, "?"),
                    " ".join("0x%02X" % b for b in boxes),
                    " ".join("1" if f else "0" for f in flags),
                    verdict))

    for r in rows:
        print(r)
    print(f"\n  scored {scored}  |  all boxes {all_boxes}, all-but-last "
          f"{all_but_last}, neither {other}")
    print(f"  NOT scored: {inapplicable} multi-box windows carry no bit-7 box "
          f"anywhere, so the hypothesis says nothing about them")
    if scored < 10:
        print("\n  THE SAMPLE IS TOO SMALL TO SETTLE ANYTHING. That is itself the"
              "\n  result: across all sixteen characters the frame records offer"
              f"\n  only {scored} multi-box windows carrying bit 7, so no amount of"
              "\n  further ROM reading will decide this. It needs a move whose"
              "\n  real damage is known independently.")
    return 0


def phases_report(want: int | None) -> int:
    """Print every attack block's phases, keyed the way a live consumer sees it."""
    for cid in sorted(c for c in CHAR_NAMES if c < NUM_ENTRIES):
        if want is not None and cid != want:
            continue
        w = _anim_windows(cid)
        print(f"\n{CHAR_NAMES[cid]}  (0x{cid:02X})  {len(w)} attacking blocks")
        print(f"  {'block':10s} {'box':5s} {'start':6s} {'windows':28s} "
              f"{'gaps':10s} {'recov':6s} total")
        for pt, r in sorted(w.items()):
            wins = " ".join(
                "%d[%s]" % (x["ticks"],
                            ",".join("%02X" % b for b, _ in x["boxes"]))
                for x in r["windows"])
            print(f"  0x{pt:06X}   0x{r['first_box']:02X}  "
                  f"{r['startup']:<6d} {wins:28s} "
                  f"{str(r['gaps']):10s} {r['recovery']:<6d} {r['total']}")
    return 0

_CODE_FOR = {0: "BU", 1: "DE", 2: "GA", 3: "VI", 4: "ZA", 5: "MO", 6: "AN",
             7: "FE", 8: "BI", 9: "AU", 10: "SA", 11: "HZ", 12: "QB",
             13: "LE", 14: "LI", 15: "JE"}


def _pushback_hdr() -> list[int]:
    global _PB_HDR
    if _PB_HDR is None:
        _PB_HDR = g.dump_data(PUSHBACK_TABLE, PUSHBACK_TABLE + 0x20)
    return _PB_HDR


def render_lua() -> str:
    """Emit the move data Lua can't derive for itself.

    A LIVE `memory.read*` below 0x100000 returns the OPCODE view, not the
    data view -- measured, not assumed: scripts/probes/engine/verify_threshold_rom_read.lua
    reads Demitri's threshold table at 0x02FB40 in a running game and gets
    23475/44916/384 where the data view holds 28/32/36. So a Lua panel cannot
    read these tables itself, however much nicer that would be, and this
    generated mirror is the alternative.

    Only what cannot be read live goes here. Everything a script CAN reach at
    runtime -- the live +0x8C pointer, the record bytes it points at, distance,
    the renda fields -- stays a live read.
    """
    ext = all_extents()
    nf = near_far_thresholds()
    code_for = {i: c for i, c in enumerate(
        ["BU", "DE", "GA", "VI", "ZA", "MO", "AN", "FE",
         "BI", "AU", "SA", "HZ", "QB", "LE", "LI", "JE"])}

    L = [
        "--[[",
        "  GENERATED FILE -- do not edit by hand.",
        "  Regenerate with: python3 tools/box_tables_from_rom.py --lua",
        "",
        "  Move data that Lua cannot derive at runtime. A live memory.read*",
        "  below 0x100000 returns the OPCODE view of the program ROM, not the",
        "  DATA view, and these tables live there -- so reading them in-game",
        "  yields plausible garbage rather than an error.",
        "",
        "  Measured, not assumed. scripts/probes/engine/verify_threshold_rom_read.lua reads",
        "  Demitri's threshold table live and gets 23475/44916/384 where the",
        "  data view holds 28/32/36. Re-run it before ever trusting a live read",
        "  of this region again.",
        "",
        "  thresholds: distance in PIXELS below which the NEAR variant plays.",
        "  The dispatch compares strictly greater, so at exactly the threshold",
        "  you still get the near version. Order is LP MP HP LK MK HK.",
        "",
        "  Absent thresholds are an absence we decoded, not a gap: Anakaris and",
        "  Hyper Zabel have no proximity normals at all, and Zabel's only",
        "  proximity check is on his dash attack.",
        "]]",
        "",
        "return {",
        "  extents = {",
    ]
    for cid in sorted(ext):
        L.append(f"    [0x{cid:02X}] = {ext[cid]['extent']},"
                 f"   -- {CHAR_NAMES.get(cid, '?')}, table 0x{ext[cid]['start']:06X}")
    L.append("  },")
    L.append("")
    L.append("  thresholds = {")
    for cid in sorted(ext):
        rows = nf.get(cid, [])
        st = [r for r in rows if r.get("kind") == "standing"]
        da = [r for r in rows if r.get("kind") == "dash"]
        name = CHAR_NAMES.get(cid, "?")
        if len(st) >= 2:
            vals = list(st[0]["thresholds"]) + list(st[1]["thresholds"])
            extra = f"   -- {name}"
            if da:
                extra += f" (also a dash site at 0x{da[0]['site']:06X})"
            L.append(f"    [0x{cid:02X}] = {{ {', '.join(str(v) for v in vals)} }},{extra}")
        elif da:
            L.append(f"    -- {name}: dash attacks only, fused site "
                     f"0x{da[0]['site']:06X}, "
                     f"{'/'.join(str(x) for x in da[0]['thresholds'])}")
        else:
            L.append(f"    -- {name}: no proximity normals")
    L.append("  },")
    L.append("")
    L.append("  -- slot -> annotated move name, for the characters that have them.")
    L.append("  names = {")
    for cid in sorted(ext):
        names = record_names(cid)
        if not names:
            continue
        L.append(f"    [0x{cid:02X}] = {{   -- {CHAR_NAMES.get(cid, '?')}, "
                 f"{len(names)} named")
        for slot in sorted(names):
            safe = names[slot].replace('"', "'")
            L.append(f'      [0x{slot:02X}] = "{safe}",')
        L.append("    },")
    L.append("  },")
    L.append("")
    L.append("  -- PUSHBACK CURVES, decoded at 0x027DE4-0x027E04:")
    L.append("  --   curve = 0x0285DE + u16[0x0285DE + received_strength*2]")
    L.append("  --   each byte is that frame's pushback velocity, walked by")
    L.append("  --   Player.PUSHBACK_TIMER (0x164), and the run ENDS at the")
    L.append("  --   first NEGATIVE byte (the `bmi` at 0x027E04).")
    L.append("  --")
    L.append("  -- So remaining pushback frames = #curve - current index.")
    L.append("  --")
    L.append("  -- AND THAT IS THE WHOLE ANSWER. This comment used to warn about")
    L.append("  -- a further gap between the curve ending and the defender")
    L.append("  -- becoming actionable, 'measured (20/30/38), encoding UNKNOWN'.")
    L.append("  -- THERE IS NO SUCH GAP. docs/move-record-notes.md Phase 30")
    L.append("  -- settled it: the defender becomes actionable EXACTLY when the")
    L.append("  -- curve is exhausted, confirmed at the last stunned tick as")
    L.append("  -- index 11/16/20 against curve lengths 11/16/20, then 6/6")
    L.append("  -- across two defenders. The 20/30/38 figure was an artefact of")
    L.append("  -- the doubled clock (Phase 23) and should never have existed.")
    L.append("  -- Retracted here rather than deleted, because it sent a later")
    L.append("  -- session hunting a ROM encoding for a quantity that is not real.")
    L.append("  --")
    L.append("  -- ONE REAL CAVEAT REMAINS, and it is about WHEN not whether:")
    L.append("  -- the index sits PINNED at the full curve length until blockstun")
    L.append("  -- is nearly over, so `#curve - index` is exact only once the walk")
    L.append("  -- has started and must be withheld before that (Phase 31 measured")
    L.append("  -- +7 of overstatement from claiming it early).")
    L.append("  pushback_curves = {")
    for st in range(8):
        off = _u16(_pushback_hdr(), st * 2)
        cur = PUSHBACK_TABLE + off
        vals = []
        raw = g.dump_data(cur, cur + 0x100)
        for b in raw:
            if b > 127:
                break
            vals.append(b)
        L.append(f"    [{st}] = {{ {', '.join(str(v) for v in vals)} }},"
                 f"   -- {len(vals)} frames")
    L.append("  },")
    L.append("")
    L.append("  -- ATTACK RECOVERY IS NOT A MOVE-RECORD FIELD -- it is the sum")
    L.append("  -- of the animation's own frame durations after the last active")
    L.append("  -- frame. SetPlayerAnimation (0x015092) loads frame+0x00 into the")
    L.append("  -- frame timer, and frames carrying an attack slot at +0x0A are")
    L.append("  -- the active window. That is why seven strength-scaling fields")
    L.append("  -- were searched and none encoded recovery: wrong structure.")
    L.append("  --")
    L.append("  -- VALIDATED 9/9 against the published Demitri frame data:")
    L.append("  -- ACTIVE frames match EXACTLY, startup differs by a constant +1")
    L.append("  -- and recovery by +2 (counting conventions -- the input frame,")
    L.append("  -- and returning to neutral).")
    L.append("  --")
    L.append("  -- NO TABLE IS EMITTED, AND THAT IS NO LONGER A GAP.")
    L.append("  --")
    L.append("  -- The old reason was a missing end-of-animation rule:")
    L.append("  -- +0x17 == 0xFF truncated Demitri 5HP to 12 ticks of recovery")
    L.append("  -- against a real 24, and 553 moves at that accuracy would have")
    L.append("  -- been worse than none. That rule was FOUND -- the terminator")
    L.append("  -- is +0x01, where 0x40 loops back and its duration COUNTS and")
    L.append("  -- 0x80 stops and its duration does NOT (docs/wakeup-decoded.md")
    L.append("  -- #14). box_tables_from_rom.py --check-phases now reproduces")
    L.append("  -- all ten published Demitri anchors exactly.")
    L.append("  --")
    L.append("  -- The reason there is still no table is different and better:")
    L.append("  -- ANIMATION BLOCKS LIVE ABOVE 0x100000, so a live memory.read*")
    L.append("  -- gets the correct view of them and Lua can walk the block")
    L.append("  -- itself -- see scripts/state/anim-block.lua. The data-view")
    L.append("  -- trap that forces the tables above into this generated file")
    L.append("  -- simply does not apply, and a generated copy would be one more")
    L.append("  -- thing to keep in agreement with the game.")
    L.append("  --")
    L.append("  -- So this tool AUDITS the live walk rather than feeding it, and")
    L.append("  -- the two are independent readers of the same bytes.")
    L.append("}")
    return "\n".join(L) + "\n"


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--verify", action="store_true",
                    help="check derived values against live-captured ones; "
                         "exits non-zero on mismatch")
    ap.add_argument("--bounds", action="store_true",
                    help="where each attack table ENDS, with the evidence for "
                         "each bound")
    ap.add_argument("--inventory", action="store_true",
                    help="everything known about each character's moves: table, "
                         "extent, near/far thresholds, and every slot's data "
                         "with its annotated name where one exists")
    ap.add_argument("--lua", action="store_true",
                    help="regenerate scripts/state/move-data.lua -- extents, "
                         "thresholds and annotated slot names, which Lua "
                         "cannot read at runtime (see render_lua)")
    ap.add_argument("--phases", action="store_true",
                    help="every attack block's startup / active windows / gaps "
                         "/ recovery, keyed by BLOCK ADDRESS -- which is what a "
                         "live consumer holds (ANIM_FRAME_PTR), never a box id")
    ap.add_argument("--bit7", action="store_true",
                    help="census of bit 7 in the move records' +0x08/+0x09, "
                         "which is NOT damage and clusters where specials and "
                         "supers live; plus the contiguity prediction that "
                         "would settle the hit-count question")
    ap.add_argument("--check-phases", action="store_true",
                    help="audit those phases against the published Demitri "
                         "frame data and against _anim_phases; exits non-zero "
                         "on any disagreement")
    ap.add_argument("--json", metavar="FILE",
                    help="with --inventory, write machine-readable JSON instead")
    ap.add_argument("--char", help="only this character (hex id, or name like Demitri)")
    a = ap.parse_args()

    if a.verify:
        return verify()

    if a.check_phases:
        return check_phases()

    if a.bounds:
        return bounds_report()

    if a.lua:
        LUA_OUT.write_text(render_lua())
        print(f"wrote {LUA_OUT}")
        return 0

    want = None
    if a.char:
        try:
            want = int(a.char, 16)
        except ValueError:
            want = next((i for i, n in CHAR_NAMES.items()
                         if n.lower() == a.char.lower()), None)
            if want is None:
                print(f"error: unknown character {a.char!r}", file=sys.stderr)
                return 2

    if a.bit7:
        return bit7_report(want)

    if a.phases:
        return phases_report(want)

    if a.inventory:
        return inventory_report(want, a.json)

    print(f"{'char':11s} {'id':4s} {'directory':10s} "
          + " ".join(f"{n:9s}" for _, _, n in SLOTS))
    for char_id, b in sorted(all_boxes().items()):
        if want is not None and char_id != want:
            continue
        name = CHAR_NAMES.get(char_id, "?")
        row = " ".join(f"0x{b[n]:06X} " for _, _, n in SLOTS)
        star = " *" if char_id in LIVE_CONFIRMED else ""
        print(f"{name:11s} 0x{char_id:02X} 0x{b['directory']:06X}   {row}{star}")
    print("\n* attack table independently confirmed against a live player struct")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
