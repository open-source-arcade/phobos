#!/usr/bin/env python3
"""Summarise every handler of a jump-table dispatch, from ROM.

WHY THIS EXISTS
    The +0x140 recovery sub-state dispatch has 29 handlers. Four of them had
    ever been observed live (0, 2, 4, 10), because observing one means
    producing the game state that reaches it -- and for most of the 29 nobody
    knows what that state is. That is a circular problem: you cannot drive the
    game into a state you cannot name.

    The ROM is not circular. Every handler is right there, and what a handler
    WRITES is a strong signal of what it is for. So this reads all of them and
    reports, per case: the address, the extent, the subroutines it calls (named
    where the annotations name them), and the per-player fields it touches
    (named where memory-map.lua names them).

    That turns "4 of 29 observed" into a map, with live confirmation as the
    follow-up rather than the method.

NOT A DISASSEMBLER, and deliberately so. It decodes only the handful of
encodings that carry the signal -- (d16,An) reads/writes, bsr/jsr, and the
common immediate forms -- and skips everything else. A full decoder here would
be a worse m68k_english.py; this answers one question cheaply and says what it
skipped rather than pretending to completeness.

    tools/dispatch_map.py 0x0247FA              # the +0x140 sub-state table
    tools/dispatch_map.py 0x0247FA --offsets    # only field access, no calls
    tools/dispatch_map.py --list                # dispatches worth mapping
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import jump_tables as jt   # noqa: E402


def player_field_names() -> dict[int, str]:
    """Offset -> name, from memory-map.lua's Player table.

    Parsed rather than duplicated: memory-map.lua is authoritative (CLAUDE.md),
    and a second copy of these names here would be one more thing to drift.
    """
    root = Path(__file__).resolve().parent.parent
    src = (root / "scripts" / "state" / "memory-map.lua").read_text(errors="replace")
    # ONLY the Player table. Filtering the whole file by "value <= 0x3FF"
    # instead pulls in MemoryMap.System and the CSS tables, whose offsets
    # collide with real player fields - the first run of this labelled +0x118
    # as FRAMESKIP_FLAG (a System offset) and +0x026 as CHARSELECT_TIMER (a
    # select-screen one) inside a mid-match knockdown handler. Both are the
    # phase-dependent-address trap CLAUDE.md warns about, arriving via a lazy
    # parser rather than via a bad read.
    lines = src.splitlines()
    try:
        first = next(i for i, l in enumerate(lines) if l.startswith("MemoryMap.Player = {"))
    except StopIteration:
        return {}
    out: dict[int, str] = {}
    for line in lines[first + 1:]:
        if line.startswith("}"):
            break
        m = re.match(r"\s*([A-Z][A-Z0-9_]*)\s*=\s*(0x[0-9A-Fa-f]+),", line)
        if m:
            out.setdefault(int(m.group(2), 16), m.group(1))
    return out


# Encodings that carry the signal. Key is the opcode word; value is
# (description, where the displacement sits relative to the opcode).
REG_FORMS = {
    0x4A2E: ("tst.b", 2), 0x4A6E: ("tst.w", 2), 0x4AAE: ("tst.l", 2),
    0x422E: ("clr.b", 2), 0x426E: ("clr.w", 2),
    0x522E: ("addq.b #1", 2), 0x532E: ("subq.b #1", 2),
    0x542E: ("addq.b #2", 2), 0x552E: ("subq.b #2", 2),
    0x102E: ("move.b ->d0", 2), 0x122E: ("move.b ->d1", 2),
    0x1D40: ("move.b d0->", 2), 0x1D41: ("move.b d1->", 2),
    0x3D40: ("move.w d0->", 2), 0x302E: ("move.w ->d0", 2),
    0x2D40: ("move.l d0->", 2), 0x202E: ("move.l ->d0", 2),
}
IMM_FORMS = {
    0x1D7C: ("move.b #", 4), 0x3D7C: ("move.w #", 4),
    0x0C2E: ("cmpi.b #", 4), 0x082E: ("btst #", 4),
    0x08AE: ("bclr #", 4), 0x08EE: ("bset #", 4), 0x086E: ("bchg #", 4),
}
WRITES = {"clr.b", "clr.w", "addq.b #1", "subq.b #1", "addq.b #2", "subq.b #2",
          "move.b d0->", "move.b d1->", "move.w d0->", "move.l d0->",
          "move.b #", "move.w #", "bclr #", "bset #", "bchg #"}


def scan_handler(img: bytes, start: int, end: int, fields: dict[int, str],
                 ann: dict) -> dict:
    """What does this handler touch? Reads, writes and calls."""
    reads: list[tuple[int, str]] = []
    writes: list[tuple[int, str, int | None]] = []
    calls: list[int] = []
    i = start
    end = min(end, len(img) - 4)
    while i < end:
        op = (img[i] << 8) | img[i + 1]
        # bsr.w / jsr.l - the handler's collaborators
        if op == 0x6100 and i + 4 <= end:
            calls.append((i + 2 + jt.s16((img[i + 2] << 8) | img[i + 3])) & 0xFFFFFF)
            i += 4
            continue
        if op == 0x4EB9 and i + 6 <= end:
            calls.append(int.from_bytes(img[i + 2:i + 6], "big") & 0xFFFFFF)
            i += 6
            continue
        form = REG_FORMS.get(op) or IMM_FORMS.get(op)
        if form:
            name, back = form
            d = (img[i + back] << 8) | img[i + back + 1]
            if d <= 0x3FF:
                imm = ((img[i + 2] << 8) | img[i + 3]) if back == 4 else None
                if name in WRITES:
                    writes.append((d, name, imm))
                else:
                    reads.append((d, name))
            i += back + 2
            continue
        i += 2
    return {"reads": reads, "writes": writes, "calls": calls}


def fmt_field(off: int, fields: dict[int, str]) -> str:
    n = fields.get(off)
    return f"+0x{off:03X}" + (f" {n}" if n else "")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("dispatch", nargs="?", help="hex address of the jmp")
    ap.add_argument("--offsets", action="store_true", help="skip the call list")
    ap.add_argument("--list", action="store_true", help="list large dispatches")
    ap.add_argument("--min", type=int, default=12, help="with --list: min entries")
    a = ap.parse_args()

    img = jt.load_image()
    ann = jt.annotations()

    if a.list:
        rows = []
        for jmp_at, base in jt.find_dispatches(img):
            n = len(jt.resolve_table(img, base))
            if n >= a.min:
                rows.append((n, jmp_at, base))
        rows.sort(reverse=True)
        print(f"{len(rows)} dispatches with >= {a.min} entries")
        for n, jmp_at, base in rows[:40]:
            print(f"  jmp 0x{jmp_at:06X}  table 0x{base:06X}  {n:3d} entries  "
                  f"{jt.label_for(ann, jmp_at)}")
        return 0

    if not a.dispatch:
        ap.error("give a dispatch address, or --list")
    jmp_at = int(a.dispatch, 16)
    base = jt.table_base_for_jmp(img, jmp_at)
    if base is None:
        print(f"0x{jmp_at:06X} is not a pattern-1 dispatch")
        return 2

    targets = jt.resolve_table(img, base)  # bounded by first target; see resolve_table
    fields = player_field_names()
    ordered = sorted(set(targets))

    print(f"dispatch 0x{jmp_at:06X} -> table 0x{base:06X}, {len(targets)} entries")
    print("index = the SWITCH VALUE (what the dispatched-on byte holds), "
          "not the ordinal\n")

    for i, t in enumerate(targets):
        nxt = next((u for u in ordered if u > t), None)
        end = nxt if nxt else t + jt.MAX_HANDLER_SPAN
        info = scan_handler(img, t, end, fields, ann)
        dupe = [j for j, u in enumerate(targets) if u == t and j != i]
        tag = f"   (same handler as {', '.join(f'[{j*2:#04x}]' for j in dupe)})" if dupe else ""
        print(f"[{i*2:#04x}] 0x{t:06X}..{end:06X}  {end - t:4d} bytes{tag}")

        # Writes first: what a handler CHANGES is the strongest signal of what
        # it is for, and reads are mostly shared preamble.
        seen = []
        for off, kind, imm in info["writes"]:
            key = (off, kind)
            if key in seen:
                continue
            seen.append(key)
            v = f" = 0x{imm:X}" if imm is not None else ""
            print(f"        write {kind:<12} {fmt_field(off, fields)}{v}")
        if not seen:
            print("        (writes nothing to the player struct)")

        if not a.offsets and info["calls"]:
            named = []
            for c in dict.fromkeys(info["calls"]):
                lbl = jt.label_for(ann, c)
                named.append(f"0x{c:06X}" + (f" {lbl}" if lbl else ""))
            print(f"        calls {', '.join(named[:6])}"
                  + (" ..." if len(named) > 6 else ""))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
