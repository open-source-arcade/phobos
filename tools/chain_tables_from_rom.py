#!/usr/bin/env python3
"""Extract VSAV's chain-combo and renda decision data from the program ROM.

    tools/chain_tables_from_rom.py             # write scripts/state/chain-rom.lua
    tools/chain_tables_from_rom.py --check     # verify the committed copy
    tools/chain_tables_from_rom.py --cancel-timers   # print 0xBE89A/0xBEC5A rows

WHAT THIS READS, AND WHY IT IS A GENERATOR

    The "magic series" is not prose and it is not a per-character property. It
    is six 16-bit button masks living inside one routine at 0x028F36, selected
    by a three-entry jump table at 0x028F44 and by NORMAL_GROUP_IS_KICK. Six
    numbers decide what every character in the game may chain into. Copying
    them into Lua by hand would make them a claim; reading them here with a
    --check mode makes them auditable.

    The same routine also holds the renda decision (0x028FB0, Renda_Check) --
    a different branch reaching a different flag. The two are extracted
    together precisely BECAUSE they are constantly conflated: this file is the
    machine-checked statement that they are separate code paths.
    See docs/chain-and-renda-decoded.md.

THE VIEW QUESTION, WHICH IS NOT A JUDGEMENT CALL

    All of this is INSTRUCTIONS, so it is read from the CODE (decrypted) view.
    CPS2 decrypts instruction fetches only; a data-view read of 0x028Exx
    returns different bytes that still disassemble into something plausible.
    The cancel-timer tables at 0x0BE89A / 0x0BEC5A are DATA reached by
    `move.b (a0,d0.w)` off an absolute address, so those use the data view.
    --cancel-timers is REPORT-ONLY and commits nothing: the table's index
    domain is still [OPEN] (see below).

HOW THE AUDIT WORKS

    Every fixed byte of every instruction is asserted against a literal
    signature before any immediate is believed. If Capcom's bytes are not
    where this file says they are, it raises instead of emitting a table --
    because a generator that silently re-derives the wrong constants is worse
    than no generator. Only the immediates are parsed.

SOURCES
    0x028E42  the attack-input routine (78 callers, every character)
    0x028E5E  bsr Renda_Check -- taken FIRST, before the chain path
    0x028E9E  the chain priority ladder (5 x 10 bytes)
    0x028ED0  st.b CHAIN_FLAG  (+0x119)   <- chain's tail
    0x028F36  the successor-mask switch on INCOMING_MOVE_STRENGTH
    0x028F78  the "exactly one button" test
    0x028FB0  Renda_Check
    0x028FF0  st.b RENDA_FLAG  (+0x11A)   <- renda's tail
"""

import argparse
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ghidra_rom as G  # noqa: E402

OUT = Path(__file__).resolve().parent.parent / "scripts" / "state" / "chain-rom.lua"

# --- addresses, from the disassembly -----------------------------------------
ROUTINE_START = 0x028E42  # MatchIntro_GateOnCleanFinish / attack-input entry
ROUTINE_END = 0x029000

RENDA_CALL = 0x028E5E  # bsr.w Renda_Check
CHAIN_LADDER = 0x028E9E  # the 5-step priority ladder
CHAIN_FLAG_SET = 0x028ED0  # st.b 0x119(a6)
MASK_SWITCH = 0x028F36  # the successor-mask routine
MASK_JUMPTAB = 0x028F44  # 3 word offsets, self-relative
ONE_BUTTON = 0x028F78  # the "exactly one button" popcount
RENDA_CHECK = 0x028FB0
RENDA_FLAG_SET = 0x028FF0  # st.b 0x11A(a6)

# Report-only; see --cancel-timers.
CHAIN_CANCEL_TIMERS = 0x0BE89A
EX_CANCEL_TIMERS = 0x0BEC5A
CANCEL_TIMER_STRIDE = 30  # charid*32 - charid*2, at 0x027E92-0x027E96
CANCEL_TIMER_SPAN = 0x0BF01A - CHAIN_CANCEL_TIMERS

BUTTON_BITS = {8: "LP", 9: "MP", 10: "HP", 12: "LK", 13: "MK", 14: "HK"}


class SignatureError(RuntimeError):
    pass


def _need(blob, base, addr, sig, what):
    """Assert the literal bytes of an instruction's fixed part."""
    off = addr - base
    got = blob[off:off + len(sig)]
    if got != sig:
        raise SignatureError(
            "%s: expected %s at 0x%06X, ROM has %s"
            % (what, sig.hex(), addr, got.hex()))


def _w(blob, base, addr):
    off = addr - base
    return struct.unpack(">H", blob[off:off + 2])[0]


def _b(blob, base, addr):
    return blob[addr - base]


def read_code(start, end):
    return bytes(G.dump(start, end, view="code"))


def read_data(start, end):
    return bytes(G.dump_data(start, end))


# --- the three pieces ---------------------------------------------------------

def parse_successor_masks(blob, base):
    """The magic series, as six 16-bit masks.

    0x028F36  moveq #0,d2 / move.b INCOMING_MOVE_STRENGTH,d2
              move.w 0x028F44(pc,d2.w),d2 / jmp 0x028F44(pc,d2.w)

    d2 is 0/2/4, so the jump table has exactly three entries. Each case sets a
    base mask, then tests NORMAL_GROUP_IS_KICK (+0x101) and, when the current
    move is a PUNCH, folds in one more button.
    """
    _need(blob, base, MASK_SWITCH,
          bytes.fromhex("7400142e0102343b20064efb2002"),
          "successor-mask switch preamble")

    out = {}
    for i, strength in enumerate((0, 2, 4)):
        off = _w(blob, base, MASK_JUMPTAB + i * 2)
        case = MASK_JUMPTAB + off
        if not (MASK_SWITCH < case < ONE_BUTTON):
            raise SignatureError("case %d target 0x%06X out of range" % (i, case))

        op = _w(blob, base, case)
        if op == 0x323C:            # move.w #imm,d1
            base_mask = _w(blob, base, case + 2)
            p = case + 4
        elif op == 0x7200:          # moveq #0,d1
            base_mask = 0
            p = case + 2
        else:
            raise SignatureError("case %d: unknown base-mask opcode %04X" % (i, op))

        # tst.b 0x101(a6) ; bne.b <rts>
        _need(blob, base, p, bytes.fromhex("4a2e0101"),
              "case %d NORMAL_GROUP_IS_KICK test" % i)
        if _b(blob, base, p + 4) != 0x66:
            raise SignatureError("case %d: expected bne.b after the kick test" % i)
        p += 6

        op = _w(blob, base, p)
        if op == 0x0041:            # ori.w #imm,d1
            punch_mask = base_mask | _w(blob, base, p + 2)
        elif op == 0x323C:          # move.w #imm,d1
            punch_mask = _w(blob, base, p + 2)
        else:
            raise SignatureError("case %d: unknown punch-mask opcode %04X" % (i, op))
        if _w(blob, base, p + 4) != 0x4E75:
            raise SignatureError("case %d: expected rts after the punch mask" % i)

        # The kick path SKIPS the fold, so the base mask is the kick mask.
        out[strength] = {"punch": punch_mask, "kick": base_mask}
    return out


def parse_priority_ladder(blob, base):
    """Five 10-byte steps: moveq d2 / moveq d3 / btst #bit,d0 / branch.

    d2 is the strength of the move being started (0/2/4), d3 the punch/kick
    group (0 punch, 2 kick) -- the same encoding INCOMING_MOVE_STRENGTH and
    NORMAL_GROUP_IS_KICK use. The ladder never tests bit 8 (LP): LP is the
    bottom of the series and can only ever start one.
    """
    steps = []
    for i in range(5):
        a = CHAIN_LADDER + i * 10
        if _b(blob, base, a) != 0x74 or _b(blob, base, a + 2) != 0x76:
            raise SignatureError("ladder step %d: expected moveq d2/moveq d3" % i)
        d2 = _b(blob, base, a + 1)
        d3 = _b(blob, base, a + 3)
        _need(blob, base, a + 4, bytes.fromhex("080000"),
              "ladder step %d btst" % i)
        bit = _b(blob, base, a + 7)
        if bit not in BUTTON_BITS:
            raise SignatureError("ladder step %d: bit %d is not a button" % (i, bit))
        steps.append({"bit": bit, "strength": d2, "group": d3})
    _need(blob, base, CHAIN_FLAG_SET, bytes.fromhex("50ee0119"),
          "st.b CHAIN_FLAG after the ladder")
    return steps


def parse_one_button(blob, base):
    """0x028F78: count set button bits in d0, then cmpi.w #1 -- Z iff exactly one.

    This is the ROM's version of the published rule "pressing multiple buttons
    during the chain cancel window will cause the chain to drop".
    """
    bits = []
    p = ONE_BUTTON
    _need(blob, base, p, bytes.fromhex("7200"), "one-button: moveq #0,d1")
    p += 2
    for _ in range(6):
        _need(blob, base, p, bytes.fromhex("080000"), "one-button btst")
        bits.append(_b(blob, base, p + 3))
        _need(blob, base, p + 4, bytes.fromhex("67025241"),
              "one-button beq/addq")
        p += 8
    if _w(blob, base, p) != 0x0C41:
        raise SignatureError("one-button: expected cmpi.w after the popcount")
    limit = _w(blob, base, p + 2)
    if sorted(bits) != sorted(BUTTON_BITS):
        raise SignatureError("one-button: bit list %r is not the six buttons" % bits)
    return {"bits": bits, "limit": limit}


def parse_renda(blob, base):
    """Renda_Check, 0x028FB0.

    The whole mechanic is five gates and one bit test. The bit tested is
    derived from the move ALREADY RUNNING -- strength>>1 + 8, +4 when the move
    is a kick -- i.e. exactly the button that produced it. That arithmetic IS
    the definition of renda: the same button, pressed again.
    """
    _need(blob, base, RENDA_CHECK,
          bytes.fromhex("4a2e003866000036"), "renda: AIR_STATE gate")
    _need(blob, base, RENDA_CHECK + 8,
          bytes.fromhex("102e0111b02e01106600002a"), "renda: +0x111 vs +0x110 gate")
    _need(blob, base, RENDA_CHECK + 20,
          bytes.fromhex("102e002108000000671e"), "renda: ANIM_NEW_FLAG bit gate")
    anim_bit = _b(blob, base, RENDA_CHECK + 27)
    _need(blob, base, RENDA_CHECK + 30,
          bytes.fromhex("302e0126"), "renda: INPUT_PRESSED read")
    if _w(blob, base, RENDA_CHECK + 34) != 0x0240:
        raise SignatureError("renda: expected andi.w on the pressed word")
    button_mask = _w(blob, base, RENDA_CHECK + 36)

    _need(blob, base, RENDA_CHECK + 40,
          bytes.fromhex("122e0102"), "renda: INCOMING_MOVE_STRENGTH read")
    if _w(blob, base, RENDA_CHECK + 44) != 0xE249:
        raise SignatureError("renda: expected lsr.w #1,d1")
    shift = 1
    if _b(blob, base, RENDA_CHECK + 46) != 0x50 or _b(blob, base, RENDA_CHECK + 47) != 0x41:
        raise SignatureError("renda: expected addq.w #8,d1")
    punch_base = 8
    _need(blob, base, RENDA_CHECK + 48,
          bytes.fromhex("4a2e01016702"), "renda: NORMAL_GROUP_IS_KICK test")
    if _b(blob, base, RENDA_CHECK + 54) != 0x58 or _b(blob, base, RENDA_CHECK + 55) != 0x41:
        raise SignatureError("renda: expected addq.w #4,d1")
    kick_offset = 4
    _need(blob, base, RENDA_CHECK + 56,
          bytes.fromhex("03006604"), "renda: btst d1,d0")
    _need(blob, base, RENDA_FLAG_SET, bytes.fromhex("50ee011a"),
          "st.b RENDA_FLAG at the renda tail")
    # The tail returns the CURRENT move's own strength/group unchanged.
    _need(blob, base, RENDA_FLAG_SET + 4,
          bytes.fromhex("142e0102162e0101"), "renda tail: reload strength/group")

    return {
        "anim_flag_bit": anim_bit,
        "button_mask": button_mask,
        "strength_shift": shift,
        "punch_base_bit": punch_base,
        "kick_bit_offset": kick_offset,
    }


def build():
    base = ROUTINE_START
    blob = read_code(ROUTINE_START, ROUTINE_END)
    # The renda call has to come BEFORE the chain path or the whole model is
    # backwards; assert the branch rather than trusting the reading.
    _need(blob, base, RENDA_CALL, bytes.fromhex("61000150"),
          "bsr Renda_Check precedes the chain path")
    _need(blob, base, RENDA_CALL + 4, bytes.fromhex("66000070"),
          "renda-true skips the chain path")
    _need(blob, base, RENDA_CALL + 8, bytes.fromhex("4a2e0039"),
          "chain path gates on +0x39 (renda does not)")
    _need(blob, base, RENDA_CALL + 16, bytes.fromhex("4a2e01b2"),
          "chain path gates on +0x1B2 (renda does not)")
    return {
        "successor": parse_successor_masks(blob, base),
        "ladder": parse_priority_ladder(blob, base),
        "one_button": parse_one_button(blob, base),
        "renda": parse_renda(blob, base),
    }


# --- emit ---------------------------------------------------------------------

def render(d):
    L = []
    A = L.append
    A("-- GENERATED by tools/chain_tables_from_rom.py -- do not edit by hand.")
    A("-- Re-generate after any ROM change; audit with --check.")
    A("--")
    A("-- The CHAIN COMBO and RENDA decision data, read out of the program ROM.")
    A("-- Both live in one routine (0x028E42) and reach two different flags:")
    A("--   chain -> st.b CHAIN_FLAG (+0x119) at 0x028ED0")
    A("--   renda -> st.b RENDA_FLAG (+0x11A) at 0x028FF0")
    A("-- They are NOT the same mechanic. See docs/chain-and-renda-decoded.md.")
    A("")
    A("local ChainRom = {}")
    A("")
    A("-- Button bit numbers inside the facing-normalised input word. Same layout")
    A("-- memory-map.lua documents for Player.INPUT_HELD.")
    A("ChainRom.BUTTON_BITS = {")
    for bit in sorted(BUTTON_BITS):
        A("  %s = %d," % (BUTTON_BITS[bit], bit))
    A("}")
    A("")
    A("-- Every button bit, as one mask. `andi.w #0x%04X,d0` at 0x028E84 and"
      % d["renda"]["button_mask"])
    A("-- 0x028FD2 -- the two mechanics agree on what counts as a button press.")
    A("ChainRom.BUTTON_MASK = 0x%04X" % d["renda"]["button_mask"])
    A("")
    A("-- THE MAGIC SERIES, and it is six numbers. [ROM]")
    A("--")
    A("-- Keyed by the strength of the move ALREADY RUNNING (0 light, 2 medium,")
    A("-- 4 heavy = Player.INCOMING_MOVE_STRENGTH) and by whether that move was a")
    A("-- punch or a kick (Player.NORMAL_GROUP_IS_KICK). The value is a mask of")
    A("-- the buttons that move may chain INTO.")
    A("--")
    A("-- No CHAR_ID is read anywhere in this routine: the series is GLOBAL.")
    A("-- Read as an order it is LP < LK < MP < MK < HP < HK, and no mask ever")
    A("-- contains LP -- LP can start a chain and never end one.")
    A("ChainRom.CHAIN_SUCCESSOR_MASK = {")
    for strength in (0, 2, 4):
        v = d["successor"][strength]
        A("  [%d] = { punch = 0x%04X, kick = 0x%04X }," % (strength, v["punch"], v["kick"]))
    A("}")
    A("")
    A("-- The ladder at 0x028E9E decodes the surviving bit into the move to start.")
    A("-- `strength` and `group` are written straight to INCOMING_MOVE_STRENGTH")
    A("-- (+0x102) and NORMAL_GROUP_IS_KICK (+0x101) at 0x028ED4/0x028ED8.")
    A("ChainRom.CHAIN_PRIORITY = {")
    for s in d["ladder"]:
        A("  { bit = %2d, strength = %d, group = %d }, -- %s"
          % (s["bit"], s["strength"], s["group"], BUTTON_BITS[s["bit"]]))
    A("}")
    A("")
    A("-- 0x028F78: the chain drops unless EXACTLY this many buttons are set.")
    A("-- This is the ROM behind the published rule that pressing two buttons")
    A("-- during the chain window loses the chain.")
    A("ChainRom.CHAIN_BUTTON_COUNT = %d" % d["one_button"]["limit"])
    A("ChainRom.CHAIN_COUNTED_BITS = { %s }"
      % ", ".join(str(b) for b in d["one_button"]["bits"]))
    A("")
    A("-- RENDA. A different branch, taken first, reaching a different flag.")
    A("--")
    A("-- The button it looks for is computed FROM THE MOVE ALREADY RUNNING:")
    A("--   bit = (INCOMING_MOVE_STRENGTH >> %d) + %d, plus %d when the move is a kick"
      % (d["renda"]["strength_shift"], d["renda"]["punch_base_bit"],
         d["renda"]["kick_bit_offset"]))
    A("-- so LP looks for LP, MK for MK. That arithmetic is the whole mechanic:")
    A("-- renda re-cancels a move into ITSELF; it never changes button.")
    A("--")
    A("-- ANIM_FLAG_BIT is tested in Player.ANIM_NEW_FLAG (+0x21), which is")
    A("-- refreshed from the animation frame record every time the cursor")
    A("-- advances (0x027EEC). So the renda window is per-move AND per-frame,")
    A("-- carried in animation data -- not a timer and not a table.")
    A("ChainRom.RENDA = {")
    A("  ANIM_FLAG_BIT   = %d," % d["renda"]["anim_flag_bit"])
    A("  STRENGTH_SHIFT  = %d," % d["renda"]["strength_shift"])
    A("  PUNCH_BASE_BIT  = %d," % d["renda"]["punch_base_bit"])
    A("  KICK_BIT_OFFSET = %d," % d["renda"]["kick_bit_offset"])
    A("}")
    A("")
    A("return ChainRom")
    return "\n".join(L) + "\n"


def report_cancel_timers():
    """Report-only. The row layout is confirmed; the index domain is NOT."""
    blob = read_data(CHAIN_CANCEL_TIMERS, CHAIN_CANCEL_TIMERS + CANCEL_TIMER_SPAN)
    print("Cancel-timer tables, stride %d (charid*32 - charid*2 at 0x027E92)."
          % CANCEL_TIMER_STRIDE)
    print("0x%06X feeds Player.CANCEL_TIMER (+0x167); its ONLY reader is 0x02915A,"
          % CHAIN_CANCEL_TIMERS)
    print("inside canPlayerDoSpecialMove -- so despite Ghidra's name it is the")
    print("SPECIAL-cancel window, not the chain window. [ROM]")
    print("0x%06X feeds +0x168, read at 0x0292EA (EX cancels). [ROM]" % EX_CANCEL_TIMERS)
    print()
    print("[OPEN] The index is the attack animation id (up to 0xFF) while the")
    print("per-character stride is only %d, so character slices OVERLAP. Do not"
          % CANCEL_TIMER_STRIDE)
    print("publish a per-character row until that is resolved -- see the doc.")
    print()
    for label, tbl in (("CANCEL_TIMERS(+0x167)", CHAIN_CANCEL_TIMERS),
                       ("EX_CANCEL_TIMERS(+0x168)", EX_CANCEL_TIMERS)):
        print("== %s @ 0x%06X" % (label, tbl))
        for c in range(16):
            o = tbl - CHAIN_CANCEL_TIMERS + c * CANCEL_TIMER_STRIDE
            row = blob[o:o + CANCEL_TIMER_STRIDE]
            print("  slot %2d 0x%06X  %s"
                  % (c, tbl + c * CANCEL_TIMER_STRIDE,
                     " ".join("%02X" % x for x in row)))
        print()


def main():
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true",
                    help="verify the committed copy matches the ROM; write nothing")
    ap.add_argument("--cancel-timers", action="store_true",
                    help="print the 0xBE89A/0xBEC5A rows; commits nothing")
    args = ap.parse_args()

    if args.cancel_timers:
        report_cancel_timers()
        return 0

    text = render(build())

    if args.check:
        if not OUT.exists():
            print("chain_tables: %s does not exist -- generate it" % OUT,
                  file=sys.stderr)
            return 1
        have = OUT.read_text()
        if have == text:
            print("OK: %s matches the ROM" % OUT)
            return 0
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
