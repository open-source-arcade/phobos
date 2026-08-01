#!/usr/bin/env python3
"""Accumulate observed +0x140 sub-state transitions, and reconcile against ROM.

WHY THIS EXISTS
    We know all 28 sub-states are reachable (every even value 0..54 has an
    immediate writer) and we know how each is ENTERED. We do not know the paths
    the game actually walks. A single capture visits about four states, so this
    is not a question one run answers -- it is a coverage problem, and coverage
    problems need an artifact that accumulates rather than a log that scrolls.

    So: probes emit `EDGE from to dwell st1 landed` lines, this merges them into
    docs/substate-graph.json, and every run makes the picture more complete
    instead of replacing it.

THE RECONCILIATION IS THE POINT, not the tally. Two questions have standing
answers here and neither is answerable from observations alone:

  * which states are reachable in ROM but have NEVER been observed -- the todo
    list, and the honest denominator for any claim about "the" knockdown arc.

  * which observed edges NO known writer explains. Five sites write +0x140 from
    a register (3x clr.b, 2x move.b d0) rather than an immediate, so they can
    produce transitions the static map cannot predict. An unexplained edge is
    the tell that one of those five is involved, and is worth more than a
    dozen confirmations of an edge we already predicted.

ATTRIBUTION IS FREE FOR MOST STATES. 21 of the 28 values have exactly one
writer site in the whole ROM, so observing the value IS the attribution - no
exec hook required. Only 4, 0, 32, 14, 20, 22 and 54 are ambiguous, and those
are the only ones that would ever justify hooking.

    tools/substate_graph.py --ingest run.log      # merge a probe log
    tools/substate_graph.py --report              # coverage + what is missing
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import jump_tables as jt   # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
GRAPH = ROOT / "docs" / "substate-graph.json"
DISPATCH = 0x0247FA


def rom_writers() -> dict[int, list[int]]:
    """value -> sites that write it to +0x140 with an immediate."""
    img = jt.load_image()
    out: dict[int, list[int]] = {}
    for i in range(0, len(img) - 5, 2):
        if (img[i] << 8 | img[i + 1]) == 0x1D7C and (img[i + 4] << 8 | img[i + 5]) == 0x0140:
            out.setdefault((img[i + 2] << 8) | img[i + 3], []).append(i)
    return out


def rom_indirect() -> list[int]:
    """Sites writing +0x140 from a register or clearing it - unpredictable."""
    img = jt.load_image()
    out = []
    for i in range(0, len(img) - 3, 2):
        op = img[i] << 8 | img[i + 1]
        if op in (0x1D40, 0x1D41, 0x1D42, 0x422E) and (img[i + 2] << 8 | img[i + 3]) == 0x0140:
            out.append(i)
    return out


def rom_states() -> list[int]:
    img = jt.load_image()
    base = jt.table_base_for_jmp(img, DISPATCH)
    return [i * 2 for i in range(len(jt.resolve_table(img, base, 64)))]


def load() -> dict:
    if GRAPH.exists():
        return json.loads(GRAPH.read_text())
    return {"edges": {}, "terminals": {}, "runs": 0}


def save(g: dict) -> None:
    GRAPH.parent.mkdir(parents=True, exist_ok=True)
    GRAPH.write_text(json.dumps(g, indent=2, sort_keys=True) + "\n")


def run_verdict(text: str) -> tuple[bool, str]:
    """Did the run that produced this log actually pass its own checks?

    A CAPTURE WITH NO SANITY IS NOT DATA. The probe already gates on things
    like "a knockdown sub-state was really entered" and "the attacker really
    left the ground" - and without this, a run where the sweep whiffed would
    still emit a tidy EDGE list describing an interaction that never happened,
    and it would be merged into the accumulating graph indistinguishably from a
    good one. Poisoning a coverage artifact is worse than recording nothing,
    because the number keeps going up.
    """
    m = re.search(r"SUMMARY:\s*(\d+)\s*passed,\s*(\d+)\s*failed", text)
    if not m:
        return False, "no SUMMARY line - the run did not finish"
    passed, failed = int(m.group(1)), int(m.group(2))
    if passed == 0:
        return False, "0 checks passed - the run proved nothing"
    if failed:
        return False, f"{failed} check(s) failed"
    return True, f"{passed} passed, 0 failed"


def ingest(path: Path, g: dict, force: bool = False) -> int:
    text = path.read_text(errors="replace")
    ok, why = run_verdict(text)
    print(f"run verdict: {why}")
    if not ok and not force:
        print("REFUSED - not merging a run that did not pass its own checks.")
        print("           re-run it, or pass --force if you know why it failed")
        print("           and want the edges anyway.")
        return 0
    if not ok:
        print("forced: merging anyway, and recording that this run was unclean")
        g.setdefault("unclean_runs", 0)
        g["unclean_runs"] += 1
    n = 0
    for line in text.splitlines():
        m = re.match(r"^\s*EDGE (\d+) (\d+) (\d+) (\d+) (\d+)\s*$", line)
        if m:
            a, b, dwell, st1, landed = (int(x) for x in m.groups())
            e = g["edges"].setdefault(f"{a}->{b}", {"count": 0, "dwell": [], "st1": [], "landed": []})
            e["count"] += 1
            # Keep the observed dwells rather than an average: a state that is
            # sometimes 1 tick and sometimes 70 is a different fact from one
            # that is always 35, and a mean hides exactly that.
            for k, v in (("dwell", dwell), ("st1", st1), ("landed", landed)):
                if v not in e[k]:
                    e[k].append(v)
                    e[k].sort()
            n += 1
            continue
        m = re.match(r"^\s*EDGE_TERMINAL (\d+) (\d+) (\d+) (\d+)\s*$", line)
        if m:
            a, dwell, st1, landed = (int(x) for x in m.groups())
            t = g["terminals"].setdefault(str(a), {"count": 0, "dwell": []})
            t["count"] += 1
            if dwell not in t["dwell"]:
                t["dwell"].append(dwell)
                t["dwell"].sort()
            n += 1
    if n:
        g["runs"] += 1
    return n


def report(g: dict) -> None:
    states = rom_states()
    writers = rom_writers()
    indirect = rom_indirect()

    seen: set[int] = set()
    for key in g["edges"]:
        a, b = key.split("->")
        seen.add(int(a))
        seen.add(int(b))
    seen |= {int(k) for k in g["terminals"]}

    print(f"substate graph: {g['runs']} run(s), {len(g['edges'])} distinct edge(s)")
    print(f"states observed: {len(seen)} of {len(states)}"
          f"   ({100 * len(seen) // max(len(states), 1)}%)\n")

    if g["edges"]:
        print("observed transitions")
        for key in sorted(g["edges"], key=lambda k: (-g["edges"][k]["count"], k)):
            e = g["edges"][key]
            a, b = (int(x) for x in key.split("->"))
            w = writers.get(b, [])
            # 21 of 28 values have exactly one writer, so the value alone
            # attributes the edge. Say so, and say when it does not.
            if len(w) == 1:
                why = f"via 0x{w[0]:06X}"
            elif len(w) > 1:
                why = f"{len(w)} possible writers - ambiguous"
            else:
                why = "NO IMMEDIATE WRITER - one of the register writes?"
            print(f"  {key:>10}  x{e['count']:<3} dwell {e['dwell']}  {why}")
        print()

    if g["terminals"]:
        print("states the capture ended in (not necessarily terminal)")
        for k in sorted(g["terminals"], key=int):
            print(f"  {k:>4}  x{g['terminals'][k]['count']}  dwell {g['terminals'][k]['dwell']}")
        print()

    missing = [s for s in states if s not in seen]
    print(f"reachable in ROM, never observed: {len(missing)}")
    if missing:
        rows = []
        for s in missing:
            w = writers.get(s, [])
            rows.append(f"    {s:>3}  {len(w)} writer(s)"
                        + (f"  first 0x{w[0]:06X}" if w else "  (no immediate writer)"))
        print("\n".join(rows))
    print(f"\n{len(indirect)} site(s) write +0x140 from a register or clear it: "
          + ", ".join(f"0x{a:06X}" for a in indirect))
    print("  an observed edge with no immediate writer points at one of these.")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ingest", type=Path, help="probe log containing EDGE lines")
    ap.add_argument("--report", action="store_true")
    ap.add_argument("--force", action="store_true",
                    help="merge even if the run failed its own checks")
    a = ap.parse_args()
    if not a.ingest and not a.report:
        ap.error("give --ingest and/or --report")
    g = load()
    if a.ingest:
        n = ingest(a.ingest, g, a.force)
        save(g)
        print(f"ingested {n} edge line(s) from {a.ingest}\n")
    if a.report:
        report(g)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
