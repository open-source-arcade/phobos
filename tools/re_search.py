#!/usr/bin/env python3
"""One query surface over every RE knowledge source, with provenance.

The same fact routinely lives in five places -- the Ghidra annotation export,
the RE wiki, memory-map.lua, the breakpoint catalog, and the jump-table
dispatch index -- and they are queried separately or not at all. The
per-player CharSelect restriction timer sat documented in the wiki while it
was being re-derived from the (P2-instance) annotation; the CSS cursor work
re-discovered addresses the annotations had all along. This tool asks all five
at once and says WHERE each answer came from:

The `dispatch` source answers a question NONE of the others can: "who reaches
this address". Jump-table targets have no cross-references anywhere, because
the tables store self-relative offsets and the address is never written down.
`RecoverFromHitstun` looked unreachable by every static means for a whole
session for exactly that reason. It needs `tools/jump_tables.py --emit` to have
been run; if the index is missing the source reports itself missing rather
than returning "no callers", which is the precise wrong answer it exists to
prevent.

    tools/re_search.py "restriction timer"      # text (regex, case-insensitive)
    tools/re_search.py --addr FF8439            # everything known about one address
    tools/re_search.py cursor --source map,wiki # restrict sources
    tools/re_search.py "char.?sel" --limit 5    # cap per-source output

Text hits that carry an address are also grouped ACROSS sources at the
bottom: one address named by several sources is either agreement or a
disagreement to investigate -- both are worth seeing side by side.

Source discovery follows tools/annotations_xref.py's content-based rule
(never a hardcoded cross-repo path): $VSAV_ANNOTATIONS / $VSAV_KNOWLEDGE
win; otherwise the usual checkout roots are searched for the identifying
files. A missing source is reported and skipped, never fatal.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from addr_lint import MAP_PATH, build_index  # noqa: E402
from annotations_xref import find_annotations  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
CATALOG_PATH = REPO / "scripts" / "state" / "breakpoint-catalog.lua"

MAP_TABLE_RE = re.compile(r"^MemoryMap\.(\w+)\s*=\s*\{")
MAP_ENTRY_RE = re.compile(r"^\s*(\w+)\s*=\s*(0x[0-9A-Fa-f]+)\s*,?\s*(?:--\s*(.*))?$")
CATALOG_ENTRY_RE = re.compile(
    r'\{name\s*=\s*"([^"]+)",\s*address\s*=\s*(0x[0-9A-Fa-f]+),\s*char\s*=\s*"([^"]+)",'
    r'\s*kind\s*=\s*"([^"]+)"[^}]*\}\s*,?\s*(?:--\s*(.*))?')


def find_knowledge() -> Path | None:
    """Locate the vsav-knowledge checkout by content (vsav-wiki-clean/)."""
    env = os.environ.get("VSAV_KNOWLEDGE")
    if env:
        p = Path(env)
        return p if (p / "vsav-wiki-clean").is_dir() else None
    home = Path.home()
    for root in (home / "dev" / "anita", home / "dev"):
        if not root.is_dir():
            continue
        try:
            entries = sorted(root.iterdir())
        except OSError:
            continue
        for entry in entries:
            if entry.is_dir() and not entry.name.startswith(".") \
                    and (entry / "vsav-wiki-clean").is_dir():
                return entry
    return None


def norm_addr(text: str) -> int | None:
    t = text.strip().lower().removeprefix("0x")
    try:
        return int(t, 16) & 0xFFFFFF
    except ValueError:
        return None


# Each search_* returns a list of (provenance, line, addr_or_None).

def annotations_path():
    """Prefer the HARDWARE-keyed export, fall back to Ghidra's raw one.

    TWO REASONS, and the first one silently defeated a whole subsystem.

    1. `vsavj-hw.json` is where our OWN names live. It is what
       tools/rewrite_annotations_hw.py produces by merging
       annotations-overlay.json into the Ghidra export, and CLAUDE.md's gate 6
       says every routine this project decodes gets named there. Reading the raw
       export instead meant this tool -- the gate 1 tool, the first thing anyone
       runs -- could not see any of them: all eleven roll handlers still came
       back as `case_0`..`case_10` minutes after being named.

    2. Ghidra's image is SHIFTED against hardware above 0x15C000, so an --addr
       lookup against the raw export is answering a different question than the
       one asked for 4416 of the entries. Below that boundary the two agree,
       which is exactly why this went unnoticed.
    """
    return find_annotations("vsavj-hw") or find_annotations("vsavj")


def search_annotations(pat, addr, limit):
    path = annotations_path()
    if path is None:
        return None
    data = json.loads(path.read_text())
    hits = []
    for key, v in sorted(data.items()):
        a = norm_addr(key)
        label, comment = v.get("label", ""), v.get("comment", "")
        if addr is not None:
            if a != addr:
                continue
        elif not (pat.search(label) or pat.search(comment)):
            continue
        text = " | ".join(x for x in (label, comment) if x) or "(unlabelled)"
        hits.append((f"ghidra {key}", text, a))
        if addr is None and len(hits) >= limit:
            break
    return hits


def search_map(pat, addr, limit):
    if not MAP_PATH.is_file():
        return None
    hits = []
    if addr is not None:
        for expr in build_index(MAP_PATH).get(addr, []):
            hits.append((f"map 0x{addr:06X}", expr, addr))
        return hits
    # The map's comment style is a block ABOVE the entry, sometimes plus an
    # inline tail -- both belong to the entry for search purposes.
    table, pending = None, []
    for line in MAP_PATH.read_text().splitlines():
        m = MAP_TABLE_RE.match(line)
        if m:
            table, pending = m.group(1), []
            continue
        if table and line.strip().startswith("}"):
            table, pending = None, []
            continue
        stripped = line.strip()
        if stripped.startswith("--"):
            pending.append(stripped.lstrip("- ").rstrip())
            continue
        e = MAP_ENTRY_RE.match(line)
        if not e or table is None:
            if not stripped:
                pending = []
            continue
        name, value = e.group(1), int(e.group(2), 16)
        comment = " ".join(pending + ([e.group(3)] if e.group(3) else []))
        pending = []
        # UNDERSCORED_NAMES should match space-separated queries too.
        searchable = f"{name} {name.replace('_', ' ')} {comment}"
        if pat.search(searchable):
            hits.append((f"map {table}.{name}={e.group(2)}", comment or "(no comment)",
                         value if value >= 0x10000 else None))
            if len(hits) >= limit:
                break
    return hits


def search_wiki(pat, addr, limit):
    root = find_knowledge()
    if root is None:
        return None
    # ALSO MATCH THE PLAYER-STRUCT OFFSET, not just the absolute address.
    #
    # The wiki's player table is keyed by OFFSET ("0x117 | Throw-Tech Failed
    # Indicator"), while everything else in this project quotes absolutes. So
    # `--addr FF8517` used to report "wiki: 0 hit(s)" for a field the wiki has
    # documented all along -- and that is not hypothetical: it is why the
    # pursuit gate's +0x117 was committed as "[UNNAMED]" in fbneo-rr on
    # 2026-07-31 when its name was two greps away.
    #
    # P1 is 0xFF8400 and P2 0xFF8800, stride 0x400 (memory-map.lua). An address
    # inside either struct also searches for its offset, in the 0xNNN spelling
    # the wiki table uses.
    if addr is None:
        needle = pat
    else:
        alts = [f"{addr:06X}", f"{addr:X}"]
        for base in (0xFF8400, 0xFF8800):
            if base <= addr < base + 0x400:
                off = addr - base
                # Anchored to a line start or a table cell so a bare "0x117"
                # does not match every address that happens to contain it.
                alts.append(rf"(?:^|\|\s)0x{off:03X}\b")
        needle = re.compile("|".join(alts), re.I)
    hits = []
    for md in sorted((root / "vsav-wiki-clean").glob("*.md")):
        for lineno, line in enumerate(md.read_text(errors="replace").splitlines(), 1):
            if needle.search(line):
                hits.append((f"wiki {md.name}:{lineno}", line.strip(), None))
                if len(hits) >= limit:
                    return hits
    return hits


def search_catalog(pat, addr, limit):
    if not CATALOG_PATH.is_file():
        return None
    hits = []
    for line in CATALOG_PATH.read_text().splitlines():
        e = CATALOG_ENTRY_RE.search(line)
        if not e:
            continue
        name, a, char, kind, comment = (e.group(1), int(e.group(2), 16),
                                        e.group(3), e.group(4), e.group(5) or "")
        if addr is not None:
            if a != addr:
                continue
        elif not (pat.search(name) or pat.search(comment)):
            continue
        text = f"{name} ({char} {kind})" + (f" -- {comment}" if comment else "")
        hits.append((f"bp 0x{a:06X}", text, a))
        if addr is None and len(hits) >= limit:
            break
    return hits


def search_dispatch(pat, addr, limit):
    """Jump-table dispatch index -- answers "who reaches this address".

    Its own source because Ghidra cannot answer it. A jump-table target has NO
    cross-references: the tables hold self-relative offsets, so the address is
    never written down anywhere. `0x025FBA RecoverFromHitstun` looked
    unreachable by every static means for a whole session for exactly this
    reason, and it is reached from a table.

    ADDRESS MODE IS THE POINT. A text query cannot match anything here -- the
    index holds addresses, not prose -- so text queries return nothing rather
    than pretending. Generated by `tools/jump_tables.py --emit`; if the file is
    missing, say so instead of silently reporting no callers, because "no
    callers" is the exact wrong answer this source exists to prevent.
    """
    try:
        d = find_annotations()
    except SystemExit:
        return None
    if d is None:
        return None
    path = Path(d).parent / "vsavj-dispatch.json" if Path(d).is_file() else Path(d) / "vsavj-dispatch.json"
    if not path.is_file():
        return None
    if addr is None:
        return []
    doc = json.loads(path.read_text())
    hits = []
    for ref in doc.get("xrefs", {}).get(f"{addr:06X}", []):
        hits.append((
            f"dispatch 0x{addr:06X}",
            f"reached from 0x{ref['site']} via {ref['form']} table "
            f"0x{ref['table']} entry [{ref['index']:#04x}]",
            addr,
        ))
    # The reverse direction: is this address itself a dispatch site?
    for disp in doc.get("dispatches", []):
        if int(disp["site"], 16) == addr:
            hits.append((
                f"dispatch 0x{addr:06X}",
                f"IS a {disp['form']} dispatch -> table 0x{disp['table']}, "
                f"{len(disp['targets'])} targets",
                addr,
            ))
    return hits


SOURCES = {
    "ghidra": search_annotations,
    "map": search_map,
    "wiki": search_wiki,
    "bp": search_catalog,
    "dispatch": search_dispatch,
}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("query", nargs="?", help="regex, matched case-insensitively")
    ap.add_argument("--addr", help="hex address (e.g. FF8439 or 0x20B38) instead of text")
    ap.add_argument("--source", help="comma list from: " + ",".join(SOURCES))
    ap.add_argument("--limit", type=int, default=20, help="max hits per source (text mode)")
    ap.add_argument("--case", action="store_true", help="case-sensitive regex")
    args = ap.parse_args()

    if bool(args.query) == bool(args.addr):
        ap.error("give exactly one of: a text query, or --addr")
    addr = None
    if args.addr:
        addr = norm_addr(args.addr)
        if addr is None:
            ap.error(f"not a hex address: {args.addr}")
    pat = re.compile(args.query, 0 if args.case else re.I) if args.query else None

    wanted = list(SOURCES) if not args.source else [s.strip() for s in args.source.split(",")]
    for s in wanted:
        if s not in SOURCES:
            ap.error(f"unknown source '{s}' (valid: {','.join(SOURCES)})")

    by_addr: dict[int, list[tuple[str, str]]] = {}
    total = 0
    for name in wanted:
        hits = SOURCES[name](pat, addr, args.limit)
        if hits is None:
            print(f"-- {name}: source not found (set $VSAV_ANNOTATIONS/$VSAV_KNOWLEDGE?)")
            continue
        print(f"-- {name}: {len(hits)} hit(s)"
              + (f" (first {args.limit})" if addr is None and len(hits) >= args.limit else ""))
        for prov, text, a in hits:
            print(f"  [{prov}] {text}")
            if a is not None:
                by_addr.setdefault(a, []).append((prov.split()[0], text))
        total += len(hits)

    if addr is None:
        shared = {a: v for a, v in by_addr.items() if len({s for s, _ in v}) > 1}
        if shared:
            print(f"-- {len(shared)} address(es) named by more than one source "
                  "(agreement or disagreement -- read both):")
            for a in sorted(shared):
                print(f"  0x{a:06X}:")
                for s, text in shared[a]:
                    print(f"    {s:<7} {text}")

    return 0 if total else 1


if __name__ == "__main__":
    sys.exit(main())
