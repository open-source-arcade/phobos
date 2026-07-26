#!/usr/bin/env python3
"""Rebuild or audit the CSS grid map from css.move observation streams.

The walkers stream every tap outcome as NDJSON (scripts/dev/streams.lua):

    {"f":141,"run":"css_pick_both-...","t":"css.move",
     "d":{"p":1,"from":1,"dir":"down","to":6,"moved":true}}

This reducer distills those raw observations back into the committed map
(dev-scripts/css_grid_map.lua) -- the same split as annotations vs the
memory map: streams are evidence, the map is knowledge.

    # audit: does the committed map agree with all accumulated evidence?
    tools/css_grid_from_streams.py dev-scripts/*.ndjson

    # rebuild: write a map distilled from evidence (merging onto --map)
    tools/css_grid_from_streams.py dev-scripts/*.ndjson --write

Exit status 1 on any conflict (an observation that lands somewhere the map
or an earlier observation disagrees with) so CI-style use fails loudly.
"""

import argparse
import json
import re
import sys
from pathlib import Path

DIRECTIONS = ["right", "down", "left", "up"]  # css-grid.lua serialization order

MAP_LINE = re.compile(r"\[0x([0-9A-Fa-f]{2})\]\s*=\s*{([^}]*)}")
MAP_EDGE = re.compile(r"(right|down|left|up)\s*=\s*0x([0-9A-Fa-f]{2})")


def load_map(path: Path) -> dict:
    """Parse css-grid.lua's serialization: [0x01] = { right = 0x03, ... },"""
    edges = {}
    if not path.exists():
        return edges
    for slot_hex, body in MAP_LINE.findall(path.read_text()):
        slot = int(slot_hex, 16)
        for dir_name, to_hex in MAP_EDGE.findall(body):
            edges[(slot, dir_name)] = int(to_hex, 16)
    return edges


def load_stream_edges(paths):
    """Yield (key, to, provenance) for every moved css.move record, in order."""
    for path in paths:
        for lineno, line in enumerate(Path(path).read_text().splitlines(), 1):
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                print(f"! {path}:{lineno}: unparseable line skipped", file=sys.stderr)
                continue
            if rec.get("t") != "css.move":
                continue
            d = rec.get("d", {})
            if not d.get("moved"):
                continue  # misses are session noise, never map material
            yield ((d["from"], d["dir"]), d["to"],
                   f"{path}:{lineno} (run {rec.get('run', '?')}, frame {rec.get('f', '?')})")


def render_map(edges: dict) -> str:
    lines = [
        "-- Learned CSS cursor grid: slot + direction -> slot.",
        "-- Written by scripts/state/css-grid.lua; edit by running a walker, not by hand.",
        "return {",
    ]
    for slot in sorted({s for s, _ in edges}):
        parts = [f"{d} = 0x{edges[(slot, d)]:02X}"
                 for d in DIRECTIONS if (slot, d) in edges]
        lines.append(f"  [0x{slot:02X}] = {{ {', '.join(parts)} }},")
    lines.append("}")
    return "\n".join(lines) + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("streams", nargs="+", help="NDJSON stream files")
    ap.add_argument("--map", default="scripts/state/css-grid-map.lua",
                    help="committed map to audit against / merge onto")
    ap.add_argument("--write", action="store_true",
                    help="rewrite --map from map+evidence instead of just auditing")
    args = ap.parse_args()

    known = load_map(Path(args.map))
    merged = dict(known)
    new, confirmed, conflicts = [], 0, []

    for key, to, where in load_stream_edges(args.streams):
        prior = merged.get(key)
        if prior is None:
            merged[key] = to
            new.append((key, to, where))
        elif prior == to:
            confirmed += 1
        else:
            conflicts.append((key, prior, to, where))
            merged[key] = to  # later evidence wins, but the conflict is the headline

    slot, out = "0x%02X", sys.stdout
    print(f"map {args.map}: {len(known)} edge(s); evidence: "
          f"{confirmed} confirmation(s), {len(new)} new, {len(conflicts)} conflict(s)")
    for (frm, d), to, where in new:
        print(f"  new       {slot % frm}+{d} -> {slot % to}   [{where}]")
    for (frm, d), prior, to, where in conflicts:
        print(f"  CONFLICT  {slot % frm}+{d}: map said {slot % prior}, "
              f"observed {slot % to}   [{where}]")

    if args.write:
        Path(args.map).write_text(render_map(merged))
        print(f"wrote {args.map}: {len(merged)} edge(s)")

    return 1 if conflicts else 0


if __name__ == "__main__":
    sys.exit(main())
