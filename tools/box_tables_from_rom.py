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
    return 1 if bad else 0


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--verify", action="store_true",
                    help="check derived values against live-captured ones; "
                         "exits non-zero on mismatch")
    ap.add_argument("--char", help="only this character (hex id, or name like Demitri)")
    a = ap.parse_args()

    if a.verify:
        return verify()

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
