#!/usr/bin/env python3
"""Query and correlate harness observation streams (NDJSON).

Streams are written by scripts/dev/streams.lua: one record per line,
{"f":<frame>,"run":<id>,"t":<tag>,"d":{...}}. The frame number is the join
key within a run; the run id separates runs. This tool answers the
questions raw NDJSON makes awkward:

    # what's in these streams?
    tools/correlate.py dev-scripts/*.ndjson

    # everything around frame 187, +/- 5 frames
    tools/correlate.py dev-scripts/*.ndjson --at 187 --window 5

    # css.move records where the payload says moved=false
    tools/correlate.py dev-scripts/*.ndjson --tag css.move --where moved=false

    # for each css.random_slot record, the css.move records within 15 frames
    tools/correlate.py dev-scripts/*.ndjson --join css.random_slot css.move --window 15

    # same-tag payload diff between two runs (regression check)
    tools/correlate.py a.ndjson b.ndjson --diff css.move

Tags match exactly or as a dotted prefix ("ram" matches "ram.ff8839").
"""

import argparse
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path


def load(paths):
    records = []
    for path in paths:
        for lineno, line in enumerate(Path(path).read_text(errors="replace").splitlines(), 1):
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                print(f"! {path}:{lineno}: unparseable line skipped", file=sys.stderr)
                continue
            rec["_src"] = f"{Path(path).name}:{lineno}"
            records.append(rec)
    records.sort(key=lambda r: (r.get("run", ""), r.get("f", 0)))
    return records


def tag_matches(tag, want):
    return tag == want or tag.startswith(want + ".")


def parse_where(exprs):
    """field=value payload filters; values are parsed as JSON when they can be
    (so moved=false means boolean false, from=11 means the number)."""
    conds = []
    for e in exprs or []:
        field, _, raw = e.partition("=")
        if not _:
            sys.exit(f"--where takes field=value, got: {e}")
        try:
            val = json.loads(raw)
        except json.JSONDecodeError:
            val = raw
        conds.append((field, val))
    return conds


def matches(rec, tag, conds):
    if tag and not tag_matches(rec.get("t", ""), tag):
        return False
    d = rec.get("d")
    for field, val in conds:
        if not isinstance(d, dict) or d.get(field) != val:
            return False
    return True


def fmt(rec):
    return (f"f{rec.get('f', '?'):>6}  {rec.get('t', '?'):<18} "
            f"{json.dumps(rec.get('d'), sort_keys=True)}  [{rec.get('run', '?')}]")


def cmd_inventory(records):
    by_run = defaultdict(Counter)
    for r in records:
        by_run[r.get("run", "?")][r.get("t", "?")] += 1
    for run in sorted(by_run):
        frames = [r.get("f", 0) for r in records if r.get("run") == run]
        print(f"run {run}: {sum(by_run[run].values())} record(s), "
              f"frames {min(frames)}..{max(frames)}")
        for tag, n in sorted(by_run[run].items()):
            print(f"  {tag:<20} {n}")


def cmd_at(records, frame, window):
    hits = [r for r in records if abs(r.get("f", 0) - frame) <= window]
    for r in hits:
        print(fmt(r))
    print(f"-- {len(hits)} record(s) within {window} frame(s) of f{frame}")


def cmd_join(records, tag_a, tag_b, window):
    """For each A record, the B records within the frame window OF THE SAME
    RUN -- frames from different runs never correlate."""
    pairs = 0
    for a in (r for r in records if tag_matches(r.get("t", ""), tag_a)):
        near = [b for b in records
                if b.get("run") == a.get("run")
                and tag_matches(b.get("t", ""), tag_b)
                and abs(b.get("f", 0) - a.get("f", 0)) <= window]
        print(fmt(a))
        for b in near:
            print(f"    +{b.get('f', 0) - a.get('f', 0):+4d}  {fmt(b)}")
            pairs += 1
        if not near:
            print(f"    (no {tag_b} within {window} frame(s))")
    print(f"-- {pairs} pairing(s)")


def cmd_diff(records, tag):
    """Compare the payload SEQUENCE of one tag across runs, in frame order.
    Order-based, not frame-based: the same walk on a different day starts on
    a different absolute frame, but the sequence of what happened should
    match. Any divergence prints from its first point."""
    runs = defaultdict(list)
    for r in records:
        if tag_matches(r.get("t", ""), tag):
            runs[r.get("run", "?")].append(r)
    if len(runs) < 2:
        sys.exit(f"--diff needs the tag in at least two runs; found {len(runs)}")
    names = sorted(runs)
    base, others = names[0], names[1:]
    print(f"baseline: {base} ({len(runs[base])} record(s))")
    identical = True
    for other in others:
        a, b = runs[base], runs[other]
        n = max(len(a), len(b))
        for i in range(n):
            da = json.dumps(a[i].get("d"), sort_keys=True) if i < len(a) else "(absent)"
            db = json.dumps(b[i].get("d"), sort_keys=True) if i < len(b) else "(absent)"
            if da != db:
                identical = False
                # Name the FRAME each side diverged on, not just the record
                # index. The index says how far in it got; the frame is what you
                # can go and look at, and for a tape row it is the tick the
                # probe itself gated on.
                fa = f"f{a[i].get('f', '?')}" if i < len(a) else "-"
                fb = f"f{b[i].get('f', '?')}" if i < len(b) else "-"
                print(f"{other}: diverges at record {i} ({base} {fa}, {other} {fb}):")
                print(f"  {base}: {da}")
                print(f"  {other}: {db}")
                break
        else:
            print(f"{other}: identical sequence ({len(b)} record(s))")
    return 0 if identical else 1


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("streams", nargs="+", help="NDJSON stream files")
    ap.add_argument("--tag", help="restrict to a tag (exact or dotted prefix)")
    ap.add_argument("--where", action="append", metavar="FIELD=VALUE",
                    help="payload filter, repeatable (values parsed as JSON)")
    ap.add_argument("--at", type=int, metavar="FRAME",
                    help="records around this frame (see --window)")
    ap.add_argument("--window", type=int, default=0,
                    help="frame tolerance for --at / --join (default 0)")
    ap.add_argument("--join", nargs=2, metavar=("TAG_A", "TAG_B"),
                    help="for each TAG_A record, TAG_B records within --window frames")
    ap.add_argument("--diff", metavar="TAG",
                    help="compare this tag's payload sequence across runs; exit 1 on divergence")
    args = ap.parse_args()

    records = load(args.streams)
    conds = parse_where(args.where)
    if args.tag or conds:
        records = [r for r in records if matches(r, args.tag, conds)]

    if args.diff:
        return cmd_diff(records, args.diff)
    if args.join:
        cmd_join(records, args.join[0], args.join[1], args.window)
    elif args.at is not None:
        cmd_at(records, args.at, args.window)
    elif args.tag or conds:
        for r in records:
            print(fmt(r))
        print(f"-- {len(records)} record(s)")
    else:
        cmd_inventory(records)
    return 0


if __name__ == "__main__":
    sys.exit(main())
