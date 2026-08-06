#!/usr/bin/env python3
"""Find raw memory-address literals that should be named MemoryMap lookups.

scripts/state/memory-map.lua is the named-RAM authority, but its own docstring
still ends with "Callers still need to be migrated over from raw hex literals."
This finds the remaining ones and tells you what each should become.

Why this isn't a regex sweep
----------------------------
A plain /0x[0-9A-Fa-f]{5,6}/ sweep is actively dangerous here, because VSAV's
RAM window (0xFF0000-0xFFFFFF) *overlaps the common RGB colour literals*:
0xFFFFFF (white) and 0xFF0000 (red) are both valid-looking RAM addresses. So
range-checking alone cannot separate an address from a colour. Two extra
signals do:

  * Directory scope -- only scripts/state|trainers|core are scanned. The UI
    tree and vendor/legacy/archive trees are skipped outright (scripts/legacy/
    vsavscriptv2.lua alone holds ~1500 literals and is deliberately out of
    scope).
  * Usage context -- a literal on a line that also calls a memory API
    (memory.readbyte/writeword/registerexec/...) is an address with high
    confidence. One without that context is reported separately as MEDIUM,
    because it may be a stored constant, a compared value, or a colour.

Code addresses (memory.registerexec targets) are NOT scanned by default:
the 68k program range 0x000000-0x0FFFFF is indistinguishable from ordinary
small constants (0x02 state values, 0x63 timer values, bitmasks), so scanning
it produces far more noise than signal. Pass --include-code to opt in; those
hits are reported at LOW confidence and require >= 4 hex digits.

Usage:
    tools/addr_lint.py                  # report, human-readable
    tools/addr_lint.py --json           # machine-readable
    tools/addr_lint.py --unknown-only   # just the RE worklist
    tools/addr_lint.py --path scripts/ui   # prove the colour heuristic holds
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MAP_PATH = REPO / "scripts" / "state" / "memory-map.lua"

# Directories worth migrating. Everything else is skipped: scripts/ui (colours),
# scripts/vendor (third-party), scripts/legacy + scripts/archive (frozen).
DEFAULT_SCAN_DIRS = ("scripts/state", "scripts/trainers", "scripts/core")

# VSAV work RAM. Also, unavoidably, the RGB colour range -- see module docstring.
RAM_LO, RAM_HI = 0xFF0000, 0xFFFFFF
# 68k program ROM. Only scanned with --include-code.
CODE_LO, CODE_HI = 0x000000, 0x0FFFFF

# Reused verbatim from dev-env/annotations_sync.py, which already solved
# parsing this exact file.
ENTRY_RE = re.compile(r"\s*([A-Z_0-9]+)\s*=\s*(0x[0-9A-Fa-f]+)\s*,?\s*(?:--\s*(.*))?$")
TABLE_RE = re.compile(r"\s*MemoryMap\.(\w+)\s*=\s*\{")

HEX_RE = re.compile(r"0x[0-9A-Fa-f]+")

# Calls whose FIRST argument is a memory address. Matched up to the open
# paren; the argument span is then found by balanced-paren scan, because
# "is this literal an address?" is a question about position, not about the
# line as a whole. On a line like
#     memory.readword(addr) == 0x0606
# the 0x0606 is a compared *value* (an ACTION_STATE word, per memory-map.lua)
# and must not be reported; only literals inside the call's first argument are
# addresses. This also excludes bit.band(0xFFFFFF, ...) masks for free.
ADDR_CALL_RE = re.compile(
    r"\bmemory\.(?:read|write)(?:byte|word|dword|long)\s*\("
    r"|\bmemory\.register(?:exec|read|write)\s*\("
    r"|\bcpu\.(?:read|write)(?:byte|word|long)\s*\("
    r"|\bcpu\.(?:setbreak|clearbreak|annotate)\s*\("
)

# A line doing any of this is drawing, so a range-matching literal is a colour.
DRAWING_RE = re.compile(r"\bgui\.|\bcolou?r\b|\bemu\.print\b", re.IGNORECASE)

# Bitwise helpers take masks, not addresses -- and a 24-bit address mask
# (0xFFFFFF, as cps2-hitboxes.lua uses to truncate an a6 register read) sits
# squarely in the RAM range. Matched the same way as address calls so the mask
# is excluded by position rather than by suppressing the whole line.
BITOP_RE = re.compile(r"\bbit\.\w+\s*\(")


def _call_spans(line: str, pattern: re.Pattern, first_arg_only: bool) -> list[tuple[int, int]]:
    """(start, end) character spans of matched calls' argument regions."""
    spans = []
    for m in pattern.finditer(line):
        start = m.end()          # just past the open paren
        depth, i = 1, start
        while i < len(line):
            c = line[i]
            if c in "([{":
                depth += 1
            elif c in ")]}":
                depth -= 1
                if depth == 0:
                    break
            elif c == "," and depth == 1 and first_arg_only:
                break            # end of the FIRST argument
            i += 1
        spans.append((start, i))
    return spans


def first_arg_spans(line: str) -> list[tuple[int, int]]:
    """Spans where an address is expected (first arg of a memory/cpu call)."""
    return _call_spans(line, ADDR_CALL_RE, first_arg_only=True)


def bitop_spans(line: str) -> list[tuple[int, int]]:
    """Spans holding bitwise-operand masks, which are never addresses."""
    return _call_spans(line, BITOP_RE, first_arg_only=False)

P1_BASE, P2_BASE, SYSTEM_BASE = 0xFF8400, 0xFF8800, 0xFF8000

# How each table's values combine with a base to make an absolute address.
#
# A table missing from every tuple below is not an error -- its entries are
# simply never suggested, so a literal that HAS a name in memory-map.lua still
# reports "UNKNOWN (not in memory-map.lua)". That is a confident wrong answer,
# and it is why Video/VideoStaged/Hud/HudPlayer were added here in the same
# change that added them to the map.
PLAYER_RELATIVE = ("Player", "HudPlayer")
SYSTEM_RELATIVE = ("Match", "TestMenu")
ABSOLUTE = ("System", "PlayerAbsolute", "CharSelect", "Video", "VideoStaged", "Hud")
CODE_TABLE = ("ExecHooks",)


def build_index(map_path: Path) -> dict[int, list[str]]:
    """address -> [suggested Lua expression, ...] from memory-map.lua.

    Several names can share one address (PlayerAbsolute entries duplicate
    P1_BASE/P2_BASE + offset arithmetic), so every match is kept rather than
    picking a winner -- the reader decides which name reads better at the
    call site.
    """
    index: dict[int, list[str]] = {}

    def add(addr: int, expr: str) -> None:
        index.setdefault(addr, [])
        if expr not in index[addr]:
            index[addr].append(expr)

    add(P1_BASE, "MemoryMap.P1_BASE")
    add(P2_BASE, "MemoryMap.P2_BASE")
    add(SYSTEM_BASE, "MemoryMap.SYSTEM_BASE")

    table = None
    for line in map_path.read_text().splitlines():
        m = TABLE_RE.match(line)
        if m:
            table = m.group(1)
            continue
        if table is None:
            continue
        if line.strip().startswith("}"):
            table = None
            continue
        e = ENTRY_RE.match(line)
        if not e:
            continue
        name, value = e.group(1), int(e.group(2), 16)

        if table in PLAYER_RELATIVE:
            # The TABLE name, not a hardcoded "Player" -- HudPlayer offsets are
            # player-relative too, and suggesting MemoryMap.Player.<name> for
            # one of those names a field that does not exist.
            add(P1_BASE + value, f"MemoryMap.addr(1, MemoryMap.{table}.{name})")
            add(P2_BASE + value, f"MemoryMap.addr(2, MemoryMap.{table}.{name})")
        elif table in SYSTEM_RELATIVE:
            add(SYSTEM_BASE + value, f"MemoryMap.SYSTEM_BASE + MemoryMap.{table}.{name}")
        elif table in ABSOLUTE or table in CODE_TABLE:
            add(value, f"MemoryMap.{table}.{name}")
        elif table == "Unconfirmed":
            # Mixed bag: some entries are absolute addresses, some are bare
            # offsets recorded from another project. Only the absolute ones
            # can be resolved by value.
            if value >= RAM_LO:
                add(value, f"MemoryMap.Unconfirmed.{name}")
    return index


def classify(line: str, value: int, include_code: bool, digits: int,
             pos: int, spans: list[tuple[int, int]],
             masks: list[tuple[int, int]]) -> str | None:
    """HIGH / MEDIUM / LOW, or None if this literal shouldn't be reported."""
    if any(s <= pos < e for s, e in masks):
        return None  # a bitwise mask, not an address
    in_addr_position = any(s <= pos < e for s, e in spans)
    if RAM_LO <= value <= RAM_HI:
        if in_addr_position:
            return "HIGH"
        if DRAWING_RE.search(line):
            return None  # a colour on a drawing line
        return "MEDIUM"  # e.g. a named field in an `address = {...}` table
    if include_code and CODE_LO <= value <= CODE_HI and digits >= 4:
        # The program range is full of ordinary constants, so require the
        # literal to actually sit where an address goes.
        return "LOW" if in_addr_position else None
    return None


def scan(paths: list[Path], index: dict[int, list[str]], include_code: bool) -> list[dict]:
    findings = []
    for path in sorted(paths):
        try:
            text = path.read_text()
        except (UnicodeDecodeError, OSError):
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            code = line.split("--", 1)[0]  # ignore trailing comments
            spans = first_arg_spans(code)
            masks = bitop_spans(code)
            for m in HEX_RE.finditer(code):
                literal = m.group(0)
                value = int(literal, 16)
                digits = len(literal) - 2
                confidence = classify(code, value, include_code, digits,
                                      m.start(), spans, masks)
                if confidence is None:
                    continue
                findings.append({
                    "file": str(path.relative_to(REPO)),
                    "line": lineno,
                    "literal": literal,
                    "value": value,
                    "confidence": confidence,
                    "suggestions": index.get(value, []),
                    "source": line.strip(),
                })
    return findings


def collect_paths(roots: list[str]) -> list[Path]:
    paths: list[Path] = []
    for root in roots:
        base = REPO / root
        if base.is_file():
            paths.append(base)
        elif base.is_dir():
            paths.extend(p for p in base.rglob("*.lua"))
    return paths


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--path", action="append", default=None,
                    help=f"file/dir to scan, repeatable (default: {' '.join(DEFAULT_SCAN_DIRS)})")
    ap.add_argument("--include-code", action="store_true",
                    help="also scan the 68k program range (noisy, LOW confidence)")
    ap.add_argument("--unknown-only", action="store_true",
                    help="only literals with no MemoryMap entry -- the RE worklist")
    ap.add_argument("--json", action="store_true", help="machine-readable output")
    a = ap.parse_args()

    if not MAP_PATH.is_file():
        print(f"memory-map.lua not found at {MAP_PATH}", file=sys.stderr)
        return 2

    index = build_index(MAP_PATH)
    roots = a.path or list(DEFAULT_SCAN_DIRS)
    paths = [p for p in collect_paths(roots) if p != MAP_PATH]
    findings = scan(paths, index, a.include_code)

    if a.unknown_only:
        findings = [f for f in findings if not f["suggestions"]]

    if a.json:
        json.dump({"index_size": len(index), "findings": findings}, sys.stdout, indent=2)
        print()
        return 0

    print(f"memory-map.lua: {len(index)} distinct addresses named")
    print(f"scanned: {', '.join(roots)}  ({len(paths)} files)")
    print()

    if not findings:
        print("no raw address literals found.")
        return 0

    by_file: dict[str, list[dict]] = {}
    for f in findings:
        by_file.setdefault(f["file"], []).append(f)

    for fname, items in by_file.items():
        print(f"{fname}  ({len(items)})")
        for f in items:
            head = f"  {f['line']:>5}  {f['literal']:<10} [{f['confidence']}]"
            if f["suggestions"]:
                print(f"{head} -> {f['suggestions'][0]}")
                for extra in f["suggestions"][1:]:
                    print(f"{'':>{len(head)}}    (or {extra})")
            else:
                print(f"{head} -> UNKNOWN (not in memory-map.lua)")
        print()

    known = sum(1 for f in findings if f["suggestions"])
    print(f"total {len(findings)}: {known} resolvable, {len(findings) - known} UNKNOWN")
    for level in ("HIGH", "MEDIUM", "LOW"):
        n = sum(1 for f in findings if f["confidence"] == level)
        if n:
            print(f"  {level}: {n}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
