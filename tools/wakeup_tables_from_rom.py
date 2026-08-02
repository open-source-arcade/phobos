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

# For comments in the generated file only -- never for logic. Character ids are
# owned by scripts/utilities/game_memory.lua; a second hand-written table here
# is exactly how Demitri and Morrigan once ended up inverted.
NAMES = ["Bulleta", "Demitri", "Gallon", "Victor", "Zabel", "Morrigan",
         "Anakaris", "Felicia", "Bishamon", "Aulbath", "Sasquatch",
         "RandomSelect", "Q-Bee", "Lei-Lei", "Lilith", "Jedah"]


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


def frame_flag23(block, frames):
    """Byte 3 of each frame record -- what lands in player +0x23.

    0x027EEC is `move.l (a0), 0x20(a6)`: ONE instruction copies the frame
    record's first long into +0x20..+0x23, so the duration, the flags and this
    byte are the same four bytes. That is why +0x23 changes exactly when the
    animation cursor advances a frame, which is what a live write-hook showed
    (single writer, 31 firings, each on a frame boundary).

    Three phases wait on it -- Q-Bee's roll recovery and get-up, and Felicia's
    get-up -- so their length is the run of frames before the first one whose
    byte 3 satisfies the test. Both of Q-Bee's measured values fall out of it
    exactly: get-up 15 (frames 0-4 are 0x00, frame 5 is 0xFF) and recovery 16
    (frames 0-2 are 0x00, frame 3 is 0xFF).
    """
    raw = bytes(G.dump_data(block, block + 0x18 * max(frames, 1)))
    return [raw[i * 0x18 + 3] for i in range(frames)]


def frame_durations(block, frames):
    """Each frame's duration, in order, for the frames the slide actually spends.

    Needed to answer "how much of this animation is LEFT" from a live cursor:
    the block's total is not enough, because the game reports which frame record
    it is on (+0x1C) and how many ticks remain of it (+0x20), and the remainder
    is that plus every duration after it. Without the per-frame list a caller
    can only say how long the whole thing was.

    Bounded by the frame count anim_length already resolved, so this cannot walk
    past a terminator into whatever follows the block.
    """
    raw = bytes(G.dump_data(block, block + 0x18 * max(frames, 1)))
    return [raw[i * 0x18] for i in range(frames)]


def build():
    d = {}

    # --- per-character handler dispatch (pattern 2: absolute -> DATA view)
    # Also derived: the handler table ends where Pursuit_Handlers begins.
    # 32 today. Only ids 0..15 are real characters; the rest are read so the
    # table's own shape is visible rather than assumed.
    PURSUIT_HANDLERS = 0x0BD4FA
    n_h = (PURSUIT_HANDLERS - ROLL_HANDLERS) // 4
    raw = bytes(G.dump_data(ROLL_HANDLERS, ROLL_HANDLERS + n_h * 4))
    handlers = [struct.unpack_from(">I", raw, i * 4)[0] for i in range(n_h)]
    d["handlers"] = handlers

    # --- down-time, three tables selected by roll state (through A0 -> DATA)
    d["downtime"] = {
        "no_roll": list(G.dump_data(DOWNTIME_NOROLL, DOWNTIME_NOROLL + DOWNTIME_LEN)),
        "roll_a":  list(G.dump_data(DOWNTIME_ROLL_A, DOWNTIME_ROLL_A + DOWNTIME_LEN)),
        "roll_b":  list(G.dump_data(DOWNTIME_ROLL_B, DOWNTIME_ROLL_B + DOWNTIME_LEN)),
    }

    # --- airborne, per KNOCKDOWN_TYPE, by integrating the launch + bounce
    # DERIVED, not typed. The records table runs until the kinematics table
    # begins, so its length is a fact about the two addresses rather than a
    # constant someone counted once. It evaluates to 37 today; written as a
    # literal it would silently truncate or over-read the moment either address
    # were corrected, and both are transcribed addresses. Same class of error as
    # the hardcoded jump-table cap -- see docs/measurement.md #9.
    n_kd = (KD_KINEMATICS - KD_TYPE_RECORDS) // 2
    kd = bytes(G.dump_data(KD_TYPE_RECORDS, KD_TYPE_RECORDS + n_kd * 2))
    air = []
    for t in range(n_kd):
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

    # --- ALL ELEVEN handlers, decoded (tools/roll_handlers_from_rom.py)
    #
    # Delegated rather than re-derived. That tool owns the three roll
    # mechanisms and the eight live anchors that gate them; duplicating any of
    # it here would give two answers to keep in agreement.
    #
    # PER CHARACTER, not per handler: the animation kind's slide is the length
    # of that character's own roll block, so the five characters sharing
    # 0x024EA4 do NOT share a number (Zabel 20, the rest 24). The anims differ
    # per character for every kind, since each has its own hurt table.
    import roll_handlers_from_rom as R

    # THUNKS FIRST. Slot 24 points at 0x053CC0, which is a single
    # `jmp 0x042F2E` into Bishamon's handler -- so it is a trampoline, not a
    # twelfth implementation. Resolved here, Oboro/Shadow Bishamon inherits
    # Bishamon's roll; left unresolved it decodes as nothing (there is no phase
    # table at a `jmp`) and that character withholds every figure forever.
    #
    # All 32 slots are walked, not just 16, because the alias band is where the
    # secret variants live and slot 24 is the only one that is not a plain
    # duplicate of its base.
    thunks = {}
    cmap = {}
    for cid in range(32):
        h = handlers[cid]
        real = R.resolve_thunk(h)
        if real != h:
            thunks[h] = real
        cmap.setdefault(real, []).append(cid)
    d["thunks"] = thunks

    decoded = {}
    for h, cids in sorted(cmap.items()):
        r = R.extract(h, cids)
        if "undecoded" in r:
            decoded[h] = {"undecoded": r["undecoded"], "chars": {}}
            continue
        chars = {}
        for cid in cids:
            # BASE ids only. The alias band 16..31 duplicates 0..15 exactly --
            # same hurt table, same handler once thunks are resolved -- so
            # storing it would double this table with copies. The model maps an
            # alias onto its base at lookup time instead, and the THUNKS table
            # below is what lets slot 24 find Bishamon.
            if cid > 15 or cid == 11:         # 11 is Random Select, not a fighter
                continue
            tbl = struct.unpack_from(">I", dirs, cid * 4)[0]
            per = {}
            # The recovery animation is the roll's id PLUS ONE, and it is
            # DIRECTIONAL. Both idioms in the ROM agree: the shared handler
            # loads the literals 0x46/0x48 (toward/away), and the handlers that
            # compute it stash the roll id in +0x27 and `addq.b #1` -- same
            # answer, arrived at differently. Deriving it rather than only
            # scanning for literals is what gives Demitri, Gallon, Felicia,
            # Bishamon, Q-Bee and Lei-Lei a recovery at all; their handlers
            # compute it, so there is no literal to find.
            #
            # Kept PER DIRECTION because three characters disagree across it --
            # Q-Bee by seven ticks (59 vs 52), Demitri by four, Bishamon by two.
            # A single value would be wrong for them.
            want = {0x44: "getup", 0x45: "roll_toward", 0x47: "roll_away",
                    0x46: "roll_recovery_toward", 0x48: "roll_recovery_away"}
            for aid, what in want.items():
                blk = anim_block(tbl, aid)
                got = anim_length(blk)
                # A ZERO-tick block means "this character does not use this id",
                # not "the recovery is instantaneous". Felicia's 0x46/0x48 are
                # both empty and her post-slide time lives in phases 10 and 12
                # instead, so publishing 0 would understate her. Omitted, and
                # the model withholds rather than claiming nothing follows.
                if got and got[0] > 0:
                    per[what] = {"id": aid, "block": blk,
                                 "ticks": got[0], "frames": got[1],
                                 "durations": frame_durations(blk, got[1]),
                                 "flag23": frame_flag23(blk, got[1])}
            chars[cid] = {"slide": r["slides"].get(cid), "hurt_table": tbl,
                          "anims": per}
        decoded[h] = {
            "kind": r["kind"], "slide_state": r["slide_state"],
            "recovery_state": r.get("recovery_state"),
            "multi_segment": r.get("multi_segment", False),
            "getup_state": r.get("getup_state"),
            "recovery_animates_first": r.get("recovery_animates_first", False),
            "getup_animates_first": r.get("getup_animates_first", False),
            "recovery_exit": r.get("recovery_exit"),
            "getup_exit": r.get("getup_exit"),
            "recovery_anim_driven": r.get("recovery_anim_driven", False),
            "getup_anim_driven": r.get("getup_anim_driven", False),
            "roll_next_state": r["roll_next_state"], "n_phases": r["n_phases"],
            "y_vel": r["y_vel"], "y_acc": r["y_acc"],
            "own_ground_test": r.get("own_ground_test", False), "chars": chars,
        }
    d["decoded"] = decoded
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
    A("--")
    A("-- BOTH NUMBERS ARE RIGHT. What was wrong was adding them together.")
    A("--")
    A("-- This comment used to read 'verified 34 + 11 = 45 against a live")
    A("-- capture of type 0, delta 0'. That was a false confirmation, and the")
    A("-- coincidence behind it is now measured. For KNOCKDOWN_TYPE 0 the")
    A("-- FIRST AIR_STATE run is 45 ticks, and it decomposes as:")
    A("--")
    A("--   12 ticks  HITFREEZE counting 11 -> 0, AIR_STATE already set and")
    A("--             Y_POS not moving at all")
    A("--   33 ticks  the launch actually flying")
    A("--")
    A("-- The launch arc is 34 ticks counted from its first moving tick through")
    A("-- the tick it reaches the floor, and that last tick already reads")
    A("-- AIR_STATE 0 -- so 33 of the 34 are observable as airborne. The bounce")
    A("-- is a separate 11-tick run, 7 ticks of ground contact later, and it")
    A("-- matches its record exactly.")
    A("--")
    A("-- So `launch` is the launch and `bounce` is the bounce; neither is the")
    A("-- time to the ground, because that also contains hit-freeze. The freeze")
    A("-- is readable (HITFREEZE, +0x45), so a caller CAN compute it -- what it")
    A("-- must not do is add these two together. Measured 2026-08-02 from")
    A("-- record_animation_roll-bulleta.ndjson; see docs/wakeup-decoded.md #16.")
    A("WakeupRom.AIRBORNE = {")
    for i, a in enumerate(d["airborne"]):
        A("  [%d] = { launch = %s, bounce = %s, launch_rec = %d, bounce_rec = %d },"
          % (i, a["launch"] if a["launch"] is not None else "nil",
             a["bounce"] if a["bounce"] is not None else "nil",
             a["launch_rec"], a["bounce_rec"]))
    A("}")
    A("")
    A("-- ALL ELEVEN handlers, decoded. Keyed by handler address, then by")
    A("-- CHAR_ID -- because the slide is NOT a property of the handler: five")
    A("-- characters share 0x024EA4 and each supplies their own animation")
    A("-- block, so the same code slides 20 ticks for Zabel and 24 for the")
    A("-- other four. The anims differ per character for every kind.")
    A("--")
    A("-- `kind` is how the slide ENDS, and there are three:")
    A("--   timer      +0x26 armed with a literal, counted down")
    A("--   animation  exit when ANIM_NEW_FLAG (+0x21) goes negative")
    A("--   physics    a ballistic hop; Physics_IntegrateAndGroundTest")
    A("--              (0x0273E2) runs until it reports the floor")
    A("--   anim-or-timer  Lei-Lei tests both; first to fire wins")
    A("--")
    A("-- `slide_state` is the LANDED_STATE the slide runs in. It is NOT always")
    A("-- 6: phase 0 picks its own successor, so Bishamon goes 0->4->6 while")
    A("-- Demitri goes 0->2->4 and Lei-Lei slides in 2. A probe that watched")
    A("-- phase 6 for everyone measured the recovery for some characters and")
    A("-- nothing at all for the four who have no phase 6.")
    A("-- One-instruction `jmp` trampolines in Roll_Handlers: the pointer the")
    A("-- game dispatches to, mapped to the handler it actually runs. Slot 24")
    A("-- (Oboro/Shadow Bishamon) reaches Bishamon's roll this way. Read as a")
    A("-- handler in its own right it decodes as nothing -- there is no phase")
    A("-- table at a `jmp` -- and that character withholds every figure forever.")
    A("WakeupRom.THUNKS = {")
    for src in sorted(d["thunks"]):
        A("  [0x%06X] = 0x%06X," % (src, d["thunks"][src]))
    A("}")
    A("")
    A("WakeupRom.DECODED = {")
    for h in sorted(d["decoded"]):
        rec = d["decoded"][h]
        if "undecoded" in rec:
            A("  -- 0x%06X undecoded: %s" % (h, rec["undecoded"]))
            continue
        A("  [0x%06X] = {" % h)
        A('    kind = "%s", slide_state = %d, roll_next_state = %d, n_phases = %d,'
          % (rec["kind"], rec["slide_state"], rec["roll_next_state"],
             rec["n_phases"]))
        # Where the SLIDE phase sends LANDED_STATE when it ends -- the recovery's
        # phase, read off the slide's own exit rather than inferred. It cannot be
        # inferred: the shared handler runs 0 -> 4 -> 6 -> 2, so its recovery has
        # a LOWER number than its slide, and `state > slide_state` misses it.
        # nil means the slide goes straight to actionable with no recovery phase
        # at all, which is true for Demitri and Bishamon.
        A("    recovery_state = %s,"
          % (rec["recovery_state"] if rec["recovery_state"] is not None else "nil"))
        # true when the phase after the slide RE-ARMS the arc instead of
        # recovering -- Felicia rolls in two hops, so what follows her slide is
        # another segment of the roll, not the end of it.
        A("    multi_segment = %s,"
          % ("true" if rec["multi_segment"] else "false"))
        # Whether these phases exit on ANIM_NEW_FLAG (+0x21). Where they do, an
        # animation remainder is exact; where they do not (+0x23) the timing is
        # not decoded and the model must withhold. Q-Bee's recovery and the
        # get-ups of Victor, Felicia and Q-Bee are the exceptions.
        # Where the no-roll GET-UP runs. Victor's is phase 6, not 2.
        A("    getup_state = %s,"
          % (rec["getup_state"] if rec["getup_state"] is not None else "nil"))
        # How each phase decides it is finished. "anim" = ANIM_NEW_FLAG's sign
        # bit; "f23_neg"/"f23_zero" = player +0x23, which is byte 3 of the
        # current animation frame, tested for sign or for zero.
        # Whether the phase calls Animate_Frame BEFORE its exit test. If it
        # does it sees the new frame the same tick and spends none of it; if it
        # tests first it notices one tick later and that tick is spent.
        A("    recovery_animates_first = %s, getup_animates_first = %s,"
          % ("true" if rec["recovery_animates_first"] else "false",
             "true" if rec["getup_animates_first"] else "false"))
        A('    recovery_exit = %s, getup_exit = %s,'
          % ('"%s"' % rec["recovery_exit"] if rec["recovery_exit"] else "nil",
             '"%s"' % rec["getup_exit"] if rec["getup_exit"] else "nil"))
        A("    recovery_anim_driven = %s, getup_anim_driven = %s,"
          % ("true" if rec["recovery_anim_driven"] else "false",
             "true" if rec["getup_anim_driven"] else "false"))
        if rec["kind"] == "physics":
            A("    -- hop: Y velocity %+.4f, Y acceleration %+.5f (16.16)"
              % (rec["y_vel"] / 65536.0, rec["y_acc"] / 65536.0))
            A("    y_vel = %d, y_acc = %d," % (rec["y_vel"], rec["y_acc"]))
            # Felicia re-tests the floor herself instead of using the carry the
            # integrator returned: no Y-velocity condition and an INCLUSIVE
            # floor. A caller simulating the arc forward must use HER test or it
            # is one tick long for her and only her.
            A("    own_ground_test = %s,"
              % ("true" if rec["own_ground_test"] else "false"))
        A("    chars = {")
        for cid in sorted(rec["chars"]):
            c = rec["chars"][cid]
            A("      [%d] = { -- %s" % (cid, NAMES[cid]))
            A("        slide = %s, hurt_table = 0x%06X,"
              % (c["slide"] if c["slide"] is not None else "nil", c["hurt_table"]))
            A("        anims = {")
            for what in ("getup", "roll_toward", "roll_away",
                         "roll_recovery_toward", "roll_recovery_away"):
                a = c["anims"].get(what)
                if not a:
                    continue
                A("          %-14s = { id = 0x%02X, block = 0x%06X, ticks = %d, frames = %d,"
                  % (what, a["id"], a["block"], a["ticks"], a["frames"]))
                # Per-frame durations, so a live cursor (+0x1C frame record,
                # +0x20 ticks left) can be turned into ticks REMAINING rather
                # than only ticks total.
                A("                           durations = { %s },"
                  % ", ".join(str(x) for x in a["durations"]))
                A("                           flag23 = { %s } },"
                  % ", ".join(str(x) for x in a["flag23"]))
            A("        },")
            A("      },")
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
