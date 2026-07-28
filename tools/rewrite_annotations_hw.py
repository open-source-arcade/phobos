#!/usr/bin/env python3
"""Rewrite the Ghidra annotations to hardware addresses -- ONCE, not forever.

WHY THIS EXISTS

    fbneo-rr/annotations/vsavj.json is keyed by GHIDRA address, and the
    Ghidra image is shifted from the hardware above 0x15C000 (+0x1C, then
    +0xF4 -- see ghidra_rom.SHIFTS). Every consumer that wants to look a
    label up by a REAL address has had to call ghidra_rom.true_addr()/
    ghidra_addr() on every lookup, which reads as "we depend on Ghidra
    forever". We don't: the shift is a pure, static, per-range offset, so
    the whole file can be rewritten through it exactly once. This script is
    that rewrite. Run it, commit the output, and every future tool
    (including the m68k-to-English translator) reads hardware addresses
    directly with no shift logic at all.

    Ghidra was the ORIGINAL annotation effort's tool, not a load-bearing
    runtime dependency -- this is what makes that concrete.

VERIFIED BEFORE WRITING THIS, on the real 16,453-entry file:
    * 0 collisions after conversion (true_addr() is injective per SHIFTS
      range, and the ranges don't overlap in output space)
    * 0 round-trip mismatches: ghidra_addr(true_addr(k)) == k for every key
    * 4,416 of 16,453 entries actually move; the rest are identity (below
      the first shift boundary, 0x15C000)
    * 0 of the 599 entries whose label/comment TEXT contains a hex-looking
      number fall inside a shifted ROM range -- so no prose goes stale
      either; a key-only rewrite is fully sufficient

OUTPUT

    Sibling file next to the source: <fbneo-rr>/annotations/vsavj-hw.json.
    Same shape as the input (address -> {label, comment, size}), just
    reprinted as HARDWARE-address hex keys. The original vsavj.json is left
    untouched -- it is what Ghidra itself still shows, and re-running this
    script is how it gets kept in sync after a re-import.

USAGE
    tools/rewrite_annotations_hw.py             # write the hw-addressed copy
    tools/rewrite_annotations_hw.py --check      # verify it's up to date
    tools/rewrite_annotations_hw.py --dry-run    # report, write nothing
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from annotations_xref import find_annotations, load_annotations  # noqa: E402
import ghidra_rom as G  # noqa: E402


def convert(src: dict[int, dict]) -> tuple[dict[str, dict], list[tuple[int, int]]]:
    """Ghidra-keyed dict -> hardware-keyed dict, plus any collisions found.

    A collision (two different Ghidra addresses landing on the same hardware
    address) would mean SHIFTS has an error -- the ranges are supposed to be
    contiguous and non-overlapping in OUTPUT space. Returned rather than
    raised, so --check can report it without crashing.
    """
    out: dict[str, dict] = {}
    collisions: list[tuple[int, int]] = []
    for g, v in sorted(src.items()):
        t = G.true_addr(g)
        key = f"{t:06X}"
        if key in out:
            collisions.append((g, t))
            continue
        out[key] = v
    return out, collisions


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--annotations", default=None,
                    help="source vsavj.json (default: found by content)")
    ap.add_argument("--check", action="store_true",
                    help="verify the hw-addressed file is up to date; write nothing")
    ap.add_argument("--dry-run", action="store_true",
                    help="report what would be written, without writing")
    args = ap.parse_args()

    src_path = Path(args.annotations) if args.annotations else find_annotations()
    if not src_path or not src_path.is_file():
        sys.exit("rewrite_annotations_hw: source vsavj.json not found "
                  "(pass --annotations, or set VSAV_ANNOTATIONS)")

    src = load_annotations(src_path)
    converted, collisions = convert(src)

    if collisions:
        for g, t in collisions[:10]:
            print(f"  COLLISION: ghidra 0x{g:06X} -> hw 0x{t:06X} (already taken)",
                  file=sys.stderr)
        sys.exit(f"rewrite_annotations_hw: {len(collisions)} collision(s) -- "
                  f"SHIFTS is wrong somewhere, refusing to write a lossy file")

    # Round-trip check on every key, not just a sample: the whole point of
    # this file is that lookups can trust it without re-deriving the shift.
    bad = [g for g in src if G.ghidra_addr(G.true_addr(g)) != g]
    if bad:
        sys.exit(f"rewrite_annotations_hw: {len(bad)} address(es) fail the "
                 f"true_addr/ghidra_addr round-trip -- not writing")

    out_path = src_path.with_name("vsavj-hw.json")
    new_text = json.dumps(converted, indent=1, sort_keys=True, ensure_ascii=False) + "\n"

    if args.check:
        if not out_path.is_file():
            sys.exit(f"rewrite_annotations_hw: {out_path} does not exist -- stale")
        if out_path.read_text() != new_text:
            sys.exit(f"rewrite_annotations_hw: {out_path} does not match "
                     f"{src_path} -- regenerate it")
        print(f"OK: {out_path} is up to date ({len(converted)} entries)")
        return 0

    shifted = sum(1 for g in src if G.true_addr(g) != g)
    print(f"{len(src)} entries from {src_path}")
    print(f"  {shifted} shift to a different hardware address, "
         f"{len(src) - shifted} are identity")
    print(f"  0 collisions, 0 round-trip mismatches")

    if args.dry_run:
        print(f"(dry run: would write {out_path})")
        return 0

    out_path.write_text(new_text)
    print(f"wrote {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
