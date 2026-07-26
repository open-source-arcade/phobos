#!/usr/bin/env python3
"""Decode the ROM's character-select movement table; audit or regenerate the map.

The ROM structures (annotations + this decode):

  0x0211D4  char_sel_direction_id_map: 16 bytes indexed by the joystick's
            direction bits (right=1 left=2 down=4 up=8). Cardinals map to
            ids 0-3, the four DIAGONALS to ids 4-7, invalid combos to 0xFF.
  0x0211E4  character_select_neighbors: 16 slots x 8 direction-ids, one
            byte per entry = the slot the cursor lands on. "Doesn't move"
            is encoded as a SELF-LOOP (0x0B+down -> 0x0B: the randomizer
            box has no southern neighbor; 0x0F+up likewise). A second,
            byte-identical 128-byte copy follows at 0x021264 -- one table
            per player.

Input is the byte dump produced by tools/ghidra/DumpBytes.py:

  analyzeHeadless <projloc> vsavj -process -readOnly -noanalysis \\
    -scriptPath tools/ghidra -postScript DumpBytes.py 21184 212E4 <dump.json>
  tools/css_grid_from_rom.py <dump.json>            # audit vs the map
  tools/css_grid_from_rom.py <dump.json> --write    # regenerate the map

The audit checks every edge the walkers learned empirically against the
ROM's table; --write regenerates dev-scripts/css_grid_map.lua complete
(Gallon included, zero taps spent), cardinals only -- that is what the
walkers can press -- with self-loops kept so exploration knows those
directions are settled rather than unknown.
"""

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from css_grid_from_streams import DIRECTIONS, load_map, render_map  # noqa: E402

DIR_MAP_ADDR = 0x0211D4
NEIGHBORS_ADDR = 0x0211E4
NEIGHBORS_COPY_ADDR = 0x021264
DIR_BITS = {"right": 1, "left": 2, "down": 4, "up": 8}
DIAGONALS = {"down+right": 5, "down+left": 6, "up+right": 9, "up+left": 10}


def decode(dump):
    base, data = dump["start"], dump["bytes"]

    def at(addr, n):
        return data[addr - base: addr - base + n]

    dir_ids = at(DIR_MAP_ADDR, 16)
    table = at(NEIGHBORS_ADDR, 128)
    copy = at(NEIGHBORS_COPY_ADDR, 128)

    def neighbors_for(bits):
        did = dir_ids[bits]
        if did == 0xFF:
            sys.exit(f"direction bits {bits:#x} map to 0xFF -- decode is wrong, stopping")
        return {slot: table[slot * 8 + did] for slot in range(16)}

    cardinal = {d: neighbors_for(b) for d, b in DIR_BITS.items()}
    diagonal = {d: neighbors_for(b) for d, b in DIAGONALS.items()}
    return cardinal, diagonal, table == copy


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("dump", help="JSON from tools/ghidra/DumpBytes.py (0x21184-0x212E4)")
    ap.add_argument("--map", default="scripts/state/css-grid-map.lua")
    ap.add_argument("--write", action="store_true",
                    help="regenerate --map from the ROM table (cardinals, self-loops kept)")
    args = ap.parse_args()

    dump = json.loads(Path(args.dump).read_text())
    cardinal, diagonal, copies_match = decode(dump)

    print(f"per-player table copies identical: {copies_match}")
    selfloops = [(s, d) for d in DIRECTIONS for s in range(16) if cardinal[d][s] == s]
    print("self-loops (ROM's 'does not move'): "
          + ", ".join(f"0x{s:02X}+{d}" for s, d in selfloops))

    # Audit: every empirically learned edge must agree with the ROM.
    learned = load_map(Path(args.map))
    agree, disagree = 0, []
    for (slot, d), to in sorted(learned.items()):
        rom_to = cardinal[d][slot]
        if rom_to == to:
            agree += 1
        else:
            disagree.append(f"  0x{slot:02X}+{d}: learned 0x{to:02X}, ROM says 0x{rom_to:02X}")
    print(f"audit vs {args.map}: {agree}/{len(learned)} learned edge(s) confirmed by ROM")
    for line in disagree:
        print("DISAGREE" + line)

    print("diagonals (ids 4-7, walkers don't use these yet):")
    for d in DIAGONALS:
        row = " ".join(f"{cardinal and diagonal[d][s]:02X}" for s in range(16))
        print(f"  {d:<11} {row}")

    if args.write:
        edges = {(s, d): cardinal[d][s] for d in DIRECTIONS for s in range(16)}
        text = render_map(edges).replace(
            "-- Written by scripts/state/css-grid.lua; edit by running a walker, not by hand.",
            "-- Extracted from ROM 0x0211E4 (character_select_neighbors) by\n"
            "-- tools/css_grid_from_rom.py; self-loops are the ROM's 'does not move'.\n"
            "-- Walkers only confirm this now -- a GRID CHANGED in any run log or a\n"
            "-- conflict from tools/css_grid_from_streams.py is a real finding.")
        Path(args.map).write_text(text)
        print(f"wrote {args.map}: {len(edges)} edge(s) (16 slots x 4 directions)")

    return 1 if disagree else 0


if __name__ == "__main__":
    sys.exit(main())
