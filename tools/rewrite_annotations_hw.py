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
import re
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


OVERLAY_PATH = Path(__file__).resolve().parent.parent / "annotations-overlay.json"
MEMORY_MAP   = Path(__file__).resolve().parent.parent / "scripts" / "state" / "memory-map.lua"


def player_offsets() -> dict[int, str]:
    """Player-struct offset -> field name(s), read from the authoritative map.

    Parsed, never restated: memory-map.lua owns these, and a second copy here
    would drift exactly the way the duplicated char_id table did.

    ALL claimants are rendered, joined by " / ", NOT the first one. An earlier
    version took first-wins and produced "+0x26 (CHARSELECT_TIMER)" inside a
    roll handler, where that byte is the DOWN_TIMER -- the same address means
    different things in different phases, and picking one silently asserts a
    phase the comment never claimed. That is the exact trap CLAUDE.md warns
    about, reproduced by the tool meant to make things clearer.
    """
    names: dict[int, list[str]] = {}
    if not MEMORY_MAP.is_file():
        return {}
    in_player = False
    for line in MEMORY_MAP.read_text(encoding="utf-8", errors="replace").splitlines():
        if re.match(r"\s*(MemoryMap\.)?Player\s*=\s*{", line):
            in_player = True
            continue
        if in_player and re.match(r"\s*}", line):
            break
        if in_player:
            m = re.match(r"\s*([A-Z][A-Z0-9_]*)\s*=\s*(0x[0-9A-Fa-f]+)\s*,", line)
            if m:
                names.setdefault(int(m.group(2), 16), []).append(m.group(1))
    return {off: " / ".join(v) for off, v in names.items()}


def interpolate(text: str, labels: dict[int, str], offsets: dict[int, str]) -> str:
    """Annotate raw hex in a comment with the friendly name it refers to.

        "+0x26 counts down"        -> "+0x26 (DOWN_TIMER) counts down"
        "through 0x0BD47A"         -> "through 0x0BD47A (Roll_Handlers)"

    The SOURCE json keeps the bare hex -- it stays machine-readable and
    diffable, and a renamed field does not require touching every comment.
    Expansion happens here, on the way into the debugger's view.

    Skips anything already followed by a parenthesis, so re-running is a
    no-op rather than nesting "(X) (X)".
    """
    def sub_addr(m: re.Match) -> str:
        raw, tail = m.group(0), text[m.end():m.end() + 2]
        if tail.startswith(" ("):
            return raw
        name = labels.get(int(m.group(1), 16))
        return f"{raw} ({name})" if name else raw

    def sub_off(m: re.Match) -> str:
        raw = m.group(0)
        if text[m.end():m.end() + 2].startswith(" ("):
            return raw
        name = offsets.get(int(m.group(1), 16))
        if not name:
            return raw
        # Don't echo a name the sentence just used: "MOVE_SUBSTATE (+0x140)"
        # should not become "MOVE_SUBSTATE (+0x140 (MOVE_SUBSTATE))".
        before = text[max(0, m.start() - 40):m.start()]
        if any(n and n in before for n in name.split(" / ")):
            return raw
        return f"{raw} ({name})"

    text = re.sub(r"\b(0x[0-9A-Fa-f]{5,6})\b", sub_addr, text)
    return re.sub(r"\+(0x[0-9A-Fa-f]{1,3})\b", sub_off, text)


def show_tables() -> int:
    """Render every overlay table from its DECLARED shape. No emulator.

    The shape (stride, count, index, element, view) lives beside the name in the
    overlay, so a reader never has to re-derive how to walk a table -- which is
    where this project has lost the most time. The `view` is part of the shape
    on purpose: below 0x100000 the code and data images are different bytes, and
    the wrong one returns plausible numbers rather than an error.
    """
    if not OVERLAY_PATH.is_file():
        return 0
    overlay = json.loads(OVERLAY_PATH.read_text(encoding="utf-8"))
    overlay.pop("_README", None)

    n = 0
    for key in sorted(overlay, key=lambda k: int(k, 16)):
        e = overlay[key]
        t = e.get("table")
        if not t:
            continue
        n += 1
        base, stride, count = int(key, 16), t["stride"], t["count"]
        raw = bytes(G.dump_data(base, base + stride * count) if t.get("view") == "data"
                    else G.dump(base, base + stride * count, view="code"))
        print(f"\n{key}  {e['label']}   [{t.get('view','code')} view]")
        print(f"  indexed by {t['index_by']}, {count} x {t['element']}")
        if t.get("note"):
            print(f"  {t['note']}")
        vals = []
        for i in range(count):
            chunk = raw[i * stride:(i + 1) * stride]
            vals.append(str(int.from_bytes(chunk, "big")) if stride == 1
                        else f"0x{int.from_bytes(chunk, 'big'):06X}")
        per = 24 if stride == 1 else 8
        for i in range(0, count, per):
            print(f"   [{i:3d}] " + " ".join(f"{v:>3}" if stride == 1 else f"{v:>9}"
                                             for v in vals[i:i + per]))
    print(f"\n{n} table(s) rendered from declared shape")
    return 0


def verify_overlay(show: bool = True) -> int:
    """Check every overlay claim against the ROM. NO EMULATOR REQUIRED.

    Each entry carries a `verify` block -- the bytes that should be at its
    address, and which image view to read them from. That turns provenance from
    a citation into something executable: a claim that has silently stopped
    being true about this ROM fails here instead of being read out of the
    debugger as fact.

    It cannot prove a NAME is apt -- only that the address still holds the code
    or data the name was chosen for. That is the cheap half, and it is the half
    that rots: addresses get transcribed wrong, and a table can be read through
    the wrong image view and yield plausible bytes either way.

    Doubles as the viewer: prints label, status and source per entry.
    """
    if not OVERLAY_PATH.is_file():
        print("no overlay file")
        return 0
    overlay = json.loads(OVERLAY_PATH.read_text(encoding="utf-8"))
    overlay.pop("_README", None)

    ok = bad = skipped = 0
    rows = []
    for key in sorted(overlay, key=lambda k: int(k, 16)):
        e = overlay[key]
        v = e.get("verify")
        if not v:
            rows.append((key, e["label"], "NO CHECK", e.get("source", "")))
            skipped += 1
            continue
        a, want, view = int(key, 16), v["bytes"].lower(), v.get("view", "code")
        n = len(want) // 2
        got = bytes(G.dump_data(a, a + n) if view == "data"
                    else G.dump(a, a + n, view="code")).hex()
        if got == want:
            rows.append((key, e["label"], f"ok ({view})", e.get("source", "")))
            ok += 1
        else:
            rows.append((key, e["label"], f"MISMATCH want {want} got {got}",
                         e.get("source", "")))
            bad += 1

    if show:
        w = max(len(r[1]) for r in rows) if rows else 10
        for key, label, status, src in rows:
            flag = "  " if status.startswith("ok") else "!!"
            print(f"{flag} {key}  {label:<{w}}  {status}")
            if src:
                print(f"     source: {src}")
    print(f"\n{ok} verified against the ROM, {bad} MISMATCHED, {skipped} without a check")
    return 1 if bad else 0


def apply_overlay(converted: dict[str, dict]) -> dict[str, int]:
    """Merge phobos-owned names over the Ghidra export, and interpolate.

    Returns counts so the caller can REPORT what happened. A silent merge is
    how upstream RE gets clobbered without anyone noticing.
    """
    stats = {"added": 0, "overridden": 0, "refused": 0, "interpolated": 0}
    if not OVERLAY_PATH.is_file():
        return stats

    overlay = json.loads(OVERLAY_PATH.read_text(encoding="utf-8"))
    overlay.pop("_README", None)

    # Labels available for interpolation: Ghidra's, plus everything the overlay
    # is about to name. Built before merging so an overlay comment can refer to
    # another overlay entry.
    labels: dict[int, str] = {}
    for k, v in converted.items():
        lbl = (v or {}).get("label", "")
        if lbl and not lbl.startswith(("FUN_", "LAB_", "DAT_", "case_", "?")):
            labels[int(k, 16)] = lbl
    for k, v in overlay.items():
        labels[int(k, 16)] = v["label"]
    offsets = player_offsets()

    for key, entry in overlay.items():
        addr = int(key, 16)
        # convert() keys are BARE uppercase hex ("027D52"), not "0x027D52".
        # Getting this wrong does not error -- every lookup simply misses, so
        # every entry reads as "added", nothing overrides, and the file grows a
        # parallel set of keys in a second format that no consumer looks up.
        norm = f"{addr:06X}"
        existing = converted.get(norm) or {}
        had_real_name = bool(existing.get("label", "")) and not existing["label"].startswith(
            ("FUN_", "LAB_", "DAT_", "case_", "?"))

        if had_real_name and not entry.get("override"):
            # Deliberate friction: replacing an upstream name is a decision,
            # not a side effect of adding a comment.
            print(f"  REFUSED 0x{addr:06X}: Ghidra already calls it "
                  f"'{existing['label']}'; set \"override\": true to replace it",
                  file=sys.stderr)
            stats["refused"] += 1
            continue

        comment = interpolate(entry.get("comment", ""), labels, offsets)
        if comment != entry.get("comment", ""):
            stats["interpolated"] += 1
        converted[norm] = {
            **existing,
            "label": entry["label"],
            "comment": comment,
            "phobos_overlay": True,
            "source": entry.get("source", ""),
        }
        stats["overridden" if had_real_name else "added"] += 1

    return stats


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--annotations", default=None,
                    help="source vsavj.json (default: found by content)")
    ap.add_argument("--check", action="store_true",
                    help="verify the hw-addressed file is up to date; write nothing")
    ap.add_argument("--dry-run", action="store_true",
                    help="report what would be written, without writing")
    ap.add_argument("--verify", action="store_true",
                    help="check every overlay claim against the ROM (no emulator) and exit")
    ap.add_argument("--tables", action="store_true",
                    help="render every overlay table using its declared shape, and exit")
    args = ap.parse_args()

    if args.verify:
        return verify_overlay()
    if args.tables:
        return show_tables()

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

    overlay_stats = apply_overlay(converted)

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
    print(f"  overlay: {overlay_stats['added']} added, {overlay_stats['overridden']} overridden, "
          f"{overlay_stats['refused']} refused, {overlay_stats['interpolated']} interpolated")

    if args.dry_run:
        print(f"(dry run: would write {out_path})")
        return 0

    out_path.write_text(new_text)
    print(f"wrote {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
