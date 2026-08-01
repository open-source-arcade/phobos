#!/usr/bin/env python3
"""Check committed disassembly against the ROM, and pseudocode against the disassembly.

WHY THIS EXISTS
---------------
docs/game-loop/ holds pseudocode and docs/dasm/ holds the commented listings it
was derived from. A prose cross-reference between them ("see block 2") rots
silently: an address gets typo'd, a listing gets hand-edited, a claim outlives
the instruction it was about, and nothing anywhere notices.

The listings contain a byte column, which makes them a FALSIFIABLE claim rather
than a note:

    0x048612  b26e0130       cmp.w   0x130(a6), d1

That says bytes B2 6E 01 30 are at 0x048612. Either they are or they are not.
This checks every such line against the program image, so the docs cannot drift
from the ROM without the check going red.

It also reports which addresses the pseudocode cites that have no listing --
coverage, not correctness, but it is how you find the parts of the loop that
were modelled without ever being read.

    python3 tools/verify_dasm.py             # report
    python3 tools/verify_dasm.py --check     # exit 1 on any mismatch (CI shape)

WHICH IMAGE
-----------
The TRUE (decrypted) image, via ghidra_rom.dump(). These are instructions.
Below 0x100000 the data view is different bytes entirely and would disagree on
essentially every line -- which is itself a useful thing for this to catch.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import ghidra_rom as g

REPO = Path(__file__).resolve().parent.parent
DASM_DIR = REPO / "docs" / "dasm"
PSEUDO_DIR = REPO / "docs" / "game-loop"

# "0x048612  b26e0130   cmp.w ..." -- address, then an even-length hex blob.
# The mnemonic is deliberately not parsed: this checks the BYTES, which is the
# part that can be objectively wrong. Disassembling them is m68k_english's job.
LISTING = re.compile(r"^\s*(0x[0-9A-Fa-f]{6})\s+([0-9a-f]{4,})\s", re.M)

# An address cited in prose or a pseudocode comment.
#
# Requires 5-6 hex digits, which is the convention these docs use for program
# addresses (0x027E86, 0x08E0C). A looser rule counts hex VALUES as addresses:
# the first version matched 4-digit literals and duly reported the extension
# word 0x1018 and the struct offset 0x11A4 as uncovered code. Coverage numbers
# that count noise are worse than no coverage number, because they never reach
# zero and so stop being read.
CITED = re.compile(r"0x([0-9A-Fa-f]{5,6})\b")

PROGRAM_ROM = (0x000000, 0x400000)


def _in_rom(a: int) -> bool:
    return PROGRAM_ROM[0] <= a < PROGRAM_ROM[1]


def check_listings() -> tuple[int, int, list[str]]:
    """Every byte-column line in docs/dasm/ must match the program image."""
    ok = bad = 0
    problems: list[str] = []
    for path in sorted(DASM_DIR.glob("*.asm")):
        text = path.read_text()
        for m in LISTING.finditer(text):
            addr = int(m.group(1), 16)
            want = bytes.fromhex(m.group(2))
            if not _in_rom(addr):
                problems.append(f"{path.name}: 0x{addr:06X} is outside the program ROM")
                bad += 1
                continue
            got = bytes(g.dump(addr, addr + len(want), view="code"))
            if got == want:
                ok += 1
            else:
                bad += 1
                problems.append(
                    f"{path.name}: 0x{addr:06X} claims {want.hex()} "
                    f"but the ROM has {got.hex()}")
    return ok, bad, problems


def coverage() -> tuple[set[int], set[int]]:
    """(addresses cited by pseudocode, addresses that have a listing)."""
    listed = set()
    for path in DASM_DIR.glob("*.asm"):
        for m in LISTING.finditer(path.read_text()):
            listed.add(int(m.group(1), 16))

    cited = set()
    for path in PSEUDO_DIR.glob("*"):
        if path.suffix not in (".c", ".h"):
            continue
        for m in CITED.finditer(path.read_text()):
            a = int(m.group(1), 16)
            # Skip small numbers: struct offsets (+0x1C) and RAM (0xFF....)
            # are not program-ROM addresses and citing them is not a gap.
            if 0x001000 <= a < 0x400000:
                cited.add(a)
    return cited, listed


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true",
                    help="exit non-zero on any mismatch, for CI")
    a = ap.parse_args()

    ok, bad, problems = check_listings()
    print(f"listings: {ok} byte-accurate, {bad} wrong "
          f"({len(list(DASM_DIR.glob('*.asm')))} file(s))")
    for p in problems:
        print(f"  MISMATCH {p}")

    cited, listed = coverage()
    covered = cited & listed
    print(f"\npseudocode cites {len(cited)} program-ROM addresses; "
          f"{len(covered)} have a committed listing")
    missing = sorted(cited - listed)
    if missing:
        print("  modelled but never disassembled here "
              "(coverage, not an error):")
        for x in missing[:12]:
            print(f"    0x{x:06X}")
        if len(missing) > 12:
            print(f"    ... and {len(missing) - 12} more")

    if a.check and bad:
        print(f"\nFAIL: {bad} listing line(s) disagree with the ROM.", file=sys.stderr)
        return 1
    if a.check:
        print("\nOK: every committed listing line matches the ROM.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
