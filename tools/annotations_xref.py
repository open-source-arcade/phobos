#!/usr/bin/env python3
"""Cross-reference memory-map.lua against Ghidra's exported annotations.

The FBNeo side already converts memory-map.lua -> annotations.json
(dev-env/annotations_sync.py). The reverse direction -- "what does Ghidra know
that our map doesn't?" -- had no tooling, so RAM discoveries had to be noticed
and hand-copied. This reports that difference.

Deliberately REPORT-ONLY. It never edits memory-map.lua, because a label
matching an address is not the same as a label being the right name here:

  * wiki_* labels come from the Mizuumi wiki RAM map imported as a third
    source. They are page-scraped and not verified against this ROM revision.
  * Bare register names (D0, A3, ...) are compiler/handler register spills
    recovered by Ghidra, not meaningful gameplay fields.

The subtler trap is that an address's meaning can be phase-dependent, so two
sources can BOTH be right and still disagree. 0xFF8004/8/A come back from the
wiki as stage names, while cps2-hitboxes.lua reads those same bytes during
gameplay as object-activity state -- plausibly the same memory reused across
stage-select and in-match phases rather than either source being wrong. This
codebase already has a documented instance of the pattern: character id 0x0B
reads as Zabel in some contexts and Random Select in others, and the three
get_character() implementations deliberately disagree rather than being
reconciled. So a NEEDS_CONTEXT label here means "qualify when this is read",
not "this is wrong".

The output is therefore a review queue for a human, not an import.

Usage:
    tools/annotations_xref.py                   # what Ghidra adds / disagrees on
    tools/annotations_xref.py --unknowns        # only addresses addr_lint flagged
    tools/annotations_xref.py --json
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from addr_lint import (  # noqa: E402  (path set above)
    MAP_PATH, RAM_LO, RAM_HI, build_index, collect_paths, first_arg_spans,
    bitop_spans, classify, HEX_RE, DEFAULT_SCAN_DIRS, REPO,
)

def find_annotations(rom: str = "vsavj") -> Path | None:
    """Locate <checkout>/annotations/<rom>.json by CONTENT, not by directory name.

    This was hardcoded to ~/dev/fightcade-fbneo/annotations/vsavj.json and went
    stale the moment that checkout was renamed and regrouped (it is now
    ~/dev/anita/fbneo-rr). $VSAV_ANNOTATIONS wins; otherwise search the usual
    checkout roots, one level deep, for any directory carrying the file.

    Returns None rather than a path that doesn't exist, so callers report a
    clear failure instead of dying on a stale default.
    """
    rel = Path("annotations") / f"{rom}.json"
    env = os.environ.get("VSAV_ANNOTATIONS")
    if env:
        p = Path(env)
        return p if p.is_file() else None
    home = Path.home()
    for root in (home / "dev" / "anita", home / "dev"):
        if not root.is_dir():
            continue
        try:
            entries = sorted(root.iterdir())
        except OSError:
            continue
        for entry in entries:
            if entry.is_dir() and not entry.name.startswith(".") and (entry / rel).is_file():
                return entry / rel
    return None


DEFAULT_ANNOTATIONS = find_annotations() or Path("annotations/vsavj.json")

NEEDS_CONTEXT_LABEL = re.compile(r"^(wiki_|[DA][0-7]$)")


def load_annotations(path: Path) -> dict[int, dict]:
    raw = json.loads(path.read_text())
    out = {}
    for k, v in raw.items():
        try:
            out[int(k, 16)] = v
        except ValueError:
            continue
    return out


def lint_unknowns() -> list[int]:
    """Addresses addr_lint reports with no memory-map.lua entry."""
    index = build_index(MAP_PATH)
    paths = [p for p in collect_paths(list(DEFAULT_SCAN_DIRS)) if p != MAP_PATH]
    unknown = []
    for path in paths:
        try:
            text = path.read_text()
        except (UnicodeDecodeError, OSError):
            continue
        for line in text.splitlines():
            code = line.split("--", 1)[0]
            spans, masks = first_arg_spans(code), bitop_spans(code)
            for m in HEX_RE.finditer(code):
                value = int(m.group(0), 16)
                if classify(code, value, True, len(m.group(0)) - 2,
                            m.start(), spans, masks) is None:
                    continue
                if value not in index and value not in unknown:
                    unknown.append(value)
    return sorted(unknown)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--annotations", default=str(DEFAULT_ANNOTATIONS),
                    help="Ghidra-exported annotations JSON (read-only)")
    ap.add_argument("--unknowns", action="store_true",
                    help="restrict to addresses addr_lint currently can't name")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()

    ann_path = Path(a.annotations)
    if not ann_path.is_file():
        print(f"annotations not found: {ann_path}", file=sys.stderr)
        return 2

    ann = load_annotations(ann_path)
    index = build_index(MAP_PATH)
    ann_ram = {k: v for k, v in ann.items() if RAM_LO <= k <= RAM_HI}

    rows = []
    targets = lint_unknowns() if a.unknowns else sorted(ann_ram)
    for addr in targets:
        e = ann.get(addr)
        if not e:
            if a.unknowns:
                rows.append({"addr": addr, "status": "NEITHER",
                             "ghidra": None, "map": index.get(addr, []),
                             "trust": "-"})
            continue
        label = e.get("label", "")
        known = index.get(addr, [])
        status = "AGREE" if known else "GHIDRA_ONLY"
        rows.append({
            "addr": addr,
            "status": status,
            "ghidra": {"label": label, "comment": e.get("comment", "")},
            "map": known,
            "trust": "NEEDS_CONTEXT" if NEEDS_CONTEXT_LABEL.match(label) else "OK",
        })

    if a.json:
        json.dump(rows, sys.stdout, indent=2)
        print()
        return 0

    print(f"annotations: {ann_path}  ({len(ann)} entries, {len(ann_ram)} in RAM range)")
    print(f"memory-map.lua: {len(index)} named addresses")
    print()

    for status in ("GHIDRA_ONLY", "AGREE", "NEITHER"):
        group = [r for r in rows if r["status"] == status]
        if not group:
            continue
        print(f"--- {status} ({len(group)}) ---")
        for r in group:
            g = r["ghidra"]
            if g is None:
                print(f"  0x{r['addr']:06X}  (unnamed in both -- pure RE worklist)")
                continue
            trust = "" if r["trust"] == "OK" else "  [NEEDS CONTEXT]"
            print(f"  0x{r['addr']:06X}  {g['label']!r}{trust}")
            if g["comment"]:
                print(f"              {g['comment'][:96]}")
            for name in r["map"]:
                print(f"              map: {name}")
        print()

    low = sum(1 for r in rows if r["trust"] == "NEEDS_CONTEXT")
    print(f"{len(rows)} rows; {low} carry context-dependent labels (wiki_* / register spills) "
          f"-- qualify when they are read before adopting any name.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
