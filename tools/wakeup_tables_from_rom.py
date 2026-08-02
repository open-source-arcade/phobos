#!/usr/bin/env python3
"""Generate (and audit) the wakeup/knockdown ROM tables the lane model rides on.

    tools/wakeup_tables_from_rom.py           # write scripts/state/wakeup-rom.lua
    tools/wakeup_tables_from_rom.py --check   # verify the committed copy matches

WHY A GENERATOR RATHER THAN A LUA LITERAL. Five of sixteen rows in a table
published from this project were wrong on the first pass because they were
transcribed from notes instead of read from the image. Everything below is read
from the ROM at generation time, and `--check` re-reads it and diffs, so the
committed copy is an auditable claim rather than a copy.

THE VIEW QUESTION, WHICH IS NOT A JUDGEMENT CALL. All these tables live below
0x100000, where the code and data views are different bytes entirely. Which one
is correct is decided by HOW THE GAME ADDRESSES THE TABLE, and both forms appear
in this one feature:

    lea 0x28ca0(pc),a0 ; move.b (a0,d0.w),...   -> read through A0 = DATA space
    move.b 0x298f6(pc,d0.w),...                 -> PC-relative = PROGRAM space

The 68000 issues PC-relative reads in program space, so a table indexed directly
off the PC reads the DECRYPTED bytes. Confirmed both ways by reading each view
and taking the one whose values fall in the field's own domain: the down-time
tables read 6..10 as data (tick counts) and 0..253 as code (noise); the CPU roll
weights read 01 x12 / FF x4 as code (the roll-direction domain) and noise as
data.

SOURCES, all verified live in docs/wakeup-decoded.md #11 and docs/dasm/roll.asm.
"""

import argparse
import re
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ghidra_rom as G  # noqa: E402

OUT = Path(__file__).resolve().parent.parent / "scripts" / "state" / "wakeup-rom.lua"

# --- addresses, from the disassembly -------------------------------------
ROLL_HANDLERS   = 0x0BD47A   # CHAR_ID*4 -> per-character roll/getup handler
DOWNTIME_NOROLL = 0x028BE0   # GroundRollCheck, roll_dir == 0 and +0x1A8 == 0
DOWNTIME_ROLL_A = 0x028C40   # rolling, +0x1A8 == 0
DOWNTIME_ROLL_B = 0x028CA0   # rolling, +0x1A8 != 0
KD_TYPE_RECORDS = 0x028756   # KNOCKDOWN_TYPE -> {launch record, bounce record}
KD_KINEMATICS   = 0x0287A0   # 16-byte {Xvel, Xacc, Yvel, Yacc}
HURT_TABLE_DIR  = 0x0BCF7A   # CHAR_ID*4 -> that character's hurt-anim table

DOWNTIME_LEN = 0x60          # 96 entries, indexed by GET_HIT_TYPE
MORRIGAN_ID  = 5

# Morrigan's roll handler (0x039112) is the only one decoded. Its constants are
# read from the ROM below rather than written here; these are just the sites.
MORRIGAN_HANDLER   = 0x039112
MORRIGAN_SLIDE_SITE = 0x03919A  # move.b #0x18, 0x26(a6)
MORRIGAN_ANIMS = {              # anim id -> what the branch means
    0x44: "getup",          # roll_dir == 0     (0x03916A)
    0x45: "roll_toward",    # roll_dir  > 0     (0x039142)
    0x47: "roll_away",      # roll_dir  < 0     (0x03915E)
    0x46: "roll_recovery",  # after the slide   (0x0391C8)
}


def read_kinematics(idx):
    """One 16-byte record: {X vel, X accel, Y vel, Y accel}, 16.16 fixed point.

    `>i` is already SIGNED. An earlier draft ran the result through a
    sign-extend helper as well, which flipped every negative acceleration to
    about -65536 and made every launch "land" on tick 1 -- a clean, plausible,
    entirely wrong table. Kept as a comment because the failure looked like
    data, not like an error.
    """
    b = bytes(G.dump_data(KD_KINEMATICS + idx * 16, KD_KINEMATICS + idx * 16 + 16))
    return struct.unpack(">iiii", b)


def airborne_ticks(idx, limit=600):
    """Integrate 0x0273E2 forward and count ticks until it reports grounded.

        Y_VEL += Y_ACC ; Y_POS += Y_VEL
        still rising while Y_VEL >= 0; landed once Y_VEL < 0 and Y_POS < floor

    Starting from the floor (Y_POS = 0), which is where the launch happens, so
    the count depends only on the record. Verified against a live capture: type
    0 gives 34 + 11 = 45, measured 45, delta 0.
    """
    _, _, yv, ya = read_kinematics(idx)
    y = 0
    for t in range(1, limit + 1):
        yv += ya
        y += yv
        if yv < 0 and y < 0:
            return t
    return None  # never lands within the limit -- reported, not silently clamped


def anim_block(table_base, anim_id):
    hdr = bytes(G.dump_data(table_base, table_base + 0x200))
    off = struct.unpack_from(">H", hdr, anim_id * 2)[0]
    return table_base + off


def anim_length(block, max_frames=24):
    """Summed frame durations. Frame records are 0x18 bytes: {duration, flags}.

    TWO terminators, with DIFFERENT arithmetic. Both verified against blocks
    whose length was already known from another direction:

      0x40  loop back. Its own duration COUNTS.
            Morrigan 0x45 = 2+2+2+3 = 9, 0x46 = 4*5 = 20. Settled by
            measurement (an 18-tick observation over a 6-tick block is exactly
            three cycles), not by reasoning about Animate_Frame.
      0x80  stop -- this is the sign bit of the flag byte, and the
            animation-driven roll handler branches on ANIM_NEW_FLAG going
            NEGATIVE. Its duration does NOT count, because the handler tests
            the flag before spending that tick sliding.
            Zabel's roll block = 4*5 = 20, matching a measured 20.

    Returns (ticks, frames), or None when NEITHER terminator appears within
    max_frames. That case used to fall out of the loop and return the sum of 24
    frames of whatever followed the block -- 348 ticks for Zabel, a clean
    plausible number for a question that has no answer.
    """
    raw = bytes(G.dump_data(block, block + 0x18 * max_frames))
    total = 0
    for i in range(max_frames):
        dur, flg = raw[i * 0x18], raw[i * 0x18 + 1]
        if flg & 0x80:
            return total, i          # stop: this frame's duration is not spent
        total += dur
        if flg & 0x40:
            return total, i + 1      # loop: it is
    return None


def build():
    d = {}

    # --- per-character handler dispatch (pattern 2: absolute -> DATA view)
    raw = bytes(G.dump_data(ROLL_HANDLERS, ROLL_HANDLERS + 0x80))
    handlers = [struct.unpack_from(">I", raw, i * 4)[0] for i in range(32)]
    d["handlers"] = handlers

    # --- down-time, three tables selected by roll state (through A0 -> DATA)
    d["downtime"] = {
        "no_roll": list(G.dump_data(DOWNTIME_NOROLL, DOWNTIME_NOROLL + DOWNTIME_LEN)),
        "roll_a":  list(G.dump_data(DOWNTIME_ROLL_A, DOWNTIME_ROLL_A + DOWNTIME_LEN)),
        "roll_b":  list(G.dump_data(DOWNTIME_ROLL_B, DOWNTIME_ROLL_B + DOWNTIME_LEN)),
    }

    # --- airborne, per KNOCKDOWN_TYPE, by integrating the launch + bounce
    kd = bytes(G.dump_data(KD_TYPE_RECORDS, KD_TYPE_RECORDS + 37 * 2))
    air = []
    for t in range(37):
        launch_rec, bounce_rec = kd[t * 2], kd[t * 2 + 1]
        air.append({
            "launch_rec": launch_rec,
            "bounce_rec": bounce_rec,
            "launch": airborne_ticks(launch_rec),
            "bounce": airborne_ticks(bounce_rec),
        })
    d["airborne"] = air

    # --- Morrigan's handler: the slide constant and the four animations
    slide = bytes(G.dump(MORRIGAN_SLIDE_SITE, MORRIGAN_SLIDE_SITE + 6, view="code"))
    # move.b #imm, 0x26(a6) == 1d 7c 00 II 00 26
    assert slide[0:2] == b"\x1d\x7c" and slide[4:6] == b"\x00\x26", (
        "0x%06X is not the expected `move.b #imm,0x26(a6)`: %s"
        % (MORRIGAN_SLIDE_SITE, slide.hex()))
    slide_ticks = slide[3]

    dirs = bytes(G.dump_data(HURT_TABLE_DIR, HURT_TABLE_DIR + 0x80))
    mor_table = struct.unpack_from(">I", dirs, MORRIGAN_ID * 4)[0]
    anims = {}
    for aid, what in MORRIGAN_ANIMS.items():
        blk = anim_block(mor_table, aid)
        ticks, frames = anim_length(blk)
        anims[what] = {"id": aid, "block": blk, "ticks": ticks, "frames": frames}

    d["morrigan"] = {
        "handler": MORRIGAN_HANDLER,
        "hurt_table": mor_table,
        "slide": slide_ticks,
        "anims": anims,
    }
    return d


def lua_list(vals, per_line=16, indent="    "):
    out, line = [], []
    for i, v in enumerate(vals):
        line.append(str(v))
        if len(line) == per_line:
            out.append(indent + " ".join(x + "," for x in line))
            line = []
    if line:
        out.append(indent + " ".join(x + "," for x in line))
    return "\n".join(out)


def render(d):
    L = []
    A = L.append
    A("-- GENERATED by tools/wakeup_tables_from_rom.py -- do not edit by hand.")
    A("-- Re-generate after any ROM change; audit with --check.")
    A("--")
    A("-- Every number here was read from the program image, not transcribed.")
    A("-- Provenance and the view rules are in the generator's docstring;")
    A("-- what each table MEANS is in docs/wakeup-decoded.md #11.")
    A("")
    A("local WakeupRom = {}")
    A("")
    A("-- CHAR_ID*4 -> the character's roll/getup handler (0x0BD47A).")
    A("-- 32 entries: ids 0x10-0x1B alias to their base character.")
    A("WakeupRom.HANDLERS = {")
    A(lua_list(["0x%06X" % h for h in d["handlers"]], per_line=4))
    A("}")
    A("")
    A("-- Down-time in ticks, indexed by GET_HIT_TYPE. GroundRollCheck")
    A("-- (0x027D1A) picks the table: no_roll when ROLL_DIRECTION is 0 and")
    A("-- +0x1A8 is clear, roll_a when rolling with +0x1A8 clear, roll_b when")
    A("-- +0x1A8 is set. Near-uniform: only index 3 differs.")
    A("WakeupRom.DOWNTIME = {")
    for name in ("no_roll", "roll_a", "roll_b"):
        A("  %s = {" % name)
        A(lua_list(d["downtime"][name], per_line=16, indent="    "))
        A("  },")
    A("}")
    A("")
    A("-- Airborne ticks per KNOCKDOWN_TYPE, from integrating 0x0273E2 over the")
    A("-- launch and bounce records the type selects (0x028756 -> 0x0287A0).")
    A("-- `launch` + `bounce` is the whole airborne phase: verified 34 + 11 = 45")
    A("-- against a live capture of type 0, delta 0.")
    A("WakeupRom.AIRBORNE = {")
    for i, a in enumerate(d["airborne"]):
        A("  [%d] = { launch = %s, bounce = %s, launch_rec = %d, bounce_rec = %d },"
          % (i, a["launch"] if a["launch"] is not None else "nil",
             a["bounce"] if a["bounce"] is not None else "nil",
             a["launch_rec"], a["bounce_rec"]))
    A("}")
    A("")
    m = d["morrigan"]
    A("-- The ONE decoded handler. Morrigan's, at 0x%06X." % m["handler"])
    A("-- Everything else in HANDLERS is undecoded, and the model must say so")
    A("-- rather than assume these numbers generalise -- 11 distinct handlers")
    A("-- serve 16 characters and only this one has been read.")
    A("WakeupRom.DECODED = {")
    A("  [0x%06X] = {" % m["handler"])
    A('    name       = "morrigan",')
    A("    hurt_table = 0x%06X," % m["hurt_table"])
    A("    slide      = %d,   -- 0x%06X: move.b #0x%02X, 0x26(a6)"
      % (m["slide"], MORRIGAN_SLIDE_SITE, m["slide"]))
    A("    anims = {")
    for what in ("getup", "roll_toward", "roll_away", "roll_recovery"):
        a = m["anims"][what]
        A("      %-14s = { id = 0x%02X, block = 0x%06X, ticks = %d, frames = %d },"
          % (what, a["id"], a["block"], a["ticks"], a["frames"]))
    A("    },")
    A("  },")
    A("}")
    A("")
    A("return WakeupRom")
    A("")
    return "\n".join(L)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true",
                    help="verify the committed copy matches the ROM; write nothing")
    args = ap.parse_args()

    text = render(build())

    if args.check:
        if not OUT.exists():
            print("wakeup_tables: %s does not exist -- generate it" % OUT, file=sys.stderr)
            return 1
        have = OUT.read_text()
        if have == text:
            print("OK: %s matches the ROM" % OUT)
            return 0
        # Report WHICH lines disagree; "regenerate it" alone hides whether the
        # drift is one constant or the whole table.
        a, b = have.splitlines(), text.splitlines()
        print("MISMATCH: %s disagrees with the ROM" % OUT, file=sys.stderr)
        shown = 0
        for i in range(max(len(a), len(b))):
            la = a[i] if i < len(a) else "<missing>"
            lb = b[i] if i < len(b) else "<missing>"
            if la != lb:
                print("  line %d\n    committed: %s\n    rom:       %s" % (i + 1, la, lb),
                      file=sys.stderr)
                shown += 1
                if shown >= 10:
                    print("  ... and more", file=sys.stderr)
                    break
        return 1

    OUT.write_text(text)
    print("wrote %s" % OUT)
    return 0


if __name__ == "__main__":
    sys.exit(main())
