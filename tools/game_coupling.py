#!/usr/bin/env python3
"""Measure how game-specific each Lua module is, and how it got that way.

The question this answers: if another FBNeo game were to reuse this stack,
which files port for free, which need a new binding table, and which are
VSAV to the bone?

Eyeballing gets this wrong in one specific direction. A module with no hex
literals *looks* portable, but if it requires `scripts.state.memory-map` it
is just as pinned to VSAV -- it has merely routed its coupling through a
name. So the classification is transitive over the require graph:

  DIRECT    the file itself names VSAV: a work-RAM address literal, a
            character name, a driver name, or a `vsav.*` emulator binding.
  INDIRECT  no VSAV token of its own, but it requires (transitively) a
            module that has one. This is the interesting bucket: these
            files port the moment their dependency is swapped for a
            per-game binding table.
  AGNOSTIC  no VSAV token anywhere in its require closure. Portable today.

INDIRECT is the payoff estimate and DIRECT is the bill. Reporting only the
first is how "80% is already generic" gets claimed about a stack where
every one of those files reads VSAV offsets one call away.

Usage:
  python3 tools/game_coupling.py                 # summary by directory
  python3 tools/game_coupling.py --detail state  # per-file, one directory
  python3 tools/game_coupling.py --list DIRECT   # every file in one class
  python3 tools/game_coupling.py --why FILE      # why FILE is classified so
  python3 tools/game_coupling.py --json          # machine-readable
  python3 tools/game_coupling.py --check         # see below

--check is a REGRESSION gate, not a quality gate. It fails if a file
recorded as AGNOSTIC in tools/game_coupling_baseline.json has since
acquired VSAV coupling. Its purpose is to stop the game-agnostic core
from being quietly re-coupled -- which is the failure that cannot be seen
in a diff, because adding one `require` at the top of a file is invisible.

Stdlib only, per the repo's tools/ rule.
"""

import argparse
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(ROOT, "scripts")
BASELINE = os.path.join(ROOT, "tools", "game_coupling_baseline.json")

# Directories that are not part of the shipping stack. `legacy/` and
# `archive/` are kept for reference and would drag the numbers around
# without telling us anything about the code that runs.
SKIP_DIRS = {"legacy", "archive"}

# ---------------------------------------------------------------------
# What counts as naming VSAV
# ---------------------------------------------------------------------
# Each signal is a (name, regex, note) triple. The note is what gets shown
# by --why, because "this file is DIRECT" is useless without the token.

# CPS2 68000 work RAM is 0xFF0000-0xFFFFFF, so a literal in that range is a
# VSAV address -- except when it is the colour white, or red, or yellow.
# 0xFFFF00 appears 52 times in this repo and every one is yellow text.
#
# A range rule does NOT separate them: memory-map.lua's own lowest address is
# 0xFF2F13, below every colour-looking literal in ui/. So the split is by
# CONTEXT -- an address and a colour are written in different company. Lines
# carrying colour vocabulary are excluded, and the exclusion is measurable
# (--audit-colour prints every literal it dropped, so a real address wrongly
# dropped is visible rather than silent).
# The trailing (?![0-9A-Fa-f]) is load-bearing: 0xFFFFFF00 and 0xFFFF00FF are
# 8-digit ARGB colours, and without it they match on their first six digits.
RE_WORKRAM = re.compile(r"0x[Ff][Ff][0-9A-Fa-f]{4}(?![0-9A-Fa-f])")
# NOTE: "palette" is deliberately NOT in this list. VSAV has real work-RAM
# addresses named PALETTE_BASE / PALETTE_CONTROL / PALETTE_RAM_PTR /
# P2_CHAR_PALETTE, and including the word dropped all five as colours --
# caught by --audit-colour, which is why that mode exists.
RE_COLOUR_CTX = re.compile(
    r"colou?r|\brgba?\b|\bargb\b|tint|stroke|\bhue\b|"
    r"\bwhite\b|\byellow\b|\bcyan\b|\bmagenta\b|"
    r"gui\.text|drawtext",
    re.I)

# The 15 playable characters plus Shadow/Oboro. Word-bounded and
# case-insensitive. `Bishamon`/`Lei-Lei` etc. appear in vocab tables.
CHARS = [
    "demitri", "morrigan", "felicia", "bishamon", "lilith", "sasquatch",
    "anakaris", "victor", "jedah", "zabel", "gallon", "aulbath",
    "qbee", "q_bee", "lei-lei", "leilei", "shadow", "oboro",
]
RE_CHAR = re.compile(r"\b(" + "|".join(CHARS) + r")\b", re.I)

# FBNeo driver short names for every VSAV region/revision. This is the
# exact set the five C++ kSupported[] copies carry.
RE_DRIVER = re.compile(r"\"(vsav|vsava|vsavh|vsavj|vsavu|vsavd|vsavae)\"|'(vsav|vsava|vsavh|vsavj|vsavu|vsavd|vsavae)'")

# The `vsav.*` Lua namespace is a game-specific emulator binding by name.
RE_VSAVAPI = re.compile(r"\bvsav\.[a-zA-Z_]")

SIGNALS = [
    ("workram", RE_WORKRAM, "0xFF---- work-RAM address literal"),
    ("char", RE_CHAR, "VSAV character name"),
    ("driver", RE_DRIVER, "VSAV driver short name"),
    ("vsavapi", RE_VSAVAPI, "vsav.* emulator binding"),
]

RE_REQUIRE = re.compile(r"require\s*\(?\s*['\"]([a-zA-Z0-9_.\-]+)['\"]")

# A comment line is not code. Counting a character name in a docstring as
# coupling would classify half of core/ as VSAV-specific on the strength of
# its prose, which is exactly the kind of number that makes a report
# untrustworthy. Strings still count -- a driver name lives in one.
RE_LINE_COMMENT = re.compile(r"^\s*--")


def strip_comments(text):
    """Drop -- line comments and --[[ ]] blocks, keeping line count stable."""
    out = []
    in_block = False
    for line in text.split("\n"):
        if in_block:
            if "]]" in line:
                in_block = False
                line = line.split("]]", 1)[1]
            else:
                out.append("")
                continue
        if "--[[" in line:
            head = line.split("--[[", 1)[0]
            rest = line.split("--[[", 1)[1]
            if "]]" in rest:
                line = head + rest.split("]]", 1)[1]
            else:
                in_block = True
                line = head
        elif RE_LINE_COMMENT.match(line):
            line = ""
        elif "--" in line:
            line = line.split("--", 1)[0]
        out.append(line)
    return "\n".join(out)


def module_name(path):
    """scripts/state/memory-map.lua -> scripts.state.memory-map"""
    rel = os.path.relpath(path, ROOT)
    return rel[:-4].replace(os.sep, ".") if rel.endswith(".lua") else None


def scan():
    files = {}
    for dirpath, dirnames, filenames in os.walk(SCRIPTS):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for fn in sorted(filenames):
            if not fn.endswith(".lua"):
                continue
            path = os.path.join(dirpath, fn)
            try:
                with open(path, "r", encoding="utf-8", errors="replace") as fh:
                    raw = fh.read()
            except OSError:
                continue
            code = strip_comments(raw)
            hits = {}
            dropped = []
            for name, rx, _note in SIGNALS:
                if name == "workram":
                    n = 0
                    for lineno, line in enumerate(code.split("\n"), 1):
                        found = rx.findall(line)
                        if not found:
                            continue
                        if RE_COLOUR_CTX.search(line):
                            dropped += [(lineno, f, line.strip()[:70]) for f in found]
                        else:
                            n += len(found)
                    if n:
                        hits[name] = n
                    continue
                found = rx.findall(code)
                if found:
                    hits[name] = len(found)
            reqs = sorted(set(RE_REQUIRE.findall(code)))
            files[module_name(path)] = {
                "path": os.path.relpath(path, ROOT),
                "lines": raw.count("\n") + 1,
                "signals": hits,
                "requires": reqs,
                "colour_dropped": dropped,
            }
    return files


def classify(files):
    """DIRECT if it names VSAV itself; INDIRECT if a dependency does."""
    for m, rec in files.items():
        rec["klass"] = "DIRECT" if rec["signals"] else None

    # Fixed-point over the require graph. Requires that resolve to nothing
    # in `files` are external (the emulator's own modules, i18n data), and
    # carry no coupling we can see -- recorded as unresolved, not assumed.
    changed = True
    guard = 0
    while changed and guard < 200:
        changed = False
        guard += 1
        for m, rec in files.items():
            if rec["klass"]:
                continue
            for dep in rec["requires"]:
                d = files.get(dep)
                if d and d["klass"] in ("DIRECT", "INDIRECT"):
                    rec["klass"] = "INDIRECT"
                    rec["via"] = dep
                    changed = True
                    break
    for rec in files.values():
        if not rec["klass"]:
            rec["klass"] = "AGNOSTIC"
    return files


def topdir(rec):
    parts = rec["path"].split(os.sep)
    return parts[1] if len(parts) > 2 else "(root)"


def summarise(files):
    dirs = {}
    for rec in files.values():
        d = dirs.setdefault(topdir(rec), {"DIRECT": 0, "INDIRECT": 0, "AGNOSTIC": 0, "lines": 0})
        d[rec["klass"]] += 1
        d["lines"] += rec["lines"]
    return dirs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--detail", metavar="DIR", help="per-file listing for one scripts/ subdirectory")
    ap.add_argument("--list", metavar="CLASS", choices=["DIRECT", "INDIRECT", "AGNOSTIC"])
    ap.add_argument("--why", metavar="FILE", help="explain one file's classification")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--audit-colour", action="store_true",
                    help="print every 0xFF literal dropped as a colour, so a real address wrongly dropped is visible")
    ap.add_argument("--check", action="store_true", help="fail if a baseline AGNOSTIC file gained coupling")
    ap.add_argument("--write-baseline", action="store_true")
    args = ap.parse_args()

    files = classify(scan())

    if args.audit_colour:
        n = 0
        for m in sorted(files):
            for lineno, lit, ctx in files[m]["colour_dropped"]:
                print("%-46s:%-5d %-10s %s" % (files[m]["path"], lineno, lit, ctx))
                n += 1
        print("-- %d literal(s) excluded as colours" % n)
        return 0

    if args.json:
        print(json.dumps(files, indent=2, sort_keys=True))
        return 0

    if args.why:
        want = args.why
        rec = files.get(want)
        if rec is None:
            for m, r in files.items():
                if r["path"].endswith(want) or m.endswith(want):
                    want, rec = m, r
                    break
        if rec is None:
            print("no such module: %s" % args.why)
            return 2
        print("%s\n  %s  (%d lines)" % (want, rec["klass"], rec["lines"]))
        if rec["signals"]:
            print("  names VSAV directly:")
            for name, rx, note in SIGNALS:
                if name in rec["signals"]:
                    print("    %-9s x%-4d %s" % (name, rec["signals"][name], note))
        if rec.get("via"):
            chain, cur, seen = [], want, set()
            while cur and cur not in seen:
                seen.add(cur)
                chain.append(cur)
                cur = files.get(cur, {}).get("via")
                if cur is None:
                    break
            last = chain[-1]
            tail = files.get(last, {}).get("requires", [])
            for dep in tail:
                if files.get(dep, {}).get("signals"):
                    chain.append(dep)
                    break
            print("  coupled through: %s" % " -> ".join(chain))
        return 0

    if args.list:
        rows = sorted([(r["path"], r["lines"]) for r in files.values() if r["klass"] == args.list])
        for p, n in rows:
            print("%6d  %s" % (n, p))
        print("-- %d files, %d lines" % (len(rows), sum(n for _, n in rows)))
        return 0

    if args.detail:
        rows = sorted([(r["klass"], r["path"], r["lines"], r)
                       for r in files.values() if topdir(r) == args.detail])
        if not rows:
            print("no files under scripts/%s" % args.detail)
            return 2
        for k, p, n, r in rows:
            sig = ",".join("%s=%d" % (a, b) for a, b in sorted(r["signals"].items()))
            via = r.get("via", "")
            print("%-9s %5d  %-52s %s%s" % (k, n, p, sig, ("via " + via) if via else ""))
        return 0

    if args.check or args.write_baseline:
        current = {m: r["klass"] for m, r in files.items()}
        if args.write_baseline:
            with open(BASELINE, "w") as fh:
                json.dump({"agnostic": sorted(m for m, k in current.items() if k == "AGNOSTIC")},
                          fh, indent=1, sort_keys=True)
                fh.write("\n")
            print("wrote baseline: %d AGNOSTIC modules" % sum(1 for k in current.values() if k == "AGNOSTIC"))
            return 0
        try:
            with open(BASELINE) as fh:
                base = json.load(fh)
        except OSError:
            print("FAIL no baseline; run --write-baseline")
            return 1
        regressed = []
        for m in base.get("agnostic", []):
            k = current.get(m)
            if k is None:
                continue  # deleted or renamed; not a coupling regression
            if k != "AGNOSTIC":
                regressed.append((m, k, files[m].get("via") or ",".join(files[m]["signals"])))
        if regressed:
            print("FAIL %d module(s) left the game-agnostic core:" % len(regressed))
            for m, k, why in regressed:
                print("  %-52s AGNOSTIC -> %-8s (%s)" % (m, k, why))
            return 1
        print("OK %d baseline AGNOSTIC modules still game-agnostic" % len(base.get("agnostic", [])))
        return 0

    dirs = summarise(files)
    print("%-12s %7s %8s %8s %8s   %s" % ("dir", "files", "DIRECT", "INDIR", "AGNOST", "agnostic share"))
    tot = {"DIRECT": 0, "INDIRECT": 0, "AGNOSTIC": 0}
    for d in sorted(dirs):
        v = dirs[d]
        n = v["DIRECT"] + v["INDIRECT"] + v["AGNOSTIC"]
        for k in tot:
            tot[k] += v[k]
        print("%-12s %7d %8d %8d %8d   %5.1f%%" %
              (d, n, v["DIRECT"], v["INDIRECT"], v["AGNOSTIC"], 100.0 * v["AGNOSTIC"] / n))
    n = sum(tot.values())
    print("%-12s %7d %8d %8d %8d   %5.1f%%" %
          ("TOTAL", n, tot["DIRECT"], tot["INDIRECT"], tot["AGNOSTIC"], 100.0 * tot["AGNOSTIC"] / n))
    return 0


if __name__ == "__main__":
    sys.exit(main())
