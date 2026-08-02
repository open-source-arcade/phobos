#!/usr/bin/env python3
"""Extract every character's roll/getup handler constants, mechanically.

    tools/roll_handlers_from_rom.py            # report all 11 handlers
    tools/roll_handlers_from_rom.py --check    # assert all eight live anchors
    tools/roll_handlers_from_rom.py --paths    # per-path detail, for a writeup

Roll_Handlers (0x0BD47A) dispatches per character. There are eleven distinct
handlers for sixteen slots, and every one is a jump table on LANDED_STATE --
but that is where the similarity stops, which is what the first version of this
tool got wrong.

THREE THINGS THAT VARY PER CHARACTER, all of which were once assumed fixed:

  1. HOW MANY PHASES. Not always four. Demitri, Gallon, Q-Bee and Lei-Lei have
     THREE; Felicia has SEVEN. The table says so itself: entry 0 points at the
     first phase body, which sits immediately after the table, so
     `entries = table[0] / 2`. The previous version guessed the length by
     testing whether a target landed within 0x400 bytes of the handler, and
     called anything else "table too short" -- a statement about the heuristic,
     not about the ROM.

  2. WHICH PHASE SLIDES. Not always phase 6. Phase 0 chooses the next
     LANDED_STATE itself and characters disagree: Bishamon's roll branch does
     `addq.b #4` (0 -> 4 -> 6), Demitri's does `addq.b #2` (0 -> 2 -> 4), and
     Lei-Lei slides in phase 2. A probe that measured "how long is phase 6"
     therefore measured the RECOVERY for some characters and nothing at all for
     the four with no phase 6 -- which is exactly what happened, and it read as
     an absence of data rather than a mismeasurement.

  3. HOW THE SLIDE ENDS. Three mechanisms, not two:

       timer      +0x26 is armed with a literal and counted down.
                  Morrigan, Lilith, Q-Bee.
       animation  X_POS += X_VELOCITY each tick, exit when ANIM_NEW_FLAG
                  (+0x21) goes NEGATIVE -- bit 0x80 of the animation frame
                  flag. The shared handler 0x024EA4, Gallon, Lei-Lei.
       physics    a ballistic HOP. Phase 0 loads X velocity, Y velocity and Y
                  acceleration, and the slide phase calls
                  Physics_IntegrateAndGroundTest (0x0273E2) until it reports
                  the floor. Bulleta, Demitri, Victor, Bishamon, Felicia.

     The physics kind is computable in closed form -- and it is not a guess,
     because the integrator is four adds and a compare (verified instruction by
     instruction, not from its Ghidra comment):

         X_VEL += X_ACC ; X_POS += X_VEL ; Y_VEL += Y_ACC ; Y_POS += Y_VEL
         landed iff Y_VEL < 0 and Y_POS < FLOOR_Y

     so simulating it with the phase-0 constants gives the tick count exactly,
     including the integer rounding. This tool simulates rather than solving
     2v/g, because the closed form is off by one wherever the arc lands on an
     exact tick boundary (Felicia does).

WHY IT USES THE REAL DISASSEMBLER. A first version walked raw bytes two at a
time, matching instruction patterns by hand. It mis-parsed, drifted out of
alignment, and found ONE of Morrigan's three phase-0 animations instead of
three -- while still producing a full, plausible-looking table for all eleven
handlers. That table would have been published as per-character frame data.
tools/m68k_english.py already decodes instructions correctly; re-implementing
that badly is not a shortcut.

THE GATES. Eight, covering all three mechanisms, each anchored to an
independent live measurement rather than to this tool's own reasoning:

    Morrigan  0x039112  timer      24   hand-decoded, wakeup-decoded #11
    Lilith    0x04DB5A  timer      24   measured, #15
    Zabel     0x024EA4  animation  20   measured, #14
    Anakaris  0x024EA4  animation  24   measured, #15
    Aulbath   0x024EA4  animation  24   measured, #15 (the H1/H2 discriminator)
    Sasquatch 0x024EA4  animation  24   measured, #15
    Jedah     0x024EA4  animation  24   measured, #15
    Bishamon  0x042F2E  physics    28   measured, #15 -- the value that had no
                                        mechanism until the physics kind was
                                        decoded, and now the physics anchor

COVERING EVERY MECHANISM matters more than the count: the previous gate checked
Morrigan alone, and it passed happily while eight of eleven handlers were being
reported UNDECODED and the animation kind's own arithmetic was untested.

THE ANCHORS ARE KEYED BY (handler, char_id), not by handler. Five characters
share 0x024EA4 and each brings their own animation block, so the same code
slides 20 for Zabel and 24 for the other four. A per-handler gate lets one
character's number stand for the group, which is the specific generalisation
this project has had to retract before.

WHAT IT STILL WILL NOT CLAIM. A handler whose slide phase cannot be identified,
or whose animation-kind block length is unknown, is emitted as UNDECODED rather
than filled in with a default. The model (scripts/state/wakeup-model.lua, rule
4) then keeps withholding for that character, which is the correct outcome.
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
SET_HURT_ANIM = 0x027EC0     # SetHurtAnimationById -- d0 holds the animation id
ANIMATE_FRAME = 0x027F70     # the "keep going" tail
PHYSICS_STEP  = 0x0273E2     # Physics_IntegrateAndGroundTest

# Player-struct offsets this cares about, by name, so the matcher below reads.
OFF_LANDED, OFF_ROLL_DIR, OFF_FACING = 0x07, 0x0A, 0x0B
OFF_ANIM_NEW, OFF_DOWN_TIMER = 0x21, 0x26
OFF_X_VEL, OFF_Y_VEL, OFF_X_ACC, OFF_Y_ACC = 0x40, 0x44, 0x48, 0x4C

# What the hand decode and the live captures established. Keyed by (handler,
# char_id) because the ANIMATION kind is NOT a property of the handler: five
# characters share 0x024EA4 and each supplies their own animation block, so the
# same code slides 20 ticks for Zabel and 24 for the other four. Keying the
# gate by handler alone let one character's number stand for the group -- the
# precise mistake this project keeps having to retract.
ANCHORS = {
    (0x039112,  5): ("timer",     24, "Morrigan, hand-decoded + verify_roll_timeline"),
    (0x04DB5A, 14): ("timer",     24, "Lilith, measured (wakeup-decoded #15)"),
    (0x024EA4,  4): ("animation", 20, "Zabel, measured (#14)"),
    (0x024EA4,  6): ("animation", 24, "Anakaris, measured (#15)"),
    (0x024EA4,  9): ("animation", 24, "Aulbath, measured (#15) -- the H1/H2 discriminator"),
    (0x024EA4, 10): ("animation", 24, "Sasquatch, measured (#15)"),
    (0x024EA4, 15): ("animation", 24, "Jedah, measured (#15)"),
    (0x042F2E,  8): ("physics",   28, "Bishamon, measured (#15)"),
}
MORRIGAN_HANDLER = 0x039112
MORRIGAN_ORACLE = {"slide": 24, "getup": 0x44, "toward": 0x45, "away": 0x47,
                   "recovery": 0x46}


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


def s32(v):
    return v - 0x100000000 if v & 0x80000000 else v


def resolve_thunk(handler):
    """Follow a one-instruction `jmp` trampoline to the real handler.

    Roll_Handlers has TWELVE distinct pointers across its 32 slots, but only
    ELEVEN handlers: slot 24 (0x18) points at 0x053CC0, which is a single
    `jmp 0x042F2E` into Bishamon's. Slot 24 is Oboro/Shadow Bishamon, and it
    shares Bishamon's roll exactly -- it also shares his hurt-animation table,
    since entries 16..31 of 0x0BCF7A duplicate 0..15.

    Read as a twelfth handler it decodes as nothing (there is no phase table at
    a `jmp`), and a consumer then withholds every figure for that character
    forever. One instruction is the whole difference between "a secret variant
    we cannot model" and "Bishamon".
    """
    ins = disasm(handler, 1)
    if ins:
        m = re.match(r"jmp (0x[0-9a-f]+)\.l$", ins[0]["asm"])
        if m:
            return int(m.group(1), 16)
    return handler


def phase_table(handler):
    """(table_addr, [phase bodies]) -- length read from the table itself.

    Entry 0 points at the first phase body, which the assembler placed
    immediately after the table, so `table[0] / 2` IS the number of entries.
    That is the ROM stating its own length instead of this tool guessing it.
    """
    ins = disasm(handler, 6)
    if not ins:
        return None, None
    tbl = None
    for i in ins[:4]:
        m = re.match(r"move\.w (0x[0-9a-f]+)\(pc, d0\.w\), d1", i["asm"])
        if m:
            tbl = int(m.group(1), 16)
            break
    if tbl is None:
        return None, None

    raw = bytes(G.dump(tbl, tbl + 0x40, view="code"))
    first = struct.unpack_from(">h", raw, 0)[0]
    if first <= 0 or first % 2 or first > 0x40:
        return tbl, None
    n = first // 2
    phases = [tbl + struct.unpack_from(">h", raw, k * 2)[0] for k in range(n)]
    # Every body must be even and forward of the table -- a self-describing
    # length is only trustworthy if what it describes is actually code.
    if any(p & 1 or p < tbl for p in phases):
        return tbl, None
    return tbl, phases


def code_index(phases, count=90):
    """Address -> (asm, next_addr), disassembled from EACH phase body.

    One linear pass from phase 0 is not enough: m68k_english.py disassembles a
    FUNCTION, and every phase ends in `jmp`, so the stream stops at the end of
    phase 0 and the index never reaches the phase that slides. That produced a
    confident "no phase moves the player" for handlers whose slide phase was
    simply outside the window.
    """
    idx = {}
    for p in phases:
        ins = disasm(p, count)
        for k, i in enumerate(ins):
            a = int(i["addr"], 16)
            nxt = int(ins[k + 1]["addr"], 16) if k + 1 < len(ins) else None
            idx.setdefault(a, (i["asm"], nxt))
    return idx


def walk(idx, pc, limit=80):
    """Execute one PATH linearly: track immediates, follow `bra`, stop at `jmp`.

    Deliberately NOT a branch explorer. Phase 0 picks between roll-toward,
    roll-away and no-roll, and those three paths load DIFFERENT constants into
    the same registers before converging on a shared tail. A linear scan of the
    whole phase sees all three and keeps the last, which silently attributes the
    getup's arc to the roll -- the exact species of plausible-looking error this
    tool's history is made of. So: pick a path, walk only it.
    """
    regs, st = {}, {"anim": None, "stores": {}, "landed_delta": None,
                    "landed_set": None, "end": None}
    seen = set()
    while pc is not None and pc not in seen and len(seen) < limit:
        seen.add(pc)
        got = idx.get(pc)
        if got is None:
            break
        asm, nxt = got

        m = re.match(r"moveq (0x[0-9a-f]+), d(\d)$", asm)
        if m:
            regs[int(m.group(2))] = int(m.group(1), 16)
            pc = nxt; continue
        m = re.match(r"move\.l (0x[0-9a-f]+), d(\d)$", asm)
        if m:
            regs[int(m.group(2))] = s32(int(m.group(1), 16))
            pc = nxt; continue
        m = re.match(r"neg\.l d(\d)$", asm)
        if m:
            r = int(m.group(1))
            regs[r] = -regs.get(r, 0)
            pc = nxt; continue

        # where phase 0 sends LANDED_STATE next -- this is what decides which
        # phase actually slides, and characters disagree about it.
        #
        # MATCHED BEFORE the general store patterns below, deliberately.
        # `move.b 0x4, 0x7(a6)` is both "a store to +0x07" and "the next
        # LANDED_STATE"; when the general pattern was tried first it consumed
        # the instruction and every character who assigns the state (rather
        # than adding to it) reported "sets no next LANDED_STATE" -- Morrigan
        # among them, which is the one handler we have a hand decode for.
        m = re.match(r"addq\.b (0x[0-9a-f]+), 0x7\(a6\)$", asm)
        if m:
            st["landed_delta"] = int(m.group(1), 16)
            pc = nxt; continue
        m = re.match(r"move\.b (0x[0-9a-f]+), 0x7\(a6\)$", asm)
        if m:
            st["landed_set"] = int(m.group(1), 16)
            pc = nxt; continue

        # stores into the player struct, register or immediate source
        m = re.match(r"move\.[lbw] d(\d), (0x[0-9a-f]+)\(a6\)$", asm)
        if m:
            st["stores"][int(m.group(2), 16)] = regs.get(int(m.group(1)))
            pc = nxt; continue
        m = re.match(r"move\.([lbw]) (0x[0-9a-f]+), (0x[0-9a-f]+)\(a6\)$", asm)
        if m:
            v = int(m.group(2), 16)
            st["stores"][int(m.group(3), 16)] = s32(v) if m.group(1) == "l" else v
            pc = nxt; continue
        m = re.match(r"clr\.[lbw] (0x[0-9a-f]+)\(a6\)$", asm)
        if m:
            st["stores"][int(m.group(1), 16)] = 0
            pc = nxt; continue

        # `bra` is a local hop to the path's shared tail -- UNLESS it leaves the
        # handler, which is how the shared handler 0x024EA4 calls
        # SetHurtAnimationById: `bra.w 0x27ec0`, where everyone else writes
        # `jmp 0x27ec0.l`. Following it blindly walked off the index and the
        # handler five characters share reported zero resolved paths.
        m = re.match(r"bra\.[bw] (0x[0-9a-f]+)$", asm)
        if m:
            tgt = int(m.group(1), 16)
            if tgt == SET_HURT_ANIM or tgt not in idx:
                st["end"] = tgt
                if tgt == SET_HURT_ANIM:
                    st["anim"] = regs.get(0)
                break
            pc = tgt; continue
        m = re.match(r"jmp (0x[0-9a-f]+)\.l$", asm)
        if m:
            tgt = int(m.group(1), 16)
            st["end"] = tgt
            if tgt == SET_HURT_ANIM:
                st["anim"] = regs.get(0)
            break
        if asm.startswith("rts"):
            break
        pc = nxt
    return st


def roll_paths(idx, p0):
    """The three outcomes of phase 0, keyed by the animation each one loads.

    Phase 0 always branches on ROLL_DIRECTION (+0x0A) three ways, but with two
    different idioms: `tst / beq no-roll / bmi away / fallthrough toward`
    (most) and `tst / bgt toward / blt away / fallthrough no-roll` (Felicia).
    Both are read here rather than assuming the first, because assuming it
    silently swaps the roll and getup constants for one character.
    """
    # The PROLOGUE, before the branch. Bulleta, Demitri, Morrigan and Lilith
    # advance LANDED_STATE here -- once, for all three outcomes -- while
    # Bishamon and Gallon do it separately on each path. Read the prologue
    # first and let a path override it, or the characters that decide early
    # look like they never decide at all.
    pre = {"landed_delta": None, "landed_set": None}
    pc = p0
    for _ in range(12):
        got = idx.get(pc)
        if got is None:
            return {}
        asm, nxt = got
        m = re.match(r"addq\.b (0x[0-9a-f]+), 0x7\(a6\)$", asm)
        if m:
            pre["landed_delta"] = int(m.group(1), 16)
        m = re.match(r"move\.b (0x[0-9a-f]+), 0x7\(a6\)$", asm)
        if m:
            pre["landed_set"] = int(m.group(1), 16)
        if re.match(r"tst\.b 0x[0]?a\(a6\)$", asm):
            pc = nxt
            break
        pc = nxt
    else:
        return {}

    targets = {}
    for _ in range(4):
        got = idx.get(pc)
        if got is None:
            break
        asm, nxt = got
        m = re.match(r"b(eq|mi|gt|lt)\.[bw] (0x[0-9a-f]+)$", asm)
        if not m:
            break
        targets[m.group(1)] = int(m.group(2), 16)
        pc = nxt
    targets["fall"] = pc

    # WHERE EACH PATH LEAVES LANDED_STATE, accumulated properly.
    #
    # The prologue and the branch BOTH execute, so their `addq`s ADD: Lei-Lei's
    # phase 0 adds 2 before the branch and her no-roll branch adds 2 again, so
    # she gets up in phase 4. Taking only the branch's delta said 2, and the
    # probe then watched a phase she never enters -- reporting "0 phases
    # checked" rather than a wrong number, which is the only reason it showed.
    #
    # A `move.b` OVERRIDES rather than adds (Victor's no-roll writes 6
    # outright), and phase 0 is entered at LANDED_STATE 0, so that is the base.
    base = pre["landed_set"] if pre["landed_set"] is not None else (pre["landed_delta"] or 0)

    out = {}
    for key, addr in targets.items():
        st = walk(idx, addr)
        if st["landed_set"] is not None:
            st["next_state"] = st["landed_set"]
        elif st["landed_delta"] is not None:
            st["next_state"] = base + st["landed_delta"]
        elif pre["landed_set"] is not None or pre["landed_delta"] is not None:
            st["next_state"] = base
        else:
            st["next_state"] = None
        if st["anim"] is not None:
            out[st["anim"]] = st
    return out


def simulate_hop(y_vel, y_acc, limit=600, own_test=False):
    """Ticks of Physics_IntegrateAndGroundTest until it reports the floor.

    Y_VEL += Y_ACC then Y_POS += Y_VEL, and landed iff Y_VEL < 0 AND
    Y_POS < FLOOR_Y. Y_POS is measured RELATIVE to the floor, which is where
    the arc starts: the character is on the ground when phase 0 arms it.

    Simulated, not solved. The closed form 2*v/|a| is exact only when the arc
    does not land on a tick boundary; Felicia's does (2*0x49249/0xA72F is 14.0
    to five places) and the integer path decides it, not the algebra.
    """
    if not y_acc or y_acc >= 0 or y_vel <= 0:
        return None
    v, p = y_vel, 0
    for t in range(1, limit + 1):
        v += y_acc
        p += v
        if own_test:
            # FELICIA'S OWN TEST, and it is genuinely different. Her slide
            # phase throws away the routine's carry and re-compares:
            #     move.w 0x3a(a6), d0 ; cmp.w 0x14(a6), d0 ; bcs <keep falling>
            # which continues only while FLOOR_Y < Y_POS. Two differences from
            # the shared test: no Y-velocity condition at all, and the floor is
            # INCLUSIVE. Her arc reaches exactly p == 0 on tick 13, so the
            # strict test says 14 and hers says 13 -- and 13 is what she
            # measures. One tick, found only because the check carried no
            # tolerance.
            if p <= 0:
                return t
        elif v < 0 and p < 0:
            return t
    return None


def classify_phase(idx, lo, hi):
    """What this phase DOES: how it moves the player and how it stops."""
    out = {"integrates_x": False, "physics": False, "anim_exit": False,
           "timer_tick": False, "anims": [], "arms_timer": None,
           "y_vel": None, "y_acc": None, "own_ground_test": False,
           "landed_set": None, "landed_delta": None}
    pc = lo
    while pc is not None and pc < hi:
        got = idx.get(pc)
        if got is None:
            break
        asm, nxt = got
        if re.match(r"add\.l d\d, 0x10\(a6\)$", asm):
            out["integrates_x"] = True
        elif re.match(r"jsr 0x2?73e2\.l$", asm):
            out["physics"] = True
        elif re.match(r"cmp\.w 0x14\(a6\), d0$", asm):
            # The phase re-testing the floor ITSELF instead of branching on the
            # carry the integrator returned. Felicia does; nobody else does.
            out["own_ground_test"] = True
        elif re.match(r"tst\.b 0x21\(a6\)$", asm):
            # THE BRANCH DECIDES THE MEANING, not the byte.
            #
            #   bpl / bmi   the SIGN test: bit 0x80, "the animation block has
            #               ended". This is the exit an animation remainder
            #               describes.
            #   bne / beq   "is ANIM_NEW_FLAG non-zero", which clears a few
            #               ticks into a block, nowhere near its end.
            #
            # Detecting only the tst treated the second as the first, and put a
            # 23-tick countdown on Bulleta's 9-tick get-up wait and a 32-tick
            # one on Demitri's.
            follow = idx.get(nxt) if nxt else None
            if follow and re.match(r"b(pl|mi)\.[bw] ", follow[0]):
                out["anim_exit"] = True
        elif re.match(r"subq\.b 0x1, 0x26\(a6\)$", asm):
            out["timer_tick"] = True
        else:
            m = re.match(r"move\.b (0x[0-9a-f]+), 0x26\(a6\)$", asm)
            if m:
                out["arms_timer"] = int(m.group(1), 16)
            # Felicia arms her arc in phase 2, not phase 0, so the constants
            # have to be picked up while walking forward as well as off the
            # phase-0 path -- otherwise she decodes as physics with no numbers.
            m = re.match(r"move\.l (0x[0-9a-f]+), 0x44\(a6\)$", asm)
            if m:
                out["y_vel"] = s32(int(m.group(1), 16))
            m = re.match(r"move\.l (0x[0-9a-f]+), 0x4c\(a6\)$", asm)
            if m:
                out["y_acc"] = s32(int(m.group(1), 16))
            # Where this phase sends LANDED_STATE when it finishes. For the
            # slide phase that IS the recovery's state, and it cannot be
            # inferred numerically: the shared handler runs 0 -> 4 -> 6 -> 2,
            # so its recovery phase has a LOWER number than its slide.
            m = re.match(r"move\.b (0x[0-9a-f]+), 0x7\(a6\)$", asm)
            if m:
                out["landed_set"] = int(m.group(1), 16)
            m = re.match(r"addq\.b (0x[0-9a-f]+), 0x7\(a6\)$", asm)
            if m:
                out["landed_delta"] = int(m.group(1), 16)
            m = re.match(r"moveq (0x[0-9a-f]+), d0$", asm)
            if m:
                out["anims"].append(int(m.group(1), 16))
        pc = nxt
    return out


HURT_ANIM_TABLES = 0xBCF7A   # per-character pointer array; roll/getup live here


def anim_cycle_one(cid, anim_id):
    """One cycle of an animation block, for the animation-kind slide.

    Delegates the frame-record arithmetic to the wakeup table extractor rather
    than re-deriving it here: the 0x40-counts / 0x80-does-not rule was settled
    by measurement there, and two copies of a rule are how they drift apart.

    THE TABLE IS THE *HURT* ONE (0xBCF7A), not the main animation table at
    0xBCE7A -- the roll and getup ids 0x44/0x45/0x47 are indices into a
    character's HURT block list. Read through the main table, Zabel's 0x47
    resolves to 0x1643D2 and measures 0 ticks; through the hurt table it is
    0x16E37A and 20, which is both the block seen live at slide start and the
    measured slide.

    Toward (0x45) and away (0x47) are DIFFERENT blocks for most characters but
    the same length in ticks for all of them, so the slide does not depend on
    which way the roll went. Checked, not assumed -- the two ids are summed
    separately below and disagreement is reported rather than averaged.
    """
    try:
        import wakeup_tables_from_rom as W
    except Exception:
        return None
    if cid > 15:
        return None
    raw = bytes(G.dump_data(HURT_ANIM_TABLES, HURT_ANIM_TABLES + 0x40))
    base = struct.unpack_from(">I", raw, cid * 4)[0]
    lens = []
    for aid in (anim_id, 0x45, 0x47):
        try:
            got = W.anim_length(W.anim_block(base, aid))
        except Exception:
            continue
        if got:
            lens.append(got[0])
    if not lens:
        return None
    if len(set(lens)) != 1:
        return None          # toward and away disagree: say nothing, not a mean
    return lens[0]


def extract(handler, char_ids):
    """-> dict, or {'undecoded': reason}."""
    tbl, phases = phase_table(handler)
    if not phases:
        return {"undecoded": "no self-describing phase table at %s"
                % (hex(tbl) if tbl else "?")}

    idx = code_index(phases)
    paths = roll_paths(idx, phases[0])

    # Label by animation id: 0x44 is the no-roll getup, 0x45 toward, 0x47 away.
    # The ids are the game's, not an ordering this tool imposes.
    #
    # Requiring all THREE paths was too strict: Lei-Lei's no-roll branch loads
    # its animation id from memory (+0x35D) rather than as a literal, so its id
    # is not knowable statically -- which says nothing about the two roll paths,
    # and those are what the slide is measured from.
    getup = paths.get(0x44)
    roll = paths.get(0x45) or paths.get(0x47)
    if roll is None:
        return {"undecoded": "no 0x45/0x47 roll path in phase 0 (saw %s)"
                % (",".join(hex(a) for a in sorted(paths)) or "none")}

    # Which LANDED_STATE the roll path hands off to, and therefore which phase
    # runs the slide. Phase 0 is entered at LANDED_STATE 0.
    nxt = roll["next_state"]
    if nxt is None:
        return {"undecoded": "roll path sets no next LANDED_STATE"}

    bounds = sorted(phases) + [max(phases) + 0x120]
    def body(state):
        k = state // 2
        if k >= len(phases):
            return None
        p = phases[k]
        return p, min(x for x in bounds if x > p)

    # Walk forward from the roll's next state until a phase actually moves the
    # player. The intervening phases are waits (down-timer, animation flag) and
    # are not the slide -- measuring one of those is what produced "3-5 ticks".
    slide_state, slide, kind, own_test = None, None, None, False
    recovery_state = None
    multi_segment = False
    # Carried forward across phases, because the phase that ARMS is often not
    # the phase that spends: Morrigan arms +0x26 in phase 4 and counts it in
    # phase 6, Felicia arms her arc in phase 2 and flies it in phase 4.
    armed = roll["stores"].get(OFF_DOWN_TIMER)
    y_vel = roll["stores"].get(OFF_Y_VEL)
    y_acc = roll["stores"].get(OFF_Y_ACC)
    state = nxt
    for _ in range(len(phases)):
        b = body(state)
        if b is None:
            break
        c = classify_phase(idx, *b)
        if c["arms_timer"] is not None:
            armed = c["arms_timer"]
        if c["y_vel"] is not None:
            y_vel, y_acc = c["y_vel"], c["y_acc"]

        if c["physics"]:
            slide_state, kind = state, "physics"
            own_test = c["own_ground_test"]
            recovery_state = (c["landed_set"] if c["landed_set"] is not None
                              else (state + c["landed_delta"])
                              if c["landed_delta"] is not None else None)
            break
        # Lei-Lei's slide phase tests BOTH: the animation flag first, then the
        # timer. Whichever fires first ends it, so the honest answer is the
        # minimum of the two -- reported as its own kind rather than filed
        # under whichever test the matcher happened to check first.
        if c["timer_tick"] and c["anim_exit"]:
            slide_state, kind = state, "anim-or-timer"
            recovery_state = (c["landed_set"] if c["landed_set"] is not None
                              else (state + c["landed_delta"])
                              if c["landed_delta"] is not None else None)
            break
        if c["timer_tick"]:
            slide_state, kind = state, "timer"
            recovery_state = (c["landed_set"] if c["landed_set"] is not None
                              else (state + c["landed_delta"])
                              if c["landed_delta"] is not None else None)
            break
        if c["integrates_x"] and c["anim_exit"]:
            slide_state, kind = state, "animation"
            recovery_state = (c["landed_set"] if c["landed_set"] is not None
                              else (state + c["landed_delta"])
                              if c["landed_delta"] is not None else None)
            break
        state += 2

    if slide_state is None:
        return {"undecoded": "no phase between %d and %d moves the player"
                % (nxt, 2 * (len(phases) - 1))}

    # PER CHARACTER, always -- even where the answer turns out to be uniform.
    # Only the animation kind actually varies within a handler, but computing
    # it per character is what makes that visible instead of letting whichever
    # character happens to be first speak for the rest.
    slides = {}
    # Slot 11 is Random Select, a select-screen entry whose hurt-table pointer
    # ALIASES Zabel's. Left in, it contributes a sixth row of Zabel's numbers
    # under another name -- and 0x0B is the documented phase-dependent id, so
    # it reads as a real character to anything downstream.
    for cid in [c for c in char_ids if c != 11]:
        if kind == "physics":
            slides[cid] = simulate_hop(y_vel, y_acc, own_test=own_test)
        elif kind == "timer":
            slides[cid] = armed
        elif kind == "animation":
            slides[cid] = anim_cycle_one(cid, roll["anim"])
        else:                                    # anim-or-timer: first to fire
            cand = [x for x in (anim_cycle_one(cid, roll["anim"]), armed) if x]
            slides[cid] = min(cand) if cand else None
    vals = set(slides.values())
    slide = vals.pop() if len(vals) == 1 else None

    # IS THE PHASE AFTER THE SLIDE A RECOVERY, OR ANOTHER SEGMENT OF THE ROLL?
    #
    # Felicia's is not a recovery: it RE-ARMS the arc (writes Y velocity and Y
    # acceleration again) and hands off to a further phase that integrates, so
    # her roll is two hops with a wait between them -- which is what her
    # seven-entry phase table is for. Treated as a recovery it is asked for an
    # animation remainder it does not have, and answers "cannot say" on every
    # tick while looking like a broken countdown.
    #
    # Detected from what the phase DOES, not from the character.
    if recovery_state is not None:
        b = body(recovery_state)
        c2 = classify_phase(idx, *b) if b else None
        if c2 and (c2["y_vel"] is not None or c2["physics"]):
            multi_segment = True
            recovery_state = None

    # DOES THE RECOVERY / GET-UP ACTUALLY WAIT ON THE ANIMATION?
    #
    # Not universally, and assuming so put a 53-tick countdown on a phase that
    # runs 16. Most handlers exit these phases on ANIM_NEW_FLAG (+0x21), so an
    # animation remainder is exact -- but Q-Bee's recovery and the get-ups of
    # Victor, Felicia and Q-Bee test +0x23 instead, a different completion flag
    # whose timing is not decoded. Those must withhold rather than answer from
    # an animation that is not what the phase is watching.
    def tests_anim(state):
        if state is None:
            return False
        b = body(state)
        if not b:
            return False
        return bool(classify_phase(idx, *b)["anim_exit"])

    # WHERE THE GET-UP RUNS is per-character too, exactly like the slide and the
    # recovery. Phase 0's no-roll branch says so: most characters advance to
    # phase 2, but Victor writes `move.b #6, 0x7(a6)` and gets up in phase 6.
    # Hardcoding 2 checked a phase he never enters and found nothing to measure.
    getup_state = getup["next_state"] if getup is not None else None

    # HOW each phase decides it is done. The byte alone is not enough and nor is
    # the branch alone -- it takes both, and there are three combinations:
    #
    #   tst.b 0x21 / bpl   ANIM_NEW_FLAG's sign: the animation block ended
    #   tst.b 0x23 / bpl   +0x23 (frame byte 3) went negative
    #   tst.b 0x23 / bne   +0x23 became zero
    #
    # Q-Bee's recovery and get-up use the second, Felicia's get-up the third.
    def exit_kind(state):
        if state is None:
            return None
        b = body(state)
        if not b:
            return None
        lo, hi = b
        pc = lo
        while pc is not None and pc < hi:
            got = idx.get(pc)
            if got is None:
                break
            asm, nxt = got
            follow = idx.get(nxt) if nxt else None
            br = follow[0] if follow else ""
            if re.match(r"tst\.b 0x21\(a6\)$", asm) and re.match(r"b(pl|mi)\.[bw] ", br):
                return "anim"
            if re.match(r"tst\.b 0x23\(a6\)$", asm):
                if re.match(r"b(pl|mi)\.[bw] ", br):
                    return "f23_neg"
                if re.match(r"b(ne|eq)\.[bw] ", br):
                    return "f23_zero"
            pc = nxt
        return None

    # DOES THE PHASE ANIMATE BEFORE IT TESTS?
    #
    # This is the whole of the off-by-one, and it is mechanical. A phase that
    # calls Animate_Frame (0x027F70) first advances the cursor and then tests
    # the NEW frame, so it sees the transition on the same tick and spends none
    # of it. A phase that tests first is reading the CURRENT frame and notices
    # one tick later, so that tick is spent inside the phase.
    #
    # Q-Bee's recovery animates first and needs no offset; Felicia's get-up
    # tests first and runs one tick longer than the frame data alone says. The
    # same rule explains the +1 that every ANIM_NEW_FLAG phase needed -- they
    # all test before animating.
    def animates_first(state):
        if state is None:
            return False
        b = body(state)
        if not b:
            return False
        lo, hi = b
        pc = lo
        while pc is not None and pc < hi:
            got = idx.get(pc)
            if got is None:
                break
            asm, nxt = got
            if re.match(r"tst\.b 0x2[13]\(a6\)$", asm):
                return False          # tested before any Animate_Frame call
            if re.match(r"jsr 0x2?7f70\.l$", asm):
                return True
            pc = nxt
        return False

    recovery_animates_first = animates_first(recovery_state)
    getup_animates_first = animates_first(getup_state)
    recovery_exit = exit_kind(recovery_state)
    getup_exit = exit_kind(getup_state)
    recovery_anim_driven = tests_anim(recovery_state)
    getup_anim_driven = tests_anim(getup_state)

    rec = classify_phase(idx, *body(slide_state)) if body(slide_state) else None
    recovery = None
    for st in range(slide_state, 2 * len(phases), 2):
        b = body(st)
        if not b:
            break
        c = classify_phase(idx, *b)
        for a in c["anims"]:
            if a not in (roll["anim"], 0x44) and recovery is None:
                recovery = a
        if recovery:
            break

    return {
        "handler": handler, "table": tbl, "phases": phases,
        "n_phases": len(phases), "kind": kind, "slide": slide, "slides": slides,
        "slide_state": slide_state, "roll_next_state": nxt,
        # EXPORTED, not just used locally. The slide length above already
        # honours this flag, so the number was right while the flag itself was
        # not returned -- and a consumer simulating the arc for a LIVE remainder
        # then used the wrong test and ran one tick long on every one of
        # Felicia's ticks. A correct total is not the same as a correct rule.
        "own_ground_test": own_test, "recovery_state": recovery_state,
        "multi_segment": multi_segment,
        "getup_state": getup_state,
        "recovery_exit": recovery_exit, "getup_exit": getup_exit,
        "recovery_animates_first": recovery_animates_first,
        "getup_animates_first": getup_animates_first,
        "recovery_anim_driven": recovery_anim_driven,
        "getup_anim_driven": getup_anim_driven,
        "getup": 0x44, "toward": 0x45, "away": 0x47, "recovery": recovery,
        # The ACCUMULATED values, not phase 0's -- Felicia arms her arc in
        # phase 2, so reporting the phase-0 stores gives her kind=physics with
        # no constants and a slide of None.
        "y_vel": y_vel, "y_acc": y_acc,
        "x_vel": roll["stores"].get(OFF_X_VEL),
        "paths": paths,
    }


def gate(results):
    """Refuse to emit unless all three MECHANISMS reproduce a live anchor."""
    problems = []
    for (h, cid), (kind, slide, who) in sorted(ANCHORS.items()):
        r = results.get(h)
        if not r or "undecoded" in r:
            problems.append("0x%06X (%s) did not extract: %s"
                            % (h, who, r.get("undecoded") if r else "missing"))
            continue
        if r["kind"] != kind:
            problems.append("0x%06X kind=%s, %s says %s" % (h, r["kind"], who, kind))
        got = r["slides"].get(cid)
        if got != slide:
            problems.append("0x%06X char %d slide=%s, %s measured %s"
                            % (h, cid, got, who, slide))
    m = results.get(MORRIGAN_HANDLER)
    if m and "undecoded" not in m:
        for k, want in MORRIGAN_ORACLE.items():
            if m.get(k) != want:
                problems.append("Morrigan %s = %s, hand decode says %s"
                                % (k, m.get(k), want))
    if problems:
        return False, "; ".join(problems)
    return True, "all %d anchors reproduce, across all three mechanisms" % len(ANCHORS)


def char_map():
    raw = bytes(G.dump_data(ROLL_HANDLERS, ROLL_HANDLERS + 0x80))
    out = {}
    for cid in range(16):
        out.setdefault(struct.unpack_from(">I", raw, cid * 4)[0], []).append(cid)
    return out


NAMES = ["Bulleta", "Demitri", "Gallon", "Victor", "Zabel", "Morrigan",
         "Anakaris", "Felicia", "Bishamon", "Aulbath", "Sasquatch",
         "RandomSelect", "Q-Bee", "Lei-Lei", "Lilith", "Jedah"]


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true",
                    help="exit non-zero unless every anchor reproduces")
    ap.add_argument("--paths", action="store_true",
                    help="per-path constants, for a writeup")
    a = ap.parse_args()

    cmap = char_map()
    results = {h: extract(h, cmap[h]) for h in sorted(cmap)}
    ok, why = gate(results)

    if a.check:
        print("GATE: %s -- %s" % ("PASS" if ok else "FAIL", why))
        return 0 if ok else 1

    print("%d distinct handlers for 16 base slots\n" % len(cmap))
    print("  handler    chars                       n  kind       slide  "
          "roll: 0->%s" % "state")
    for h in sorted(cmap, key=lambda x: -len(cmap[x])):
        r = results[h]
        who = ",".join(NAMES[c] for c in cmap[h] if c != 11)
        if "undecoded" in r:
            print("  0x%06X  %-26s UNDECODED: %s" % (h, who[:26], r["undecoded"]))
            continue
        # Per character when they disagree -- the shared animation handler does,
        # and printing one number for it is how "Zabel's 20" would become the
        # group's answer.
        if r["slide"] is not None:
            sl = str(r["slide"])
        else:
            sl = " ".join("%s:%s" % (NAMES[c], r["slides"].get(c) or "?")
                          for c in cmap[h] if c < 16 and c != 11)
        print("  0x%06X  %-26s %d  %-13s %-5s 0->%d, slides in %d%s"
              % (h, who[:26], r["n_phases"], r["kind"], sl,
                 r["roll_next_state"], r["slide_state"],
                 ("  hop v=%+.3f a=%+.4f" % (r["y_vel"] / 65536.0,
                                             r["y_acc"] / 65536.0))
                 if r["kind"] == "physics" and r["y_vel"] else ""))

    if a.paths:
        print()
        for h in sorted(cmap):
            r = results[h]
            if "undecoded" in r:
                continue
            print("0x%06X %s" % (h, ",".join(NAMES[c] for c in cmap[h])))
            for anim, st in sorted(r["paths"].items()):
                s = st["stores"]
                print("    anim 0x%02X  next=%s  xv=%s yv=%s ya=%s"
                      % (anim,
                         st["landed_set"] if st["landed_set"] is not None
                         else "+%s" % st["landed_delta"],
                         s.get(OFF_X_VEL), s.get(OFF_Y_VEL), s.get(OFF_Y_ACC)))

    print("\nGATE: %s -- %s" % ("PASS" if ok else "FAIL", why))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
