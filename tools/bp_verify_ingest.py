#!/usr/bin/env python3
"""Merge a verification probe's BPVERIFY lines into breakpoint-verified.json.

    tools/bp_verify_ingest.py scripts/probes/moves/verify_move_breakpoints-morrigan.log
    tools/bp_verify_ingest.py <log> --apply       # actually write
    tools/bp_verify_ingest.py --check             # audit the overlay, exit 1 on a problem

WHAT IT IS FOR
    scripts/state/breakpoint-catalog.lua is generated, so a verification result
    typed into it survives until the next `tools/gen_breakpoints.py` and then
    vanishes with no error. Results live in breakpoint-verified.json instead,
    and this is what puts them there.

    scripts/probes/moves/verify_move_breakpoints.lua emits one line per handler
    address it armed:

        # BPVERIFY verified   0x039920 MO_SPCL_SoulFist   motion=236+P  ids=00 \
              idle=0 236+P=3 623+P=0 normal=0

    plus a totals line naming the character and the run.

WHY IT IS A TOOL AND NOT A COPY-PASTE
    Because the overlay is the most contended kind of file in this repo, and
    losing an entry in one is SILENT -- the JSON still parses, gen_breakpoints
    still passes, and the only symptom is a result that quietly is not there any
    more. So this RE-READS the file immediately before writing and merges
    ADDITIVELY, which is the discipline annotations-overlay.json's own header
    asks for and which a human editor forgets.

    It also refuses, by default, to change a result that is already recorded:
    overwriting someone else's `disproved` with your `verified` is exactly the
    silent loss worth preventing, and needs --force plus a reason to think about.

WHAT IT DELIBERATELY DOES NOT INGEST
    `unreached` rows. They are the honest denominator in the probe's log --
    "no leg drove this address, so it was neither confirmed nor refuted" -- but
    writing several hundred of them into the overlay would turn a file about
    results into a file about coverage, and make a real entry hard to see.
    --include-unreached if you want them anyway.
"""
from __future__ import annotations

import argparse
import datetime as _dt
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from addr_lint import REPO  # noqa: E402

OVERLAY = REPO / "breakpoint-verified.json"

# The probe writes this line; nothing else may claim the prefix.
BPVERIFY = re.compile(
    r"^#\s*BPVERIFY\s+(?P<result>\w+)\s+0x(?P<addr>[0-9A-Fa-f]{4,6})\s+"
    r"(?P<name>\S+)\s+motion=(?P<motion>\S+)\s+ids=(?P<ids>\S*)\s*(?P<counts>.*)$")
TOTALS = re.compile(
    r"^#\s*BPVERIFY-TOTALS\s+char=(?P<char>\S+)\s+char_id=(?P<char_id>\S+)\s+"
    r"handlers=(?P<handlers>\d+)")

INGEST_BY_DEFAULT = {"verified", "disproved", "ambiguous"}


def parse_log(path: Path) -> tuple[list[dict], dict]:
    rows, meta = [], {}
    for line in path.read_text(errors="replace").splitlines():
        m = TOTALS.match(line)
        if m:
            meta.update(m.groupdict())
            continue
        m = BPVERIFY.match(line)
        if not m:
            continue
        g = m.groupdict()
        rows.append({
            "address": "0x%06X" % int(g["addr"], 16),
            "name": g["name"] if g["name"] != "(uncatalogued)" else None,
            "result": g["result"],
            "motion": g["motion"],
            "ids": g["ids"],
            "counts": g["counts"].strip(),
        })
    return rows, meta


def load_overlay() -> dict:
    if not OVERLAY.exists():
        return {"entries": []}
    return json.loads(OVERLAY.read_text())


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("log", nargs="?", type=Path, help="a probe log carrying BPVERIFY lines")
    ap.add_argument("--apply", action="store_true", help="write; otherwise dry-run")
    ap.add_argument("--force", action="store_true",
                    help="allow CHANGING a result already in the overlay")
    ap.add_argument("--include-unreached", action="store_true")
    ap.add_argument("--check", action="store_true",
                    help="audit the overlay itself; exit 1 on any problem")
    ap.add_argument("--date", default=_dt.date.today().isoformat())
    a = ap.parse_args()

    if a.check:
        from gen_breakpoints import load_verified
        entries, problems = load_verified()
        print(f"{OVERLAY.name}: {len(entries)} entr"
              f"{'y' if len(entries) == 1 else 'ies'}")
        for p in problems:
            print(f"  FAIL {p}")
        # The generator owns catalogue-resolution; this only reports it, so the
        # two can never disagree about what a valid overlay is.
        return 1 if problems else 0

    if not a.log:
        ap.error("a log is required unless --check")
    if not a.log.exists():
        print(f"no such log: {a.log}", file=sys.stderr)
        return 2

    rows, meta = parse_log(a.log)
    if not rows:
        # A log with no BPVERIFY lines is a probe that did not get that far, and
        # reporting "0 merged, all good" would read as success.
        print(f"{a.log}: no BPVERIFY lines. Nothing to ingest -- did the run "
              f"reach its per-handler table?", file=sys.stderr)
        return 1

    wanted = set(INGEST_BY_DEFAULT)
    if a.include_unreached:
        wanted.add("unreached")

    # RE-READ IMMEDIATELY BEFORE WRITING. Not at the top of the run: the whole
    # point is that the copy merged into is the one on disk right now.
    doc = load_overlay()
    existing = {e["address"].lower(): e for e in doc.get("entries", [])}

    added, changed, skipped, conflicts = [], [], [], []
    for r in rows:
        if r["result"] not in wanted:
            skipped.append(r)
            continue
        entry = {
            "address": r["address"],
            "name": r["name"],
            "result": r["result"],
            "method": "live-exec",
            "probe": "scripts/probes/moves/verify_move_breakpoints.lua",
            "evidence": a.log.name,
            "date": a.date,
            "note": (f"character {meta.get('char', '?')} "
                     f"(CHAR_ID {meta.get('char_id', '?')}); motion "
                     f"{r['motion']}, move ids {r['ids'] or '-'}; "
                     f"per-leg hits {r['counts']}"),
        }
        prev = existing.get(r["address"].lower())
        if prev is None:
            doc.setdefault("entries", []).append(entry)
            existing[r["address"].lower()] = entry
            added.append(entry)
        elif prev.get("result") != entry["result"]:
            if a.force:
                prev.update(entry)
                changed.append(entry)
            else:
                conflicts.append((prev, entry))
        else:
            prev.update(entry)          # same verdict, fresher evidence
            changed.append(entry)

    doc["entries"].sort(key=lambda e: int(e["address"], 16))

    print(f"{a.log.name}: {len(rows)} BPVERIFY rows "
          f"({len(added)} new, {len(changed)} refreshed, "
          f"{len(skipped)} skipped as unreached/uninteresting, "
          f"{len(conflicts)} CONFLICTING)")
    for e in added:
        print(f"  + {e['address']}  {e['name'] or '(uncatalogued)':32} {e['result']}")
    for prev, new in conflicts:
        print(f"  ! {new['address']}  overlay says {prev.get('result')!r}, "
              f"this run says {new['result']!r} -- left alone. Decide which is "
              f"right, then re-run with --force.")

    if conflicts and not a.force:
        print("\nrefusing to write while a result disagrees with the overlay.",
              file=sys.stderr)
        return 1
    if not a.apply:
        print("\ndry run. Re-run with --apply to write.")
        return 0

    OVERLAY.write_text(json.dumps(doc, indent=2) + "\n")
    print(f"\nwrote {OVERLAY.relative_to(REPO)} ({len(doc['entries'])} entries)")
    print("Now regenerate the catalogue:  python3 tools/gen_breakpoints.py")
    return 0


if __name__ == "__main__":
    sys.exit(main())
