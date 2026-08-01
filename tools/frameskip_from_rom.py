#!/usr/bin/env python3
"""Decode VSAV's frameskip pattern table from ROM, and audit the Lua copy.

Same shape as tools/css_grid_from_rom.py: read the authoritative table out
of the program image, compare it against the committed Lua module, and
optionally rewrite that module. Reads through tools/ghidra_rom.py, so
there are no hardcoded Ghidra paths and repeat runs hit the cache.

THE RULE (from the instructions at 0x008E4C, hand-decoded -- the Ghidra
annotation's prose is close but says "% 31" where the instruction is
ANDI.W #$001F, i.e. mod 32; see the Lua module's header for why the
difference matters):

    8E4C  MOVE.B (A5+$0116),D0     D0 = game_speed   (0xFF8116)
    8E50  ANDI.W #$000F,D0         masked to 0-15    -> 16 entries
    8E54  LSL.W  #2,D0             x4                -> longword table
    8E56  MOVE.L (PC,D0.W,$14),D0  base 0x8E58+0x14  =  0x8E6C
    8E5A  MOVE.B (A5+$0081),D1     D1 = frame counter (0xFF8081)
    8E5E  ANDI.W #$001F,D1         masked to 0-31    -> mod 32
    8E62  BTST   D1,D0
    8E66  ST     (A5+$0118)        0xFF8118 = 0xFF   -> skip

USAGE
    tools/frameskip_from_rom.py            # decode + audit the Lua module
    tools/frameskip_from_rom.py --write    # regenerate the Lua module
    tools/frameskip_from_rom.py --speed 8  # explain one speed in detail
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from ghidra_rom import dump, u32, GhidraNotFound  # noqa: E402

BASE = 0x8E6C
COUNT = 16                 # ANDI.W #$000F on the speed
CYCLE = 32                 # ANDI.W #$001F on the frame counter
LUA = Path(__file__).resolve().parent.parent / "scripts" / "state" / "frameskip.lua"


def read_table(refresh: bool = False) -> list[int]:
    # view="code": this table is read PC-relative (0x008E56
    # MOVE.L 0x8E6C(PC,D0.W)), so it decrypts along with the
    # instruction that fetches it -- the opcode view is correct here.
    b = dump(BASE, BASE + COUNT * 4, refresh=refresh, view="code")
    return [u32(b, BASE, BASE + i * 4) for i in range(COUNT)]


def bits(pattern: int) -> list[int]:
    return [i for i in range(CYCLE) if (pattern >> i) & 1]


def describe(pattern: int) -> str:
    on = bits(pattern)
    if not on:
        return "never skip (every tick drawn)"
    if len(on) == 1:
        return f"run {CYCLE - 1} skip 1"
    gaps = {on[i + 1] - on[i] for i in range(len(on) - 1)}
    if len(gaps) == 1:
        gap = gaps.pop()
        return f"run {gap - 1} skip 1"
    return f"{len(on)} of {CYCLE}, unevenly spread"


def rates(pattern: int) -> tuple[float, float | None]:
    """(per-tick skip rate, per-DRAWN-frame rate of a +2 logic jump).

    These have different denominators and confusing them is the single
    easiest mistake here: at "turbo 3" the per-tick rate is 1/4 = 0.250
    while a probe sampling once per drawn frame sees 1/3 = 0.333.
    """
    skips = len(bits(pattern))
    drawn = CYCLE - skips
    return skips / CYCLE, (skips / drawn if drawn else None)


def render_lua(table: list[int]) -> str:
    rows = []
    for i, p in enumerate(table):
        note = describe(p)
        if i == 8:
            note += '   <- "turbo 3"'
        rows.append(f"  [{i}]{'' if i > 9 else ' '} = 0x{p:08X},   -- {note}")
    return "\n".join(rows)


def audit(table: list[int]) -> int:
    if not LUA.exists():
        print(f"missing {LUA}", file=sys.stderr)
        return 1
    text = LUA.read_text()
    found = {int(m.group(1)): int(m.group(2), 16)
             for m in re.finditer(r"\[(\d+)\]\s*=\s*(0x[0-9A-Fa-f]{8})", text)}
    bad = 0
    for i, p in enumerate(table):
        got = found.get(i)
        if got is None:
            print(f"  MISSING [{i}] -- ROM has 0x{p:08X}")
            bad += 1
        elif got != p:
            print(f"  DIFFERS [{i}] lua 0x{got:08X} != rom 0x{p:08X}")
            bad += 1
    extra = set(found) - set(range(len(table)))
    for i in sorted(extra):
        print(f"  EXTRA   [{i}] in lua, not in rom")
        bad += 1
    if bad == 0:
        print(f"scripts/state/frameskip.lua matches ROM ({len(table)}/{len(table)} entries)")
    return 1 if bad else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--write", action="store_true", help="rewrite the Lua table")
    ap.add_argument("--refresh", action="store_true", help="ignore the dump cache")
    ap.add_argument("--speed", type=int, help="explain one speed in detail")
    a = ap.parse_args()

    try:
        table = read_table(refresh=a.refresh)
    except GhidraNotFound as e:
        print(f"error: {e}", file=sys.stderr)
        return 2

    if a.speed is not None:
        p = table[a.speed % COUNT]
        per_tick, per_drawn = rates(p)
        on = bits(p)
        print(f"speed {a.speed}  ->  0x{BASE + (a.speed % COUNT) * 4:04X}  "
              f"pattern 0x{p:08X}")
        print(f"  cadence          : {describe(p)}")
        print(f"  skipped ticks    : {on if on else 'none'}")
        print(f"  per-tick skip    : {per_tick:.3f}")
        print(f"  per-drawn-frame  : "
              f"{'n/a' if per_drawn is None else f'{per_drawn:.3f}'}"
              "   (rate a once-per-drawn-frame probe observes)")
        return 0

    print(f"frameskip pattern table  ROM 0x{BASE:04X}, {COUNT} longwords\n")
    print("speed  addr    pattern     skip/32  per-tick  per-drawn  cadence")
    for i, p in enumerate(table):
        per_tick, per_drawn = rates(p)
        pd = "  n/a  " if per_drawn is None else f"{per_drawn:7.3f}"
        print(f"  {i:2d}   0x{BASE + i * 4:04X}  0x{p:08X}  {len(bits(p)):2d}/32   "
              f"{per_tick:7.3f}  {pd}   {describe(p)}")
    print()

    if a.write:
        text = LUA.read_text()
        new = re.sub(r"(Frameskip\.PATTERNS = \{\n).*?(\n\})",
                     lambda m: m.group(1) + render_lua(table) + m.group(2),
                     text, flags=re.S)
        LUA.write_text(new)
        print(f"wrote {LUA}")
        return 0
    return audit(table)


if __name__ == "__main__":
    raise SystemExit(main())
