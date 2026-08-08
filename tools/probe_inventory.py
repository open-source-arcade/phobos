#!/usr/bin/env python3
"""Classify every probe by whether re-running it could FAIL, and audit the doc.

docs/probe-inventory.md's method is right and its numbers were not: it said
"92 probes" when 155 existed, because the classification was done by hand once
and nothing re-derived it. A count that can only be refreshed by hand is a count
that will be 63 behind, and a stale number in a doc is read as current -- which
is the failure `doc_links.py` and `todo-check.py` both exist to prevent, and
this one had no equivalent.

So the classification becomes a tool with a --check mode, the same shape as
wakeup_tables_from_rom.py and rewrite_annotations_hw.py: re-derive from the
authoritative source (the probe files), diff against the committed copy (the
doc's own table), and report what disagrees.

THE TEST, unchanged from the doc, because the doc's method is the good part:

  A probe is worth keeping if re-running it can fail. That needs a harness
  (`Dev.begin{require = ...}` / `Timeline.run{}`, so a wrong rig aborts with a
  named cause instead of measuring the wrong character) and ASSERTIONS (so the
  run has a verdict rather than a printout). A probe with neither is not a
  check, it is a transcript of an afternoon.

    regression   harness + 3 or more assertions
    historical   harness, 0-2 assertions -- a citation behind a finding in docs/
    no harness   cannot abort on a wrong rig; trust nothing a re-run says
    superseded   a _v2 exists beside it

TWO CORRECTIONS TO THE ORIGINAL CLASSIFIER, both from defects it recorded
against itself:

  1. HAND-ROLLED ASSERTION HELPERS COUNT. The 2026-08-02 audit filed
     `savestate/verify_savestate_paths` under "no harness" because it rolls its
     own `check()` (10 call sites) instead of calling `Dev.check`, and then had
     to correct it in prose. A classifier whose known false positive is written
     underneath it is a classifier that will misfile the next one the same way.
     Calls to a probe-local `check`-ish function are counted as assertions.

  2. A CONSTANT ASSERTION IS NOT AN ASSERTION. `Dev.check(run, true, ...)`
     prints `SUMMARY: 1 passed, 0 failed` whether the instrument armed or not.
     The doc found six probes whose ONLY final assertion was that, and calls
     them "worse than an absent check because it reads as evidence". They are
     counted separately here rather than inflating the regression class.

Run:
    python3 tools/probe_inventory.py            # the table, and the lists
    python3 tools/probe_inventory.py --check    # exit 1 if the doc disagrees
    python3 tools/probe_inventory.py --update   # rewrite the doc's count table

WHAT --check COMPARES: the four class counts and the probe total, read out of
the markdown table in docs/probe-inventory.md. It does NOT check the prose --
the doc's value is its argument, and a tool that tried to police prose would
either be trivially satisfiable or wrong. It checks the numbers, which are the
part that rots silently.
"""

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROBE_DIR = os.path.join(ROOT, "scripts", "probes")
DOC = os.path.join(ROOT, "docs", "probe-inventory.md")

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
# REUSED, NOT REIMPLEMENTED. `find_begin` strips Lua comments and balances the
# braces, which is what stops a probe's HEADER PROSE about Dev.begin being read
# as a Dev.begin call -- four probes matched a sentence before that landed
# (2026-08-08). A second copy of that logic here would drift from it.
from probe_headers import find_begin, strip_lua_comments   # noqa: E402

RE_DEV_CHECK = re.compile(r"Dev\.check\s*\(\s*run\s*,\s*([^\n]*)")
RE_LOCAL_CHECKER = re.compile(
    r"local\s+function\s+([A-Za-z_]\w*check\w*)\s*\(", re.I
)
RE_CONST_TRUE = re.compile(r"true\b")


def probe_files():
    for dirpath, _dirnames, filenames in os.walk(PROBE_DIR):
        for name in sorted(filenames):
            if name.endswith(".lua"):
                yield os.path.join(dirpath, name)


def classify(path, all_names):
    """Return a record for one probe."""
    rel = os.path.relpath(path, ROOT)
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        text = handle.read()

    kind, _body = find_begin(text)
    code = strip_lua_comments(text)

    # Dev.check calls, split into real and constant.
    args = RE_DEV_CHECK.findall(code)
    const = sum(1 for a in args if RE_CONST_TRUE.match(a.strip()))
    real = len(args) - const

    # A probe-local assertion helper, and its call sites. The DEFINITION is not
    # a call, so it is subtracted -- counting it would give every such probe one
    # free assertion it never makes.
    for helper in set(RE_LOCAL_CHECKER.findall(code)):
        calls = len(re.findall(r"\b%s\s*\(" % re.escape(helper), code)) - 1
        if calls > 0:
            real += calls

    stem = os.path.basename(path)[:-4]
    superseded = (stem + "_v2") in all_names

    if superseded:
        cls = "superseded"
    elif kind is None:
        cls = "no harness"
    elif real >= 3:
        cls = "regression"
    else:
        cls = "historical"

    return {
        "rel": rel, "class": cls, "asserts": real, "const": const,
        "harness": kind, "only_constant": real == 0 and const > 0,
    }


def inventory():
    paths = list(probe_files())
    names = set(os.path.basename(p)[:-4] for p in paths)
    return [classify(p, names) for p in paths]


ORDER = ["regression", "historical", "no harness", "superseded"]

MEANING = {
    "regression": "harness + 3 or more assertions. Re-runnable, can fail. Keep.",
    "historical": "harness, 0-2 assertions. Answered a question that is now in a "
                  "doc. Keep the doc; the probe is a citation.",
    "no harness": "cannot abort on a wrong rig. Trust nothing a re-run says "
                  "without reading it first.",
    "superseded": "a `_v2` exists beside it.",
}


def counts(records):
    out = dict((c, 0) for c in ORDER)
    for r in records:
        out[r["class"]] += 1
    return out


# The doc's table rows look like:  | **regression** | 53 | meaning |
RE_ROW = re.compile(r"^\|\s*\*{0,2}([a-z ]+?)\*{0,2}\s*\|\s*(\d+)\s*\|", re.M)
RE_TOTAL = re.compile(r"^(\d+) probes in `scripts/probes/`", re.M)


def doc_counts():
    """(counts, total) as the doc currently claims them, or (None, None)."""
    if not os.path.exists(DOC):
        return None, None
    with open(DOC, "r", encoding="utf-8") as handle:
        text = handle.read()
    got = {}
    for name, n in RE_ROW.findall(text):
        if name in ORDER:
            got[name] = int(n)
    total = RE_TOTAL.search(text)
    return (got or None), (int(total.group(1)) if total else None)


def render_table(c, total):
    lines = ["| class | n | meaning |", "|---|---:|---|"]
    for k in ORDER:
        lines.append("| **%s** | %d | %s |" % (k, c[k], MEANING[k]))
    lines.append("")
    lines.append("Re-derive with `python3 tools/probe_inventory.py`; "
                 "`--check` fails when this table and the tree disagree. "
                 "Total %d." % total)
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true",
                    help="exit 1 when docs/probe-inventory.md's numbers disagree")
    ap.add_argument("--update", action="store_true",
                    help="rewrite the doc's count table and total in place")
    ap.add_argument("--list", metavar="CLASS",
                    help="print the files in one class")
    args = ap.parse_args()

    records = inventory()
    c = counts(records)
    total = len(records)

    if args.list:
        for r in records:
            if r["class"] == args.list:
                print("%-62s %d assertions" % (r["rel"], r["asserts"]))
        return 0

    print(render_table(c, total))
    print()

    only_const = [r for r in records if r["only_constant"]]
    if only_const:
        # A CONSTANT IS NOT A CHECK, and this list is the reason the regression
        # count is not simply "has assertions". Printed always, because it is
        # the one class where a probe LOOKS green on every run.
        print("%d probe(s) whose only Dev.check(run, ...) is a constant `true` "
              "-- these print SUMMARY: 1 passed whether the instrument armed or "
              "not:" % len(only_const))
        for r in only_const:
            print("    %-58s %d constant" % (r["rel"], r["const"]))
        print()

    no_harness = [r for r in records if r["class"] == "no harness"]
    if no_harness:
        print("%d probe(s) with no harness -- a wrong rig cannot abort them:"
              % len(no_harness))
        for r in no_harness:
            print("    %s" % r["rel"])
        print()

    if args.update:
        with open(DOC, "r", encoding="utf-8") as handle:
            text = handle.read()
        start = text.find("| class | n | meaning |")
        if start < 0:
            print("FAIL cannot find the count table in %s" % DOC)
            return 1
        end = text.find("\n\n", start)
        end = len(text) if end < 0 else end
        text = text[:start] + render_table(c, total) + text[end:]
        text = RE_TOTAL.sub("%d probes in `scripts/probes/`" % total, text, count=1)
        with open(DOC, "w", encoding="utf-8") as handle:
            handle.write(text)
        print("updated %s" % os.path.relpath(DOC, ROOT))
        return 0

    if args.check:
        claimed, claimed_total = doc_counts()
        # A DOC THAT CANNOT BE PARSED IS A FAILURE, NOT A SKIP. "nothing to
        # check" when the input is absent is the exact defect selftest_check.py
        # was written to close.
        if claimed is None or claimed_total is None:
            print("FAIL cannot read the counts from %s -- the table or the "
                  "total line has moved, so nothing was compared"
                  % os.path.relpath(DOC, ROOT))
            return 1
        bad = []
        if claimed_total != total:
            bad.append("total: doc says %d, tree has %d"
                       % (claimed_total, total))
        for k in ORDER:
            if claimed.get(k) != c[k]:
                bad.append("%s: doc says %s, tree has %d"
                           % (k, claimed.get(k), c[k]))
        if bad:
            for b in bad:
                print("FAIL %s" % b)
            print("\nRe-derive with: python3 tools/probe_inventory.py --update")
            return 1
        print("docs/probe-inventory.md's counts match the tree")
    return 0


if __name__ == "__main__":
    sys.exit(main())
