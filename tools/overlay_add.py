#!/usr/bin/env python3
"""Add entries to annotations-overlay.json ADDITIVELY, with a loss guard.

    tools/overlay_add.py 0x00175A --label Clear_Debug_Flag --source "docs/x.md (scan...)" \\
        --comment "..." [--override] [--verify-bytes 70001b40 --verify-view code]
    tools/overlay_add.py --from-json new_entries.json        # {"0x...": {label, comment, source, ...}, ...}
    tools/overlay_add.py --check                             # file parses, keys well-formed, sorted

WHY A TOOL AND NOT A TEXT EDIT. CLAUDE.md: "annotations-overlay.json is the
most contended file in the repo, and losing entries in it is SILENT." On
2026-08-06 a session rewrote it from an in-memory copy taken before another
session's write and 11 verified entries vanished with every check green.
This script re-reads the file immediately before writing, merges the new
entries into what is on disk NOW, refuses if the result holds fewer entries
than the file did, and refuses to replace an existing key unless told to
(--replace). It writes the exact serialisation the file already uses
(indent=2, ensure_ascii=False, keys sorted by address, _README last), so a
one-entry addition is a one-entry diff.

It does not regenerate vsavj-hw.json; it prints the commands that do.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

OVERLAY_PATH = Path(__file__).resolve().parent.parent / "annotations-overlay.json"
REQUIRED = ("label", "comment", "source")
ROM_TOP = 0x400000
RAM_BOTTOM = 0xFF0000


def norm_key(k: str) -> str:
    a = int(k, 16)
    return f"0x{a:06X}"


def load(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def dump(d: dict) -> str:
    readme = d.pop("_README", None)
    body = dict(sorted(d.items(), key=lambda kv: int(kv[0], 16)))
    if readme is not None:
        body["_README"] = readme
    return json.dumps(body, indent=2, ensure_ascii=False) + "\n"


def check(d: dict) -> list[str]:
    problems = []
    for k, e in d.items():
        if k == "_README":
            continue
        if norm_key(k) != k:
            problems.append(f"{k}: key not in 0x%06X form")
        for f in REQUIRED:
            if not e.get(f):
                problems.append(f"{k}: missing {f}")
        v = e.get("verify")
        if v and (not isinstance(v.get("bytes"), str) or len(v["bytes"]) % 2 or v.get("view", "code") not in ("code", "data")):
            problems.append(f"{k}: malformed verify block")
    return problems


def merge(path: Path, new: dict[str, dict], replace: bool) -> tuple[str, int, int]:
    """Re-read `path` NOW, merge `new` into it, return (text, before, after)."""
    current = load(path)  # the freshest copy, not one anybody has been holding
    before = len(current) - ("_README" in current)
    for k, e in new.items():
        key = norm_key(k)
        for f in REQUIRED:
            if not e.get(f):
                raise SystemExit(f"{key}: an entry needs {', '.join(REQUIRED)}; missing {f}")
        if key in current and not replace:
            raise SystemExit(f"{key} already exists ({current[key]['label']!r}); pass --replace to overwrite it")
        a = int(key, 16)
        if a < ROM_TOP and "verify" not in e:
            print(f"warning: {key} is a ROM address with no verify block -- "
                  f"rewrite_annotations_hw.py --verify will report it as NO CHECK", file=sys.stderr)
        if a >= RAM_BOTTOM and "verify" in e:
            raise SystemExit(f"{key} is RAM; a verify block compares ROM bytes and cannot apply")
        current[key] = e
    after = len(current) - ("_README" in current)
    if after < before or after > before + len(new):
        raise SystemExit(f"loss guard: {before} entries before, {after} after, {len(new)} added -- refusing to write")
    return dump(current), before, after


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("address", nargs="?", help="hardware address, e.g. 0x00175A or 0xFF8085")
    ap.add_argument("--label"); ap.add_argument("--comment"); ap.add_argument("--source")
    ap.add_argument("--override", action="store_true", help="the entry replaces a name Ghidra already has")
    ap.add_argument("--verify-bytes", help="hex bytes expected at the address (ROM only)")
    ap.add_argument("--verify-view", choices=("code", "data"), default="code")
    ap.add_argument("--from-json", type=Path, help="merge every entry in this JSON object")
    ap.add_argument("--replace", action="store_true", help="allow overwriting an existing key")
    ap.add_argument("--file", type=Path, default=OVERLAY_PATH)
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)

    if a.check:
        problems = check(load(a.file))
        for p in problems:
            print(p)
        n = len(load(a.file)) - 1
        print(f"overlay {'ok' if not problems else 'BAD'}: {n} entries")
        return 1 if problems else 0

    new: dict[str, dict] = {}
    if a.from_json:
        new.update(load(a.from_json))
    if a.address:
        e = {"label": a.label, "comment": a.comment, "source": a.source}
        if a.override:
            e["override"] = True
        if a.verify_bytes:
            e["verify"] = {"bytes": a.verify_bytes.lower(), "view": a.verify_view}
        new[a.address] = e
    if not new:
        ap.error("give an address (with --label/--comment/--source) or --from-json")

    text, before, after = merge(a.file, new, a.replace)
    if a.dry_run:
        print(f"would write {after} entries ({before} now); {len(new)} merged")
        return 0
    a.file.write_text(text, encoding="utf-8")
    print(f"wrote {a.file.name}: {before} -> {after} entries")
    print("next: python3 tools/rewrite_annotations_hw.py --verify   # ROM entries: bytes still match?\n"
          "      python3 tools/rewrite_annotations_hw.py            # regenerate vsavj-hw.json\n"
          "      git add annotations-overlay.json && git commit     # yours only -- check git status first")
    return 0


if __name__ == "__main__":
    sys.exit(main())
