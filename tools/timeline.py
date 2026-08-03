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
import re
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


# --- lanes -------------------------------------------------------------------
#
# The phase strip above answers "what kind of tick is this". It cannot answer
# "how much of the countdown is left", because a colour has no magnitude -- and
# that second question is the whole reason to look at a knockdown at all.
#
# So a rendered take is a LIST OF LANES sharing one tick axis, and the phase
# strip is one lane kind among four:
#
#   phase    the categorical strip (kept exactly as it was, drawn first)
#   series   one numeric field per tick, drawn with LENGTH proportional to value
#   segment  the model's own lanes -- start/frames bars, from the .model stream
#   mark     a per-tick boolean, drawn as a tick rather than a bar
#
# Every lane is optional and every lane is cheap: the tape already carries all
# of them (see scripts/state/observers.lua's WAKEUP_FULL), and until now the
# renderer read four fields out of ~40 and discarded the rest.

# Numeric lanes, in draw order. Each is (key, label, colour, note).
#
# These are the countdowns a wakeup is made of. `timer` is the down-time,
# `freeze` is hit-freeze, `anim_t` drives the animation cursor every phase exits
# on, `invuln` and `reversal` are two of the eight timers on the ROM's decrement
# ladder at 0x02246E.
SERIES = [
    ("timer",    "down timer",  "#d07a4a", "DOWN_TIMER +0x26, the roll window"),
    ("freeze",   "hit freeze",  "#e0564a", "HITFREEZE_TIMER +0x5C"),
    ("anim_t",   "anim timer",  "#7ad0f0", "ANIM_TIMER +0x20, the frame driver"),
    ("invuln",   "invuln",      "#8ad07a", "INVULN_TIMER +0x147"),
    ("reversal", "reversal",    "#c08ae0", "REVERSAL +0x174, the post-reversal window"),
    ("blockstun", "block stun", "#8a8a8a", "BLOCK_STUN_TIMER +0x158, ROM writes 14"),
    ("throw_inv", "throw inv",  "#7ae0c0", "THROW_INVULN_TIMER +0x143"),
    ("techhit",   "tech hit",   "#e08ac0", "TECH_HIT_TIMER +0x1AB, the tech window out of block"),
]

# Per-tick booleans. `skipped` is the one that earns its row: the game computed
# this tick and never drew it, so a window that opens and closes inside a run of
# them is a window no human could have used.
MARKS = [
    ("skipped", "not drawn", "#e0b84a",
     "the game computed this tick and never presented it"),
]


# Input bits, decoded 2026-08-03 from the port reads at 0x008EE4/0x008EFE and
# fbneo-rr's Cps2FightingInputList. The word is big-endian: high byte buttons,
# low byte directions, payload `raw & 0x770F`.
#
# FORWARD/BACK, never left/right. The two horizontal bits are already
# facing-normalised by Input_ApplyFacingToDirection (0x02218E) -- the table at
# 0x0221C8 is a bit0<->bit1 swap applied on one facing only -- so bit 1 is
# forward and bit 0 is back on BOTH sides. Labelling them left/right would be
# wrong half the time.
INPUT_BITS = [
    (0x0002, "→"), (0x0001, "←"),   # forward, back
    (0x0004, "↓"), (0x0008, "↑"),   # down, up
    (0x0100, "LP"), (0x0200, "MP"), (0x0400, "HP"),
    (0x1000, "LK"), (0x2000, "MK"), (0x4000, "HK"),
]
INPUT_PAYLOAD = 0x770F


def input_names(word):
    """A readable rendering of an input word, or '' when nothing is set.

    Residue outside the known payload is surfaced as '?' rather than dropped:
    an unexplained bit is evidence the decode is incomplete, and hiding it is
    how a view stops being trustworthy.
    """
    if not isinstance(word, int) or word == 0:
        return ""
    parts = [name for mask, name in INPUT_BITS if word & mask]
    if word & ~INPUT_PAYLOAD:
        parts.append("?%04X" % (word & ~INPUT_PAYLOAD))
    return "".join(parts)


def tick_key(row):
    """The tick to key a claim on.

    `tick` is the game's byte at 0xFF8081 and WRAPS every 256 ticks, so keying
    on it collides -- two real ticks 256 apart land on one claim and the later
    one silently wins. A knockdown study is easily longer than that. `tick_abs`
    is the same clock unwrapped and is preferred wherever the recording carries
    it; older tapes have only the byte and still render, with the old hazard.
    """
    v = row.get("tick_abs")
    return v if isinstance(v, int) else row.get("tick")


def runlength(rows):
    """LANDED_STATE run-lengths while downed, in the notation docs already use.

    docs/wakeup-decoded.md records every character's downed machine as e.g.
    `0 -> 4x1 -> 6x24 -> 2x21`, measured across fifteen runs on the tick clock
    with no tolerance -- by a DIFFERENT probe (record_animation_roll.lua) from
    the one that writes these tapes.

    That makes it an oracle this renderer can be checked against: if the picture
    disagrees with the table, one of them is wrong and the disagreement is the
    finding. A view that cannot be checked against an independent measurement is
    exactly the "accurate but not trustworthy" problem this whole exercise is
    about.

    A run of one is written bare, matching the doc (`0 -> 2 -> 4x24`).
    """
    runs = []
    for r in rows:
        if r.get("substate") != 10:
            continue
        v = r.get("landed")
        if runs and runs[-1][0] == v:
            runs[-1][1] += 1
        else:
            runs.append([v, 1])
    return " -> ".join(
        ("%s" % v) if n == 1 else ("%sx%d" % (v, n)) for v, n in runs)


def normalise_rle(s):
    """Compare the doc's notation and ours without arguing about glyphs.

    The doc writes `0 → 4×1 → 6×24`; a terminal and a CLI argument are easier
    with ASCII. Only the numbers and their order carry meaning.
    """
    t = s.replace("→", "->").replace("×", "x").replace(" ", "").strip()
    # `4x1` and a bare `4` are the same run. The doc uses BOTH -- Morrigan is
    # written `0 -> 4x1 -> ...` and Bulleta `0 -> 2 -> ...` -- so comparing the
    # glyphs would report a disagreement that is only typography.
    return re.sub(r"x1(?![0-9])", "", t)


def series_max(rows, key):
    """Largest value seen, for scaling. 0 when the lane never moved."""
    best = 0
    for r in rows:
        v = r.get(key)
        if isinstance(v, (int, float)) and v > best:
            best = int(v)
    return best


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
            # Keyed on the UNWRAPPED tick where the recording has one. Keyed on
            # the raw byte, a recording over 256 ticks puts two different real
            # ticks on one claim.
            d["model"][tick_key(rec["d"])] = rec["d"]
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
                # The unwrapped clock has to advance across a held run too, or
                # every synthesised tick keys onto the last recorded claim.
                if isinstance(state.get("tick_abs"), int):
                    held["tick_abs"] = state["tick_abs"] + k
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

    # THE LANES, stacked under the phase strip rather than printed after it.
    #
    # Separate blocks would put a countdown fifty lines away from the phase it
    # belongs to, which is the same failure the in-game strip had: accurate and
    # unreadable. Stacked, one chunk of ticks reads as a column.
    #
    # RAMP, not numbers. A digit per tick is 3x too wide and unreadable at a
    # glance; the ramp is scaled per lane and the lane's max is printed beside
    # it, so a bar's height is recoverable rather than decorative. A value of
    # exactly 0 is BLANK, never the lowest ramp step -- "the timer is done" and
    # "the timer is nearly done" must not look alike.
    RAMP = " .:-=+*#%@"
    lanes = []
    for key, label, _colour, _note in SERIES:
        top = series_max(rows, key)
        if top <= 0:
            continue          # never moved in this take; a flat row teaches nothing
        cells = []
        for r in rows:
            v = r.get(key)
            if not isinstance(v, (int, float)) or v <= 0:
                cells.append(" ")
            else:
                step = int(round((v / top) * (len(RAMP) - 1)))
                cells.append(RAMP[max(1, min(step, len(RAMP) - 1))])
        lanes.append((label, top, "".join(cells)))
    for key, label, _colour, _note in MARKS:
        if not any(r.get(key) for r in rows):
            continue
        lanes.append((label, None,
                      "".join("!" if r.get(key) else " " for r in rows)))

    for i in range(0, len(strip), width):
        # Labelled with the UNWRAPPED tick where the recording has one. The raw
        # byte wraps at 256, so a long capture labels its rows 88, 148, 208, 12
        # -- which reads as time running backwards a third of the way through.
        print("   %5d |%s|" % (tick_key(rows[i]), strip[i:i + width]))
        for label, top, cells in lanes:
            scale = ("max %d" % top) if top is not None else ""
            print("   %5s |%s| %s %s"
                  % ("", cells[i:i + width].ljust(len(strip[i:i + width])),
                     label, scale))
        if len(lanes) and i + width < len(strip):
            print("")

    # The doc's own notation, so the picture can be compared with the table in
    # docs/wakeup-decoded.md without translating anything by hand.
    rle = runlength(rows)
    if rle:
        print("   downed run-lengths: %s" % rle)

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
            print("     tick %5d  cell %4d  %-9s%s" % (tick_key(r), idx, name, extra))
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
 /* --- lanes: one row per series, sharing the strip's tick pitch --- */
 .lane { display:flex; align-items:flex-end; gap:1px; min-width:max-content; height:26px; margin-top:2px; }
 .lane .b { width:9px; border-radius:1px 1px 0 0; }
 .lane .b.held { opacity:.5; }
 .lanelabel { color:#8b95a3; font-size:11px; margin:6px 0 0; }
 .lanelabel b { color:#d8dde4; font-weight:600; }
 .marks { display:flex; gap:1px; min-width:max-content; height:9px; margin-top:2px; }
 .marks .m { width:9px; height:9px; border-radius:1px; }
 .inrow { display:flex; gap:1px; min-width:max-content; margin-top:2px; }
 .inrow span { width:9px; font-size:8px; color:#7ad0f0; text-align:center;
               overflow:visible; white-space:nowrap; }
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
        p.append("</div>")

        # MARKS first, tight under the phase strip: a tick the game computed and
        # never drew belongs beside the phase it happened in.
        for key, label, colour, note in MARKS:
            if not any(r.get(key) for r in rows):
                continue
            p.append('<div class="lanelabel"><b>%s</b> &middot; %s</div>' % (label, note))
            p.append('<div class="marks">')
            for r in rows:
                on = bool(r.get(key))
                p.append('<div class="m" style="background:%s"></div>'
                         % (colour if on else "transparent"))
            p.append("</div>")

        # SERIES: one row per countdown, bar HEIGHT proportional to the value.
        #
        # Scaled per lane against its own maximum, which is printed -- an
        # unlabelled relative height is a shape, not a measurement. A value of
        # exactly 0 draws NOTHING rather than a 1px stub: "the timer is done"
        # and "one tick left" must not look alike.
        for key, label, colour, note in SERIES:
            top = series_max(rows, key)
            if top <= 0:
                continue
            p.append('<div class="lanelabel"><b>%s</b> &middot; max %d &middot; %s</div>'
                     % (label, top, note))
            p.append('<div class="lane">')
            for r in rows:
                v = r.get(key)
                v = v if isinstance(v, (int, float)) else 0
                h = 0 if v <= 0 else max(2, int(round((v / top) * 26)))
                held = " held" if r.get("_held") else ""
                p.append('<div class="b%s" style="height:%dpx;background:%s" title="tick %s / %s %s"></div>'
                         % (held, h, colour, r.get("tick"), label, v))
            p.append("</div>")

        # INPUT: what the GAME saw, on the ticks something went down. Only the
        # PRESSED edge is drawn -- held state would smear across every tick and
        # bury the moment of commitment, which is the thing worth seeing.
        if any(r.get("in_pressed") for r in rows):
            p.append('<div class="lanelabel"><b>input</b> &middot; '
                     'rising edge (+0x126), forward/back are facing-normalised</div>')
            p.append('<div class="inrow">')
            for r in rows:
                p.append("<span>%s</span>" % input_names(r.get("in_pressed")))
            p.append("</div>")

        p.append('<div class="axis">')
        for i, r in enumerate(rows):
            p.append("<span>%s</span>" % (tick_key(r) if i % 10 == 0 else ""))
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
                p.append("<tr><td>%s</td><td>%s</td><td>%s</td></tr>" % (tick_key(r), name, claim))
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
    ap.add_argument("--check", metavar="RLE",
                    help="assert the downed run-lengths equal this, in the "
                         "notation docs/wakeup-decoded.md uses "
                         "(e.g. '0 -> 4x1 -> 6x24 -> 2x21'). Exits 1 on "
                         "disagreement. This is what makes the picture "
                         "falsifiable against an independent measurement.")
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

    # --check first: it is an assertion, and a run that fails one should not
    # also quietly write a page that looks fine.
    if a.check:
        bad = 0
        for take, data in takes.items():
            got = runlength(fill(data["tape"]))
            ok = normalise_rle(got) == normalise_rle(a.check)
            print("%-22s %s" % (take, got))
            if not ok:
                print("  MISMATCH: expected %s" % a.check, file=sys.stderr)
                bad += 1
        if bad:
            print("%d take(s) disagree with the expected run-lengths" % bad,
                  file=sys.stderr)
            return 1
        print("run-lengths match the expected measurement")
        return 0

    if a.html:
        render_html(takes, a.html, Path(a.ndjson).name)
        return 0
    for take, data in takes.items():
        render_terminal(take, data, a.width)
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
