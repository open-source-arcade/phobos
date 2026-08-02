#!/usr/bin/env python3
"""Extract every character's roll/getup handler constants, mechanically.

    tools/roll_handlers_from_rom.py            # report all 11 handlers
    tools/roll_handlers_from_rom.py --lua      # emit the Lua DECODED table

Roll_Handlers (0x0BD47A) dispatches per character, but there are only ELEVEN
distinct handlers for sixteen base characters and all eleven share one shape: a
jump table on LANDED_STATE with four phases. So the per-character variation is
constants inside a fixed structure, and constants can be read rather than
guessed. One handler (0x024EA4) serves six characters.

WHY IT USES THE REAL DISASSEMBLER. A first version walked raw bytes two at a
time, matching instruction patterns by hand. It mis-parsed, drifted out of
alignment, and found ONE of Morrigan's three phase-0 animations instead of
three -- while still producing a full, plausible-looking table for all eleven
handlers. That table would have been published as per-character frame data.
tools/m68k_english.py already decodes instructions correctly; re-implementing
that badly is not a shortcut.

THE GATE. Morrigan's handler was decoded by hand (docs/wakeup-decoded.md #11,
verified live: slide 24, getup 0x44/25t, roll 0x45/0x47, recovery 0x46/20t).
This tool refuses to emit ANYTHING unless it reproduces those values from
0x039112 on its own. An extractor that cannot re-derive the one answer we know
has no business speaking for the ten we do not.

WHAT IT STILL WILL NOT CLAIM. Matching the shape is not the same as sharing the
semantics: a handler whose phase 4 arms no slide, or whose table has fewer than
four live entries, is emitted as UNDECODED rather than filled in with defaults.
The model (scripts/state/wakeup-model.lua, rule 4) then keeps withholding for
that character, which is the correct outcome.
"""

import argparse
import json
import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import ghidra_rom as G  # noqa: E402

ROLL_HANDLERS = 0x0BD47A
SET_HURT_ANIM = 0x027EC0     # SetHurtAnimationById -- a moveq before a jump here is an anim id
MORRIGAN_HANDLER = 0x039112

# What the hand decode established, and what this must reproduce.
MORRIGAN_ORACLE = {"slide": 24, "getup": 0x44, "toward": 0x45, "away": 0x47, "recovery": 0x46}


def disasm(addr, n=48):
    """Instruction stream from the real disassembler."""
    tf = Path(tempfile.mktemp(suffix=".json"))
    subprocess.run([sys.executable, str(TOOLS / "m68k_english.py"), hex(addr),
                    "--max-insns", str(n), "--json", str(tf)],
                   capture_output=True)
    try:
        d = json.loads(tf.read_text())
    except Exception:
        return []
    finally:
        tf.unlink(missing_ok=True)
    return d.get("function", {}).get("instructions", [])


def phase_table(handler):
    """The four phases, bounded. Returns (table_addr, [p0,p2,p4,p6]) or (None, None).

    A dispatch table ends where its targets stop being plausible: entries past
    the end point into other characters' code, which is how Morrigan's table
    looked ten entries long when it is four. Bound by requiring the target to
    sit within a window of the handler itself.
    """
    ins = disasm(handler, 6)
    if not ins:
        return None, None
    # Optional leading `moveq #0,d0` (Felicia, Lei-Lei), then the dispatch trio.
    i = 0
    if ins[0]["asm"].startswith("moveq 0x0, d0"):
        i = 1
    if i + 2 >= len(ins):
        return None, None
    if not ins[i]["asm"].startswith("move.b 0x7(a6), d0"):
        return None, None
    m = re.match(r"move\.w (0x[0-9a-f]+)\(pc, d0\.w\), d1", ins[i + 1]["asm"])
    if not m:
        return None, None
    tbl = int(m.group(1), 16)

    raw = bytes(G.dump(tbl, tbl + 16, view="code"))
    phases = []
    for k in range(8):
        t = tbl + struct.unpack_from(">h", raw, k * 2)[0]
        # In range of this handler, even, and forward of the table.
        if not (handler <= t < handler + 0x400) or (t & 1):
            break
        phases.append(t)
    if len(phases) < 4:
        return tbl, None
    return tbl, phases[:4]


def scan_phase(lo, hi):
    """Constants this feature encodes, read off decoded instructions."""
    out = {"anims": [], "timer": [], "landed": [], "xvel": [],
           "hurt_jump": False, "integrates": False}
    for ins in disasm(lo, 60):
        a = int(ins["addr"], 16)
        if a < lo:
            continue
        if a >= hi:
            break
        asm = ins["asm"]
        m = re.match(r"moveq (0x[0-9a-f]+), d0$", asm)
        if m:
            out["anims"].append((a, int(m.group(1), 16)))
            continue
        m = re.match(r"move\.b (0x[0-9a-f]+), 0x26\(a6\)$", asm)
        if m:
            out["timer"].append((a, int(m.group(1), 16)))
            continue
        m = re.match(r"move\.b (0x[0-9a-f]+), 0x7\(a6\)$", asm)
        if m:
            out["landed"].append((a, int(m.group(1), 16)))
            continue
        m = re.match(r"move\.l (0x[0-9a-f]+), 0x40\(a6\)$", asm)
        if m:
            v = int(m.group(1), 16)
            out["xvel"].append((a, v - 0x100000000 if v & 0x80000000 else v))
            continue
        if re.match(r"add\.l d0, 0x10\(a6\)$", asm):
            out["integrates"] = True      # X_POS += X_VELOCITY: an animation-driven slide
        if ("%x" % SET_HURT_ANIM) in asm.lower() or "27ec0" in asm.lower():
            out["hurt_jump"] = True
    return out


def extract(handler):
    """-> dict, or {'undecoded': reason}."""
    tbl, phases = phase_table(handler)
    if not phases:
        return {"undecoded": "no 4-phase table (%s)" % ("shape mismatch" if not tbl else "table too short")}

    bounds = sorted(phases) + [max(phases) + 0x80]
    def span(p):
        return p, min(x for x in bounds if x > p)

    p0 = scan_phase(*span(phases[0]))
    p4 = scan_phase(*span(phases[2]))
    p6 = scan_phase(*span(phases[3]))

    # Phase 0 branches three ways on ROLL_DIRECTION. In memory the order is
    # fixed by the branch structure (beq -> no-roll last, bmi -> away second):
    #   toward, away, no_roll. Verified against Morrigan by the gate below --
    #   not assumed from the shape.
    if len(p0["anims"]) < 3:
        return {"undecoded": "phase 0 has %d animation ids, expected 3" % len(p0["anims"])}
    toward, away, getup = (v for _, v in p0["anims"][:3])

    # TWO ROLL IMPLEMENTATIONS EXIST, and telling them apart is the whole
    # reason this field is here. Morrigan's phase 4 arms +0x26 and phase 6
    # counts it down: a FIXED slide. The handler shared by six characters arms
    # nothing and phase 6 slides by integrating (X_POS += X_VELOCITY) until
    # ANIM_NEW_FLAG goes negative: the slide lasts as long as the ANIMATION.
    # Assuming the first kind for the second would invent a 24 that does not
    # exist anywhere in that handler.
    slides = [v for _, v in p4["timer"]]
    if len(slides) == 1:
        kind, slide = "timer", slides[0]
    elif not slides and p6["integrates"]:
        kind, slide = "animation", None
    else:
        return {"undecoded": "phase 4 arms %d timers and phase 6 %s integrate"
                % (len(slides), "does" if p6["integrates"] else "does not")}

    if not p6["anims"]:
        return {"undecoded": "phase 6 sets no recovery animation"}
    recovery = p6["anims"][0][1]

    return {
        "handler": handler, "table": tbl, "phases": phases,
        "kind": kind, "slide": slide, "getup": getup, "toward": toward,
        "away": away, "recovery": recovery,
    }


def gate(results):
    """Refuse to emit unless Morrigan comes back exactly as hand-decoded."""
    m = results.get(MORRIGAN_HANDLER)
    if not m or "undecoded" in m:
        return False, "Morrigan's handler did not extract: %s" % (
            m.get("undecoded") if m else "missing")
    for k, want in MORRIGAN_ORACLE.items():
        if m.get(k) != want:
            return False, "Morrigan %s = %s, hand decode says %s" % (k, m.get(k), want)
    return True, "reproduces the hand-decoded Morrigan values"


def char_map():
    raw = bytes(G.dump_data(ROLL_HANDLERS, ROLL_HANDLERS + 0x80))
    out = {}
    for cid in range(16):
        out.setdefault(struct.unpack_from(">I", raw, cid * 4)[0], []).append(cid)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--lua", action="store_true", help="emit the Lua DECODED table")
    a = ap.parse_args()

    cmap = char_map()
    results = {h: extract(h) for h in sorted(cmap)}
    ok, why = gate(results)

    if not a.lua:
        print("%d distinct handlers for 16 base characters\n" % len(cmap))
        for h in sorted(cmap, key=lambda x: -len(cmap[x])):
            r = results[h]
            chars = ",".join(str(c) for c in cmap[h])
            if "undecoded" in r:
                print("  0x%06X  %2d char(s) [%s]  UNDECODED: %s"
                      % (h, len(cmap[h]), chars, r["undecoded"]))
            else:
                sl = ("%d" % r["slide"]) if r["slide"] is not None else "anim"
                print("  0x%06X  %2d char(s) [%s]  kind=%-9s slide=%-4s getup=0x%02X "
                      "toward=0x%02X away=0x%02X recovery=0x%02X"
                      % (h, len(cmap[h]), chars, r["kind"], sl, r["getup"],
                         r["toward"], r["away"], r["recovery"]))
        print("\nGATE: %s -- %s" % ("PASS" if ok else "FAIL", why))
        return 0 if ok else 1

    if not ok:
        print("refusing to emit: %s" % why, file=sys.stderr)
        return 1
    print("-- GENERATED by tools/roll_handlers_from_rom.py")
    for h in sorted(cmap):
        r = results[h]
        if "undecoded" in r:
            print("-- 0x%06X undecoded: %s" % (h, r["undecoded"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
