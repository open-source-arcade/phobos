#!/usr/bin/env python3
"""Index the CUT CONTENT the annotations already document, classified by WHY.

    python3 tools/cut_content_index.py              # the table
    python3 tools/cut_content_index.py --summary    # counts per class
    python3 tools/cut_content_index.py --class "NO CALLER"
    python3 tools/cut_content_index.py --check      # non-zero exit if empty

WHY A TOOL AND NOT A LIST. Every count in docs/cut-content-index.md is a
number this prints, because a count written into prose is stale the moment
someone adds an annotation and is read as current anyway. The doc cites the
command; this owns the answer.

WHAT COUNTS, AND WHY THE OBVIOUS FILTER IS WRONG. Searching comments for
"unused" returns 127 entries of which 111 are PASSING MENTIONS -- e.g.
0x014E64's comment corrects a note "saying bit 15 is unused", which is a claim
about a different file, not about that address being dead. "Dead" is worse:
0x051A92's comment is "Check if opponents RED Health is 0x00, Dead". So the
filter is (a) a label carrying the project's own UNUSED/UNREACHABLE/DEAD
convention, or (b) a comment making a DEFINITE dead-statement -- no caller,
nothing writes the gate, unreachable in practice, vestigial, dead in shipped
data. Everything else is excluded on purpose and `--loose` shows what that
costs -- and for PALETTES it is the lens you want: the `_unused` label
convention is applied inconsistently, so ~48 palette entries (Dark Gallon's
status-effect set, the Dark Force stage alternates) carry the marker in their
COMMENT only and the strict filter drops them. Code entries do not have this
problem; their comments make argued dead-statements.

THE CLASSES ARE THE POINT. "Dead" is not one thing, and the class says what
evidence would overturn it:
  NO CALLER           nothing jsr/jmp's it. A caller through a RAM pointer
                      would overturn it -- the scans behind these are static.
  GATE NEVER WRITTEN  the code is reachable but its condition byte is never
                      set. A writer through another base register would too.
  DATA NEVER PRESENT  the branch tests a value no shipped record carries.
  UNUSED ALIAS        a real table row for an id the game never selects.
  UNREACHABLE BRANCH  a branch inside live code that cannot be taken.
  VESTIGIAL           mechanically complete, never triggered on this revision.
  UNUSED DATA         art/palette/table entries the game never reads.
"""
import argparse, collections, json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HW = os.path.join(ROOT, "..", "fbneo-rr", "annotations", "vsavj-hw.json")
DOCS = os.path.join(ROOT, "docs")

LABEL = re.compile(r"UNUSED|UNREACHABLE|_DEAD|DeadGate|_unused", re.I)
# TWO PHRASES USE THE WORD "DEAD" ABOUT SOMETHING ELSE ENTIRELY, and both were
# in the first output of this tool as false positives:
#   "Check if opponents RED Health is 0x00, Dead"  -- 0x051A92, 0x060A2A
#   "DEAD ZONE - leave +0x120 alone"               -- 0x022160, input hysteresis
# Excluded by phrase rather than by tightening \bDEAD\b, because the word is
# genuinely load-bearing elsewhere ("dead code", "DEAD.", "dead in shipped
# data") and a cleverer regex would drop those too.
NOT_DEAD = re.compile(r",\s*Dead\b|DEAD ZONE", re.I)
STRONG = re.compile(
    r"\bDEAD\b"
    r"|no caller|has no caller"
    r"|nothing in the (?:whole )?4\s*MB image"
    r"|zero\s+`?jsr`?"
    r"|never (?:written|set) non-zero"
    r"|nothing (?:writes|ever writes)|nothing in the rom writes"
    r"|unreachable"
    r"|\bvestigial\b"
    r"|never fires|does not fire|no execution command"
    r"|dead code|dead in shipped data"
    r"|implemented and unreachable", re.I)


def classify(label: str, comment: str) -> str:
    t = comment.lower()
    if re.search(r"palette|\bpal_\b|RGB444", label + comment, re.I): return "UNUSED DATA"
    if "walk_speed" in label.lower():                                return "UNUSED ALIAS"
    if "no caller" in t or "zero `jsr`" in t or "nothing in the 4mb image" in t: return "NO CALLER"
    if "never written" in t or "never set non-zero" in t or "nothing writes" in t: return "GATE NEVER WRITTEN"
    if "dead in shipped data" in t or "zero real animation frames" in t: return "DATA NEVER PRESENT"
    if "alias" in t:      return "UNUSED ALIAS"
    if "vestigial" in t:  return "VESTIGIAL"
    if "unreachable" in t or "unreachable" in label.lower(): return "UNREACHABLE BRANCH"
    return "FLAGGED BY LABEL"


def rows(loose: bool = False):
    with open(HW, encoding="utf-8") as fh:
        ann = json.load(fh)
    docs = {}
    if os.path.isdir(DOCS):
        for fn in sorted(os.listdir(DOCS)):
            if fn.endswith(".md"):
                with open(os.path.join(DOCS, fn), encoding="utf-8", errors="replace") as fh:
                    docs[fn] = fh.read()
    out = []
    for addr, v in ann.items():
        if not isinstance(v, dict) or addr.upper().startswith("FF"):
            continue
        label, comment = v.get("label") or "", v.get("comment") or ""
        if NOT_DEAD.search(comment) and not LABEL.search(label):
            continue
        hit = LABEL.search(label) or STRONG.search(comment)
        if not hit and not (loose and re.search(r"unused|dead", label + comment, re.I)):
            continue
        home = next((fn for fn, body in docs.items() if addr in body), "")
        out.append({"addr": addr, "label": label or "-", "cls": classify(label, comment),
                    "home": home, "comment": comment})
    out.sort(key=lambda r: (r["cls"], r["addr"]))
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--summary", action="store_true")
    ap.add_argument("--class", dest="cls")
    ap.add_argument("--loose", action="store_true", help="include passing mentions, to show what the filter excludes")
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()

    r = rows(loose=a.loose)
    if a.check:
        # An empty index means the annotations moved under us or the filter
        # broke -- either way the doc's numbers are unbacked. Fail loudly.
        if not r:
            print("FAIL: cut-content index is empty", file=sys.stderr)
            return 1
        print(f"OK {len(r)} cut-content annotations, {len(set(x['cls'] for x in r))} classes")
        return 0

    counts = collections.Counter(x["cls"] for x in r)
    if a.summary:
        print(f"{len(r)} cut-content annotations")
        for k, n in counts.most_common():
            nohome = sum(1 for x in r if x["cls"] == k and not x["home"])
            print(f"  {k:20s} {n:4d}   ({nohome} with no doc home)")
        return 0

    for x in r:
        if a.cls and x["cls"] != a.cls:
            continue
        print(f"0x{x['addr']}  {x['cls']:20s} {x['label'][:42]:42s} {x['home'] or '-'}")
        if a.cls:
            print(f"      {x['comment'][:220]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
