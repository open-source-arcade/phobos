#!/usr/bin/env python3
"""Render a per-tick wakeup recording: a terminal strip, or a standalone page.

    tools/timeline.py scripts/probes/wakeup/record_wakeup.ndjson
    tools/timeline.py scripts/probes/wakeup/record_wakeup.ndjson --take roll
    tools/timeline.py scripts/probes/wakeup/record_wakeup.ndjson --html wakeup.html

WHAT IT READS. Streams written by scripts/probes/wakeup/record_wakeup.lua, two tags per take:

    <take>.tape    RAW per-tick observation, change-only
    <take>.model   what scripts/state/wakeup-model.lua claimed at that tick

The tape is change-only, so a quiet stretch collapses to one line and the tick
of every transition is preserved exactly. Rendering forward-fills it back to
one cell per tick -- which is only correct because the recorder samples the
TICK clock. A frame-clock recording cannot be forward-filled honestly: at turbo
one sample covers one or two ticks and there is no way to know which, which is
the bug the C++ panel papers over by drawing a sample two cells wide.

THE AXIS IS GAME TICKS, ONE CELL EACH. Not samples, not drawn frames. The
recording carries both the game's own counter (0xFF8081) and the engine frame,
so a gap between them is visible as data rather than assumed away.

WHY THE PHASE GLYPH IS DERIVED HERE AND THE TIMING IS NOT. Which phase a tick
is in reads directly off substate/landed/air -- that is presentation. How LONG
a phase lasts is a rule, and rules live in the Lua model, which is why the
model's claims travel in their own stream instead of being recomputed here.
Reimplementing them in Python would be two copies to keep in agreement.
"""

import argparse
import json
import sys
from collections import OrderedDict
from pathlib import Path

# Display phases. Order matters: the first match wins, most specific first.
# Derived from raw fields -- see the module docstring on why this is allowed
# here and the durations are not.
PHASES = [
    ("airborne", "A", "#e0564a", lambda r: r.get("air", 0) != 0),
    ("slide",    "S", "#4aa3e0", lambda r: r.get("substate") == 10
                                 and r.get("roll_dir", 0) != 0
                                 and (r.get("landed") or 0) >= 6),
    ("roll",     "r", "#7ad0f0", lambda r: r.get("substate") == 10
                                 and r.get("roll_dir", 0) != 0),
    ("getup",    "g", "#e0b84a", lambda r: r.get("substate") == 10),
    ("down",     "d", "#b0603a", lambda r: r.get("substate") == 4
                                 and (r.get("landed") or 0) >= 8),
    ("knock",    "k", "#d07a4a", lambda r: r.get("substate") == 4),
    ("block",    "b", "#8a8a8a", lambda r: r.get("substate") == 2),
    ("neutral",  ".", "#3c4048", lambda r: True),
]


def phase_of(row):
    for name, glyph, colour, test in PHASES:
        if test(row):
            return name, glyph, colour
    return "neutral", ".", "#3c4048"


def load(path):
    """-> {take: {"tape": [rows...], "model": {tick: claim}}}, forward-filled."""
    takes = {}
    for line in Path(path).read_text().splitlines():
        line = line.strip()
        if not line:
            continue
        rec = json.loads(line)
        tag = rec.get("t", "")
        if "." not in tag:
            continue
        take, kind = tag.rsplit(".", 1)
        d = takes.setdefault(take, {"tape": [], "model": {}})
        if kind == "tape":
            d["tape"].append(rec["d"])
        elif kind == "model":
            d["model"][rec["d"].get("tick")] = rec["d"]
    return takes


def fill(tape):
    """Change-only rows -> one row per tick, forward-filled.

    Returns [] when the tape has no tick numbers rather than inventing an
    index: a strip drawn against sample ordinals instead of game ticks is the
    exact confusion this tool exists to avoid.
    """
    rows = [r for r in tape if isinstance(r.get("tick"), int)]
    if not rows:
        return []
    out, state = [], {}
    prev_tick = None
    for r in rows:
        t = r["tick"]
        if prev_tick is not None:
            # Ticks between two change-rows held the previous state. The
            # counter is a byte, so the gap is mod 256.
            gap = (t - prev_tick) % 256
            for k in range(1, gap):
                held = dict(state)
                held["tick"] = (prev_tick + k) % 256
                held["_held"] = True
                out.append(held)
        state = dict(state)
        state.update(r)
        state["_held"] = False
        out.append(dict(state))
        prev_tick = t
    return out


def legend():
    seen = OrderedDict()
    for name, glyph, _c, _t in PHASES:
        seen[glyph] = name
    return "  ".join("%s=%s" % (g, n) for g, n in seen.items())


def render_terminal(take, data, width):
    rows = fill(data["tape"])
    if not rows:
        print("  (no ticks -- the tape carried no tick numbers)")
        return
    model = data["model"]

    strip = "".join(phase_of(r)[1] for r in rows)
    print("== %s  (%d ticks)" % (take, len(rows)))
    print("   %s" % legend())

    for i in range(0, len(strip), width):
        chunk = strip[i:i + width]
        print("   %5d |%s|" % (rows[i]["tick"], chunk))

    # Transitions, which is what a strip is actually read for.
    print("   transitions:")
    last = None
    for idx, r in enumerate(rows):
        name = phase_of(r)[0]
        if name != last:
            claim = model.get(r.get("tick"), {})
            extra = ""
            if claim.get("actionable") is not None:
                extra = "   actionable in %s%s" % (
                    claim["actionable"], "" if claim.get("exact") else " (not exact)")
            elif claim.get("phase"):
                extra = "   [%s, no figure]" % claim["phase"]
            print("     tick %5d  cell %4d  %-9s%s" % (r["tick"], idx, name, extra))
            last = name

    # The headline: the first EXACT claim, and where it lands.
    exact = [(t, c) for t, c in model.items() if c.get("exact") and c.get("actionable")]
    if exact:
        t, c = sorted(exact)[0]
        print("   first exact claim: tick %s -> actionable in %s ticks" % (t, c["actionable"]))
    if any(not c.get("handler_known", True) for c in model.values()):
        print("   NOTE: this character's roll handler is UNDECODED -- no total is claimed")


HTML_HEAD = """<meta charset="utf-8"><title>wakeup timeline</title>
<style>
 :root { color-scheme: dark light; }
 body { background:#14161a; color:#d8dde4; font:14px/1.5 ui-monospace,SFMono-Regular,Menlo,monospace;
        margin:0; padding:24px; }
 h1 { font-size:17px; font-weight:600; margin:0 0 4px; letter-spacing:.01em; }
 .sub { color:#8b95a3; font-size:12px; margin-bottom:22px; }
 h2 { font-size:14px; font-weight:600; margin:26px 0 8px; }
 .scroll { overflow-x:auto; padding-bottom:6px; }
 .strip { display:flex; gap:1px; min-width:max-content; }
 .cell { width:9px; height:30px; border-radius:1px; }
 .cell.held { opacity:.62; }
 .axis { display:flex; gap:1px; min-width:max-content; color:#6b7480; font-size:10px; margin-top:3px; }
 .axis span { width:9px; display:inline-block; }
 .legend { margin:10px 0 0; color:#8b95a3; font-size:12px; }
 .legend i { display:inline-block; width:10px; height:10px; border-radius:2px;
             margin:0 5px 0 14px; vertical-align:-1px; font-style:normal; }
 .legend i:first-child { margin-left:0; }
 table { border-collapse:collapse; margin-top:12px; font-size:12px; }
 td,th { padding:3px 12px 3px 0; text-align:left; vertical-align:top; }
 th { color:#8b95a3; font-weight:600; }
 .n { color:#7ad0f0; }
 .warn { color:#e0b84a; }
 @media (prefers-color-scheme: light) {
   body { background:#f7f8fa; color:#23262b; }
   .sub,.legend,.axis,th { color:#5d6672; }
 }
</style>
"""


def render_html(takes, out_path, source):
    p = ['<h1>Knockdown &rarr; wakeup, one cell per game tick</h1>',
         '<div class="sub">%s &middot; axis is the game&rsquo;s own logic-tick counter '
         '(0xFF8081), not drawn frames. Faded cells are held state between '
         'change-records.</div>' % source]

    for take, data in takes.items():
        rows = fill(data["tape"])
        if not rows:
            continue
        model = data["model"]
        p.append("<h2>%s &mdash; %d ticks</h2>" % (take, len(rows)))
        p.append('<div class="scroll"><div class="strip">')
        for r in rows:
            name, _g, colour = phase_of(r)
            claim = model.get(r.get("tick"), {})
            tip = "tick %s / %s" % (r.get("tick"), name)
            if claim.get("actionable") is not None:
                tip += " / actionable in %s%s" % (
                    claim["actionable"], "" if claim.get("exact") else "?")
            p.append('<div class="cell%s" style="background:%s" title="%s"></div>'
                     % (" held" if r.get("_held") else "", colour, tip))
        p.append('</div><div class="axis">')
        for i, r in enumerate(rows):
            p.append("<span>%s</span>" % (r["tick"] if i % 10 == 0 else ""))
        p.append("</div></div>")

        p.append('<div class="legend">')
        for name, _g, colour, _t in PHASES:
            p.append('<i style="background:%s"></i>%s' % (colour, name))
        p.append("</div>")

        p.append("<table><tr><th>tick</th><th>phase</th><th>claim</th></tr>")
        last = None
        for r in rows:
            name = phase_of(r)[0]
            if name != last:
                c = model.get(r.get("tick"), {})
                if c.get("actionable") is not None:
                    claim = '<span class="n">actionable in %s</span>%s' % (
                        c["actionable"], "" if c.get("exact") else
                        ' <span class="warn">(not exact)</span>')
                elif c.get("handler_known") is False:
                    claim = '<span class="warn">handler undecoded &mdash; no claim</span>'
                else:
                    claim = "&mdash;"
                p.append("<tr><td>%s</td><td>%s</td><td>%s</td></tr>" % (r["tick"], name, claim))
                last = name
        p.append("</table>")

    Path(out_path).write_text(HTML_HEAD + "\n".join(p) + "\n")
    print("wrote %s" % out_path)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ndjson")
    ap.add_argument("--take", help="render only this take")
    ap.add_argument("--width", type=int, default=100, help="cells per terminal row")
    ap.add_argument("--html", help="write a standalone page here instead")
    a = ap.parse_args()

    takes = load(a.ndjson)
    if not takes:
        print("no takes found in %s" % a.ndjson, file=sys.stderr)
        return 1
    if a.take:
        if a.take not in takes:
            print("no take %r (have: %s)" % (a.take, ", ".join(takes)), file=sys.stderr)
            return 1
        takes = {a.take: takes[a.take]}

    if a.html:
        render_html(takes, a.html, Path(a.ndjson).name)
        return 0
    for take, data in takes.items():
        render_terminal(take, data, a.width)
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
