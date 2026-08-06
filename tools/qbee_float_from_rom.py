#!/usr/bin/env python3
"""Decode Q-Bee's Float (the apex hover) from ROM, and audit the Lua copy.

Same shape as tools/frameskip_from_rom.py and tools/wakeup_tables_from_rom.py:
read the authoritative constants out of the program image, compare them
against the committed Lua module, and report what disagrees. Reads through
tools/ghidra_rom.py, so there are no hardcoded Ghidra paths.

WHAT FLOAT IS, IN FOUR ADDRESSES

    0x027446  Hover-Jump      the ENTRY PREDICATE.  Q-Bee only (CHAR_ID==0x0C),
                              true on the single tick the jump crosses its apex,
                              and only while UP is held.
    0x027466  (unnamed)       the ENTRY ACTION.  Writes LANDED_STATE (+0x007)
                              = 0x10, picks a variant from the sign of
                              X_VELOCITY against FACING, and arms +0x026 from
                              the 3-byte duration table at 0x027498.
    0x022DDA  case_8          the STATE.  Counts +0x026 down, adds X_VELOCITY
                              to X_POS, and adds a table entry to Y_POS. It does
                              NOT call Physics_IntegrateAndGroundTest, which is
                              what suspends gravity.
    0x022E42  (32 longwords)  the Y-OFFSET table, indexed by +0x026 & 0x1F.
                              A symmetric triangle wave, +/- 0.5 px, summing to
                              exactly zero over its full 32-tick period.

WHY THE READS ARE view="code"
    Every table here is reached PC-relative -- `move.b 0x27498(pc,d0.w)` and
    `move.l 0x22e42(pc,d0.w)` -- so it decrypts along with the instruction
    that fetches it. The control that settles this is in this file: the
    LANDED_STATE jump table at 0x022A24 is read the same way, and only the
    opcode view reproduces Ghidra's own case_0..case_4 labels from it. The
    data view yields plausible garbage (0x02658D, 0x02ED32, ...), which is
    exactly the failure this project documents at docs/dasm/WORKFLOW.md 0b.

USAGE
    tools/qbee_float_from_rom.py            # decode and audit the Lua module
    tools/qbee_float_from_rom.py --check    # audit only; exit 1 on any mismatch
    tools/qbee_float_from_rom.py --verbose  # also dump all 32 bob entries

EXPECTATION, so a wrong result is recognisable as one
    Durations 24 / 32 / 16 ticks for neutral / forward / back; bob amplitude
    +/-32768 summing to 0 over 32; air-option masks 0x28102810 (Zabel,
    Hyper-Zabel, Lei-Lei + their three EX aliases) and 0x90009000 (Q-Bee,
    Jedah + two EX aliases); every opcode signature OK; "audit: N checks, 0
    disagreements".
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from ghidra_rom import dump, GhidraNotFound  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
LUA = REPO / "scripts" / "state" / "qbee-float.lua"

# ---------------------------------------------------------------------------
# Addresses, each with the opcode bytes that must be there. The signature is
# the point: a table address that has drifted returns plausible numbers, so
# every read below is anchored to the instruction that performs it.
# ---------------------------------------------------------------------------
HOVER_JUMP = 0x027446
ENTRY_ACTION = 0x027466
DURATION_TABLE = 0x027498
FLOAT_CASE = 0x022DDA
BOB_TABLE = 0x022E42
JUMP_TABLE = 0x022A24          # LANDED_STATE dispatch, used as the view control
AIRDASH_MASK_A = 0x022AF2      # move.l #imm,d1  -- dash-input air dash
AIRDASH_MASK_B = 0x022B0A      # move.l #imm,d1  -- flag-gated air dash

SIGNATURES = {
    # cmpi.b #0x0C,0x382(a6) / bne / move.l 0x44(a6),d0 / bpl
    HOVER_JUMP: ("0c2e000c03826614202e00446a0e", "Hover-Jump entry predicate"),
    # sub.l 0x4c(a6),d0 / bmi / btst.b #3,0x123(a6) / rts
    HOVER_JUMP + 0x0E: ("90ae004c6b08082e000301234e75", "apex + UP-held test"),
    # move.b #0x10,0x7(a6) / moveq #0,d0 / tst.w 0x40(a6)
    ENTRY_ACTION: ("1d7c0010000770004a6e0040", "LANDED_STATE := 0x10"),
    # move.b 0x27498(pc,d0.w),0x26(a6) / moveq #0x1C,d0
    ENTRY_ACTION + 0x26: ("1d7b000a0026701c", "arm +0x026 from duration table"),
    # subq.b #1,0x26(a6) / beq
    FLOAT_CASE: ("532e00266756", "float timer countdown"),
    # move.l 0x40(a6),d0 / add.l d0,0x10(a6) / move.b 0x26(a6),d0 / andi.w #0x1F,d0
    FLOAT_CASE + 0x3E: ("202e0040d1ae0010102e00260240001f",
                        "X drift + bob index"),
    # lsl.w #2,d0 / move.l 0x22e42(pc,d0.w),d1 / add.l d1,0x14(a6)
    FLOAT_CASE + 0x4E: ("e548223b0016d3ae0014", "bob applied to Y_POS"),
    # move.b #2,0x7(a6) / moveq #0x1D,d0
    FLOAT_CASE + 0x5C: ("1d7c00020007701d", "float exit -> airborne"),
    AIRDASH_MASK_A: ("223c28102810", "air-dash char mask A"),
    AIRDASH_MASK_B: ("223c90009000", "air-dash char mask B"),
}

# Ghidra's own labels for the first five LANDED_STATE cases. Used as the
# view control -- see the module docstring.
JUMP_TABLE_CONTROL = [0x022A38, 0x022A6C, 0x022B68, 0x022C02, 0x022CCA]

VARIANTS = ["neutral", "forward", "back"]

# Character ids, for rendering the masks. Kept here only to NAME what the ROM
# says; the ids themselves come out of the ROM bit positions, not this list.
# The roster order is the walk-speed table's (0x0BD87A, 8 bytes per slot,
# annotated per character in fbneo-rr/annotations), which is the same 32-slot
# indexing btst.l uses.
ROSTER = {
    0x00: "Bulleta", 0x01: "Demitri", 0x02: "Gallon", 0x03: "Victor",
    0x04: "Zabel", 0x05: "Morrigan", 0x06: "Anakaris", 0x07: "Felicia",
    0x08: "Bishamon", 0x09: "Aulbath", 0x0A: "Sasquatch", 0x0B: "Hyper-Zabel",
    0x0C: "Q-Bee", 0x0D: "Lei-Lei", 0x0E: "Lilith", 0x0F: "Jedah",
    0x12: "Shadow Gallon", 0x18: "Oboro",
}


def _u32(b: list[int], i: int) -> int:
    v = (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]
    return v - (1 << 32) if v & 0x80000000 else v


def _u16(b: list[int], i: int) -> int:
    return (b[i] << 8) | b[i + 1]


def read_rom(refresh: bool = False) -> dict:
    """Every constant Float is made of, anchored to its opcode signature."""
    out: dict = {"signature_failures": []}

    for addr, (hexbytes, what) in sorted(SIGNATURES.items()):
        want = bytes.fromhex(hexbytes)
        got = bytes(dump(addr, addr + len(want), refresh=refresh, view="code"))
        if got != want:
            out["signature_failures"].append(
                f"0x{addr:06X} ({what}): expected {want.hex()}, found {got.hex()}")

    # The view control. Only the opcode view reproduces Ghidra's case labels.
    jt = dump(JUMP_TABLE, JUMP_TABLE + 2 * len(JUMP_TABLE_CONTROL),
              refresh=refresh, view="code")
    out["jump_table"] = [JUMP_TABLE + _u16(jt, 2 * i)
                         for i in range(len(JUMP_TABLE_CONTROL))]
    out["view_control_ok"] = out["jump_table"] == JUMP_TABLE_CONTROL

    # LANDED_STATE 0x10 -> index 8 -> the float state handler.
    jt8 = dump(JUMP_TABLE + 16, JUMP_TABLE + 18, refresh=refresh, view="code")
    out["float_case_addr"] = JUMP_TABLE + _u16(jt8, 0)

    out["durations"] = dump(DURATION_TABLE, DURATION_TABLE + 3,
                            refresh=refresh, view="code")

    bob = dump(BOB_TABLE, BOB_TABLE + 128, refresh=refresh, view="code")
    out["bob"] = [_u32(bob, 4 * i) for i in range(32)]

    for key, addr in (("mask_dash_input", AIRDASH_MASK_A),
                      ("mask_flag_gated", AIRDASH_MASK_B)):
        b = dump(addr + 2, addr + 6, refresh=refresh, view="code")
        out[key] = _u32(b, 0) & 0xFFFFFFFF

    return out


def mask_chars(mask: int) -> list[int]:
    """btst.l takes its bit number mod 32, so a mask is a 32-slot roster."""
    return [i for i in range(32) if mask >> i & 1]


def net_rise(bob: list[int], duration: int) -> int:
    """Total Y added over a float of `duration` ticks.

    The handler decrements +0x026 FIRST and exits the tick it reaches zero, so
    the indices actually used are duration-1 down to 1 -- never 0, and never
    the initial value.
    """
    return sum(bob[t & 0x1F] for t in range(duration - 1, 0, -1))


def apex_tick(y_vel0: int, y_acc: int) -> int | None:
    """The tick Hover-Jump fires, from a jump's starting kinematics.

    Physics_IntegrateAndGroundTest does Y_VEL += Y_ACC before the predicate
    runs, so after n ticks Y_VEL = y_vel0 + n*y_acc. Hover-Jump wants
    Y_VEL < 0 (bpl skips on zero too) and Y_VEL - Y_ACC >= 0 (bmi skips only
    on strictly negative) -- the single tick velocity crosses zero.
    """
    if y_acc >= 0:
        return None
    for n in range(1, 4096):
        v = y_vel0 + n * y_acc
        if v < 0 and (v - y_acc) >= 0:
            return n
    return None


# ---------------------------------------------------------------------------
# Auditing the Lua module
# ---------------------------------------------------------------------------
def _lua_numbers(src: str, key: str) -> list[int] | None:
    m = re.search(re.escape(key) + r"\s*=\s*\{(.*?)\}", src, re.S)
    if not m:
        return None
    return [int(x, 0) for x in re.findall(r"-?(?:0x[0-9A-Fa-f]+|\d+)", m.group(1))]


def _lua_scalar(src: str, key: str) -> int | None:
    m = re.search(re.escape(key) + r"\s*=\s*(-?(?:0x[0-9A-Fa-f]+|\d+))", src)
    return int(m.group(1), 0) if m else None


def audit(rom: dict) -> list[str]:
    if not LUA.exists():
        return [f"{LUA} does not exist -- nothing to audit"]
    src = LUA.read_text()
    bad: list[str] = []

    def cmp_scalar(key, want):
        got = _lua_scalar(src, key)
        if got != want:
            bad.append(f"{key}: Lua {got!r} != ROM {want!r}")

    cmp_scalar("QBeeFloat.CHAR_ID", 0x0C)
    cmp_scalar("QBeeFloat.LANDED_STATE_FLOAT", 0x10)
    cmp_scalar("QBeeFloat.LANDED_STATE_AIRBORNE", 0x02)
    cmp_scalar("QBeeFloat.UP_BIT_MASK", 0x0008)
    cmp_scalar("QBeeFloat.ANIM_FLOAT", 0x1C)
    cmp_scalar("QBeeFloat.ANIM_FLOAT_EXIT", 0x1D)
    cmp_scalar("QBeeFloat.AIR_DASH_MASK_DASH_INPUT", rom["mask_dash_input"])
    cmp_scalar("QBeeFloat.AIR_DASH_MASK_FLAG_GATED", rom["mask_flag_gated"])

    dur = _lua_numbers(src, "QBeeFloat.DURATION_TICKS")
    # The Lua table is keyed [0]=..,[1]=..,[2]=.., so the regex yields
    # key,value pairs; take every second number.
    if dur is None:
        bad.append("QBeeFloat.DURATION_TICKS not found in the Lua module")
    else:
        got = dur[1::2] if len(dur) == 6 else dur
        if got != rom["durations"]:
            bad.append(f"DURATION_TICKS: Lua {got} != ROM {rom['durations']}")

    bob = _lua_numbers(src, "QBeeFloat.BOB")
    if bob is None:
        bad.append("QBeeFloat.BOB not found in the Lua module")
    elif bob != rom["bob"]:
        bad.append(f"BOB: Lua has {len(bob)} entries, ROM {len(rom['bob'])}; "
                   f"first disagreement at index "
                   f"{next((i for i, (a, b) in enumerate(zip(bob, rom['bob'])) if a != b), 'n/a')}")
    return bad


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true",
                    help="audit only; exit 1 on any disagreement")
    ap.add_argument("--verbose", action="store_true", help="dump all 32 bob entries")
    ap.add_argument("--refresh", action="store_true", help="ignore the dump cache")
    a = ap.parse_args()

    try:
        rom = read_rom(refresh=a.refresh)
    except GhidraNotFound as e:
        print(f"cannot read the ROM: {e}", file=sys.stderr)
        return 2

    problems = list(rom["signature_failures"])
    if not rom["view_control_ok"]:
        problems.append(
            "VIEW CONTROL FAILED: the LANDED_STATE table at 0x022A24 read "
            f"{[hex(x) for x in rom['jump_table']]}, expected Ghidra's own "
            f"case_0..case_4 at {[hex(x) for x in JUMP_TABLE_CONTROL]}. "
            "Every table below is read the same way, so none of them can be "
            "trusted until this passes.")
    if rom["float_case_addr"] != FLOAT_CASE:
        problems.append(
            f"LANDED_STATE 0x10 dispatches to 0x{rom['float_case_addr']:06X}, "
            f"not the expected float handler 0x{FLOAT_CASE:06X}")

    if not a.check:
        print("Q-Bee Float, from ROM")
        print(f"  entry predicate   0x{HOVER_JUMP:06X}  Hover-Jump "
              f"(CHAR_ID == 0x0C, apex tick, UP held)")
        print(f"  entry action      0x{ENTRY_ACTION:06X}  LANDED_STATE := 0x10")
        print(f"  state handler     0x{rom['float_case_addr']:06X}  "
              f"(LANDED_STATE 0x10 -> jump-table index 8)")
        print(f"  view control      {'OK' if rom['view_control_ok'] else 'FAILED'}"
              f"  (0x022A24 reproduces case_0..case_4)")
        print()
        print("  duration table 0x027498, indexed by variant:")
        for i, n in enumerate(rom["durations"]):
            rise = net_rise(rom["bob"], n)
            print(f"    {i} {VARIANTS[i]:<8} {n:3d} ticks   "
                  f"net Y {rise:+8d} ({rise / 65536.0:+.4f} px)")
        print()
        amp = max(rom["bob"])
        print(f"  bob table 0x022E42: 32 longwords, amplitude +/-{amp} "
              f"({amp / 65536.0:.2f} px), sum {sum(rom['bob'])}")
        if a.verbose:
            for i, v in enumerate(rom["bob"]):
                print(f"    [{i:2d}] {v:+7d}  {v / 65536.0:+.4f} px")
        print()
        print("  per-character air-dash masks in the same ladder "
              "(btst.l on CHAR_ID):")
        for key, where, what in (
                ("mask_dash_input", AIRDASH_MASK_A, "dash input in the air"),
                ("mask_flag_gated", AIRDASH_MASK_B, "+0x113 flag")):
            ids = mask_chars(rom[key])
            named = ", ".join(
                f"0x{i:02X} {ROSTER.get(i, 'EX/unused alias of 0x%02X' % (i - 16))}"
                for i in ids)
            print(f"    0x{where:06X}  0x{rom[key]:08X}  via {what}")
            print(f"                {named}")

    bad = audit(rom)
    problems += bad
    n_checks = len(SIGNATURES) + 3 + len(rom["durations"]) + len(rom["bob"]) + 2
    print()
    print(f"audit: {n_checks} checks, {len(problems)} disagreements")
    for p in problems:
        print(f"  FAIL {p}")
    return 1 if problems else 0


if __name__ == "__main__":
    raise SystemExit(main())
