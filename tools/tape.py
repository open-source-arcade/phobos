#!/usr/bin/env python3
"""Render an action tape: what a probe pressed, and what the game did, per tick.

Tapes are written by scripts/dev/tape.lua into the run's NDJSON stream (one
record per CHANGED tick, tagged "<probe>.tape"). This renders them as the thing
you actually want to read afterwards:

    $ tools/tape.py scripts/probes/moves/move_advantage_sweep.ndjson --hex box_id

    rep  tick  phase           input  p1_attacking  p2_hurt  box_id
    lp     33  attack          lp                1        0      00
    lp     38  attack          -                 1        1      01   <- p2_hurt 0->1, box_id 00->01
    lp     49  observe         -                 0        1      --

The right-hand annotation is the point: it names every field that changed on
that tick, so "box_id flipped on the exact tick p2_hurt did" is visible instead
of inferred. That specific observation is what solved the box_id capture bug
after three attempts of reasoning blind (docs/move-record-notes.md).

Two runs of the same probe should produce the same tape. Comparing them is the
cheapest available check that a difference is real rather than frameskip phase
noise (CLAUDE.md, "Run the control"):

    $ tools/tape.py a.ndjson --diff b.ndjson

Exits 1 when --diff finds a divergence, so it works in a shell chain.

Rows are change-only by construction, so a quiet stretch of the run collapses to
one line. The tick numbers are the probe's own TICK clock (frameskip ticks, not
drawn frames) -- do not correlate them against anything sampled per drawn frame.
"""

import argparse
import json
import sys
from collections import OrderedDict
from pathlib import Path

# Structural columns, in the order they should appear. Everything else is a
# watched value and follows, sorted, so two runs of the same probe render with
# the same column order.
LEAD = ("rep", "tick", "phase", "input")

MISSING = "--"


def load(paths):
    """Every record in every file, tagged with where it came from."""
    records = []
    for path in paths:
        p = Path(path)
        if not p.exists():
            sys.exit(f"no such stream: {path}")
        for lineno, line in enumerate(p.read_text(errors="replace").splitlines(), 1):
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                print(f"! {path}:{lineno}: unparseable line skipped", file=sys.stderr)
                continue
            records.append(rec)
    return records


def tape_rows(records, tag=None, run=None):
    """The tape payloads, in file order.

    Accepts both tape records ("<probe>.tape") and investigate.lua's change
    records ("<probe>.change"), which carry the same `input` column -- a probe
    written against either module should render with the same tool rather than
    needing to know which one recorded it.
    """
    rows = []
    for rec in records:
        t = rec.get("t", "")
        if tag:
            if t != tag and not t.startswith(tag + "."):
                continue
        elif not (t.endswith(".tape") or t.endswith(".change")):
            continue
        if run and rec.get("run") != run:
            continue
        d = rec.get("d")
        if not isinstance(d, dict):
            continue
        row = dict(d)
        row.setdefault("_run", rec.get("run", "?"))
        # A tape row carries its own tick. An investigate .change row does too;
        # anything else falls back to the stream's frame stamp so the row still
        # has a clock rather than sorting arbitrarily.
        if "tick" not in row:
            row["tick"] = rec.get("f", 0)
        rows.append(row)
    return rows


def columns(rows, explicit=None):
    if explicit:
        return explicit
    seen = OrderedDict()
    for k in LEAD:
        if any(k in r for r in rows):
            seen[k] = True
    rest = set()
    for r in rows:
        for k in r:
            if k not in seen and not k.startswith("_"):
                rest.add(k)
    for k in sorted(rest):
        seen[k] = True
    return list(seen)


def render_value(v, key, hex_fields):
    if v is None:
        return MISSING
    if key in hex_fields and isinstance(v, int):
        return f"{v:02x}"
    if isinstance(v, bool):
        return "1" if v else "0"
    return str(v)


def changes(prev, row, cols, hex_fields):
    """Which fields changed against the previous row, rendered as `k a->b`.

    `tick` is excluded (it changes every row by definition) and so is `rep`,
    whose change is already obvious from the leading column and would otherwise
    annotate every rep boundary with noise.
    """
    if prev is None:
        return ""
    out = []
    for k in cols:
        if k in ("tick", "rep"):
            continue
        a, b = prev.get(k), row.get(k)
        if a != b:
            out.append(f"{k} {render_value(a, k, hex_fields)}->"
                       f"{render_value(b, k, hex_fields)}")
    return ", ".join(out)


def render(rows, cols, hex_fields, out=print, annotate=True):
    if not rows:
        out("(no tape rows)")
        return
    width = {}
    for k in cols:
        width[k] = max([len(k)] + [len(render_value(r.get(k), k, hex_fields)) for r in rows])

    head = []
    for k in cols:
        head.append(k.ljust(width[k]) if k in ("rep", "phase", "input")
                    else k.rjust(width[k]))
    out("  ".join(head).rstrip())

    prev = None
    for r in rows:
        cells = []
        for k in cols:
            v = render_value(r.get(k), k, hex_fields)
            cells.append(v.ljust(width[k]) if k in ("rep", "phase", "input")
                         else v.rjust(width[k]))
        line = "  ".join(cells).rstrip()
        if annotate:
            note = changes(prev, r, cols, hex_fields)
            if note:
                line = f"{line}   <- {note}"
        out(line)
        prev = r


def key_of(row, cols):
    """A row's comparable content: everything but the absolute tick.

    Order-based rather than tick-based on purpose, the same reasoning
    correlate.py --diff uses: the same probe on a different day starts from a
    different absolute tick, but the SEQUENCE of what happened should match.
    """
    return tuple((k, row.get(k)) for k in cols if k not in ("tick",))


def cmd_diff(rows_a, rows_b, cols, hex_fields, label_a, label_b):
    n = max(len(rows_a), len(rows_b))
    for i in range(n):
        a = rows_a[i] if i < len(rows_a) else None
        b = rows_b[i] if i < len(rows_b) else None
        ka = key_of(a, cols) if a else None
        kb = key_of(b, cols) if b else None
        if ka != kb:
            print(f"diverges at tape row {i}:")
            for label, row in ((label_a, a), (label_b, b)):
                if row is None:
                    print(f"  {label}: (absent -- tape ended after {i} row(s))")
                else:
                    cells = ", ".join(
                        f"{k}={render_value(row.get(k), k, hex_fields)}" for k in cols)
                    print(f"  {label}: {cells}")
            return 1
    print(f"identical: {len(rows_a)} row(s), same sequence in both tapes")
    return 0


def main():
    ap = argparse.ArgumentParser(
        description=__doc__.splitlines()[0],
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="\n".join(__doc__.splitlines()[1:]))
    ap.add_argument("streams", nargs="+", help="NDJSON stream file(s)")
    ap.add_argument("--tag", help="tape tag (default: any *.tape or *.change)")
    ap.add_argument("--run", help="restrict to one run id")
    ap.add_argument("--rep", help="restrict to one rep label")
    ap.add_argument("--columns", help="comma-separated column order")
    ap.add_argument("--hex", default="", metavar="FIELDS",
                    help="comma-separated fields to render as two-digit hex")
    ap.add_argument("--no-annotate", action="store_true",
                    help="omit the '<- field a->b' change notes")
    ap.add_argument("--diff", metavar="OTHER.ndjson",
                    help="compare against another run's tape; exit 1 if they diverge")
    args = ap.parse_args()

    hex_fields = {f for f in args.hex.split(",") if f}
    explicit = [c for c in args.columns.split(",")] if args.columns else None

    rows = tape_rows(load(args.streams), args.tag, args.run)
    if args.rep:
        rows = [r for r in rows if str(r.get("rep")) == args.rep]
    cols = columns(rows, explicit)

    if args.diff:
        other = tape_rows(load([args.diff]), args.tag, None)
        if args.rep:
            other = [r for r in other if str(r.get("rep")) == args.rep]
        # One column set across both, or a field present in only one tape would
        # be invisible to the comparison -- which is exactly a difference.
        cols = columns(rows + other, explicit)
        return cmd_diff(rows, other, cols, hex_fields,
                        Path(args.streams[0]).name, Path(args.diff).name)

    # Several runs in one file render as separate tapes; interleaving them would
    # produce change annotations that compare across runs, which is nonsense.
    runs = []
    for r in rows:
        if r.get("_run") not in runs:
            runs.append(r.get("_run"))
    for i, run in enumerate(runs):
        if len(runs) > 1:
            if i:
                print()
            print(f"== run {run} ==")
        render([r for r in rows if r.get("_run") == run], cols, hex_fields,
               annotate=not args.no_annotate)
    return 0


if __name__ == "__main__":
    sys.exit(main())
