#!/usr/bin/env python3
"""Extract every character's special-move INPUT RECOGNISER block from ROM.

    tools/attempt_tables_from_rom.py              # the whole cast
    tools/attempt_tables_from_rom.py --char DE    # one character
    tools/attempt_tables_from_rom.py --json out.json
    tools/attempt_tables_from_rom.py --check      # gates, exit 1 on any failure

WHAT THIS DECODES
    Special_Attempt_Handlers (0x0BD57A) is 32 longwords indexed by CHAR_ID*4.
    Each points at a per-character block of INPUT RECOGNISERS -- straight-line
    code, one entry per move, ending in `rts`. The canonical entry is three
    instructions and fourteen bytes:

        lea.l   0xNNN(a6), a4      ; the move's own motion-tracker slot
        jsr     INPUT_<motion>_Check
        bne.w   <handler>          ; matched -> this move comes out

    The recogniser is chosen by MOTION (INPUT_236+P_Check, INPUT_623+P_Check,
    INPUT_360+P_Check ...), the slot is where that move's partial-motion
    progress lives, and the branch target is the move.

WHY IT IS A TOOL AND NOT A TABLE
    Three things a label survey gets wrong, all of which this decodes instead:

    1. THE STRIDE IS NOT FIXED AT 14. A taunt entry has no `lea` (there is no
       motion to track), so it is TEN bytes: Demitri 0x02FFA6, Victor
       0x0344DC, Aulbath 0x044B62. Reading the block as a 14-byte array walks
       straight off the end of every character who has one.

    2. ENTRIES ARE MISSING FROM THE LABEL SURVEY. `grep _Attempt` over the
       annotations returns 161 entries; the ROM has more. Zabel's block has
       two entries whose labels end in `_Check` rather than `_Attempt`
       (ZA_DeathVoltage_Check 0x0368B8, ZA_HellGate_Check 0x0368D4), so a
       survey keyed on the `_Attempt` suffix silently reports Zabel with six
       moves when the block holds eight. Both gaps read as a 0x1C "stride"
       and neither is one.

    3. THE HEAD LABEL IS NOT A DISPATCHER. `<XX>_Handle_Special_Attempt` names
       the BLOCK, and it sits on an ordinary recogniser whose move you can
       only get from its branch target -- Demitri's head entry is Midnight
       Bliss (0x0300C4). Reading the head as a dispatcher loses one move per
       character, and it is disproportionately a SUPER that gets lost, because
       the supers are ordered first in most blocks. The real dispatcher is
       Special_Attempt_Handlers itself.

    Some blocks also open with a GUARD rather than a recogniser -- Bishamon
    (0x04173C) and Oboro (0x0534E8) test the held attack button before the
    first `lea`. Guards are reported, not skipped, so an unexplained
    instruction cannot be mistaken for an absent move.

    4. NOT EVERY BLOCK ENDS IN `rts`. Aulbath's ends `bra.w 0x044B92` at
       0x044B6C and Felicia's ends `bra.w 0x03F3C0` at 0x03F240; the `rts`
       is two instructions further on, inside the code the `bra` skips.
       Running to the first `rts` therefore reads a handler body as if it
       were more recognisers -- it invented a twelfth Aulbath entry whose
       "motion" was canPlayerDoGroundedSpecialMove. An unconditional
       `bra`/`jmp` at top level ends the block and is reported as the
       terminator.

SUPER vs SPECIAL COMES FROM THE HANDLER, NOT THE RECOGNISER
    Only SIX `_Attempt` labels in the whole annotation set carry an `EX`
    prefix, which reads as "most supers have no recogniser entry". They do.
    The EX naming lives on the BRANCH TARGET: 43 `<XX>_EX_*` plus 7
    `<XX>_CommaEX_*` handler labels, against 115 `<XX>_SPCL_*`, and 48 of
    those 50 supers are branched to directly from a recogniser entry. So this
    tool classifies each entry by the label of the move it FIRES, and reports
    the recogniser label separately.

    `EX` is the metered SUPER. `ES` is the two-button version of an ordinary
    special and ALSO costs meter, so meter does not discriminate between them.
    ES is NOT a separate entry: it shares its special's motion, so it shares
    the one recogniser. ES appears in this ROM at the move-data level instead
    -- `SAS_ES-BigTower` (0x0B65A0) sits among Sasquatch's hitbox tables next
    to `SAS_EX-BigFreezer`, which is also why `SAS_*` labels are excluded from
    the EX handler set below: they are box tables, not code.

ADDRESSES ARE HARDWARE addresses throughout, matching vsavj-hw.json. Ghidra's
image is shifted against hardware above 0x15C000; nothing here reads that high.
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

SPECIAL_ATTEMPT_HANDLERS = 0x0BD57A
ANNOTATIONS = "vsavj-hw.json"

# CHAR_ID -> the two/three-letter prefix the annotations use for that
# character's routines. Slots 16..31 mirror 0..15 apart from slot 24, which is
# Oboro (Shadow Bishamon) and has a block of his own -- the same shape as
# Roll_Handlers, where slot 24 is a `jmp` into Bishamon's.
SLOT_NAMES = {
    0x00: "Bulleta", 0x01: "Demitri", 0x02: "Gallon", 0x03: "Victor",
    0x04: "Zabel", 0x05: "Morrigan", 0x06: "Anakaris", 0x07: "Felicia",
    0x08: "Bishamon", 0x09: "Aulbath", 0x0A: "Sasquatch",
    0x0B: "Hyper-Zabel", 0x0C: "Q-Bee", 0x0D: "Lei-Lei", 0x0E: "Lilith",
    0x0F: "Jedah", 0x18: "Oboro",
}

# Gates. Each is an entry decoded by hand from the listing at the stated
# address, chosen to cover every shape the decoder has to handle rather than
# to cover the best-annotated character. Demitri alone would exercise none of
# the three corrections above.
#   (block_start, entry_index) -> (attempt_addr, lea_off, motion, handler)
ANCHORS = {
    # The head entry is a RECOGNISER, and Demitri's is a super.
    (0x02FF44, 0): (0x02FF44, 0x328, "INPUT_263+PP_Check", 0x0300C4),
    # A taunt entry has no `lea`, so it is 10 bytes and the next entry is not
    # 14 further on. Demitri's taunt is the last entry in his block.
    (0x02FF44, 7): (0x02FFA6, None, "INPUT_Taunts_Check", 0x0300E0),
    # Zabel's two `_Check`-suffixed entries -- invisible to a `_Attempt` grep,
    # and both of them supers.
    (0x0368AA, 1): (0x0368B8, 0x310, "INPUT_6324+K_Check", 0x03699E),
    (0x0368AA, 3): (0x0368D4, 0x328, "INPUT_4123+K_Check", 0x036A50),
    # Bishamon opens with a guard, so his first recogniser is not at +0.
    (0x04173C, 0): (0x04175A, 0x330, "INPUT_236+P_Check", 0x041A04),
    # Aulbath's doubled super. The `#1`/`#2` labels are not an artefact: the
    # two entries carry DIFFERENT motions (632+K and 632+P), different
    # tracker slots and different handlers. Hand-read from the listing at
    # 0x044B1C -- an anchor copied out of this tool's own output would gate
    # nothing.
    (0x044AD6, 5): (0x044B1C, 0x320, "INPUT_632+K_Check", 0x044CA4),
    (0x044AD6, 6): (0x044B2A, 0x328, "INPUT_632+P_Check", 0x044CD8),
    # Aulbath's block ends on a `bra`, not an `rts`, and the taunt is its last
    # entry. If the terminator is wrong this gate reads a handler body.
    (0x044AD6, 10): (0x044B62, None, "INPUT_Taunts_Check", 0x044B70),
    # Felicia's block also ends on a `bra`; her last two entries carry
    # `_Check` labels and are invisible to a `_Attempt` grep.
    (0x03F1C6, 7): (0x03F228, 0x338, "INPUT_22+P_Check", 0x03F43E),
    # Hyper-Zabel really does have ONE entry and then `rts`. Decoded, not
    # assumed -- a one-entry block is exactly what a truncated decode looks
    # like, so it is gated rather than trusted.
    (0x0481F0, 0): (0x0481F0, 0x338, "INPUT_623+K_Check", 0x048200),
}

# Blocks whose entry count is fixed by the gates above being right. A decoder
# that terminates one instruction late adds a phantom entry without breaking
# any single-entry anchor, so the length is gated separately.
BLOCK_SIZES = {0x02FF44: 8, 0x044AD6: 11, 0x03F1C6: 9, 0x0481F0: 1,
               0x0368AA: 9, 0x04173C: 10}

# The reconciliation, both directions, hand-audited against the listings.
#
# Recogniser entries whose label does NOT end `_Attempt` -- every one is
# named, just with a different suffix, which is exactly how a `grep _Attempt`
# survey loses them. Two of the six fire SUPERS.
ENTRIES_NOT_SUFFIXED_ATTEMPT = [
    0x02E010,   # BU_TellMeWhyAttempt      -- no underscore before Attempt
    0x0368B8,   # ZA_DeathVoltage_Check    -> ZA_EX_DeathVoltage      (super)
    0x0368D4,   # ZA_HellGate_Check        -> ZA_EX_HellGate          (super)
    0x03F228,   # FE_ToyTouch_Check
    0x03F236,   # FE_Taunt_Check
    0x053514,   # OB_Bricks_Check          -> OB_EX_EnmaIshi-Bricks   (super)
]

# `_Attempt` labels that are NOT recogniser entries -- all three name a block
# whose head is a GUARD rather than a recogniser, which is correct usage.
#
# There were five on 2026-08-06. The other two were misnamed and have been
# corrected in annotations-overlay.json:
#   0x029E7A  INPUT_LP-LP-Towards-LK-HP_Attempt -> ..._Check. A shared MOTION
#             check in the run at 0x029DC2..0x029F42; every one of its ~40
#             siblings is `_Check`. That single character is why a raw
#             `_Attempt` label count reads 161.
#   0x044B6C  Au_JumpOnStingRay_Attempt -> AU_SpecialAttempt_Exit. A bare
#             `bra.w 0x044B92` -- not a recogniser, and no Sting Ray move is
#             reached from it.
ATTEMPT_LABELS_NOT_ENTRIES = [
    0x03B854,   # AN_Handle_Special_Attempt -- block head, guard (tst.b 0x110)
    0x04173C,   # BI_Handle_Special_Attempt -- block head, guard (held button)
    0x0534E8,   # OB_Handle_Special_Attempt -- block head, guard (held button)
]

# WHERE `kind` GETS ITS INDEPENDENT CHECK. scripts/state/char-moves/*.lua is
# this repo's authority on what each character's moves ARE, and it carries two
# things this tool can join on: `isEX = true`, and the ROM handler address in
# the `notes` prose. So each decoded entry's `kind` can be tested against a
# source that was written from the wiki rather than from this disassembly.
#
# Without this the classification is ungated -- verified by perturbation:
# reading `kind` off the RECOGNISER label instead of the handler label (which
# is the mistake this whole tool exists to correct, and would report SIX
# supers in the cast rather than 47) left every other gate green.
#
# It found FOUR disagreements on 2026-08-06 and three have since been
# resolved -- in the direction the ROM pointed, not by relaxing the gate:
#
#   0x04190E BI_EX_OniKubi-HandGrab  char-moves was missing `isEX`; added,
#   0x036A50 ZA_EX_HellGate          both are metered supers per their own
#                                    Ghidra labels and their motions.
#   0x04192A BI_Bricks               the LABEL was missing `_EX_`; renamed to
#                                    BI_EX_EnmaIshi-Bricks in
#                                    annotations-overlay.json, on char-moves'
#                                    isEX plus Oboro's already-EX twin.
#
# One remains, and it is deliberately left open rather than legislated:
CHAR_MOVES = Path(__file__).resolve().parent.parent / "scripts/state/char-moves"
XREF_DISAGREE = {
    # char-moves flags isEX; the label says `_SPCL_`. The MOTION is
    # INPUT_720+K_Check, which exactly one other entry in the cast uses --
    # Victor's 0x034462, labelled VI_EX_720 -- while Sasquatch's own 360+K
    # entry (0x046CC0) goes to SA_SPCL_BigSwing. So 360 = special throw and
    # 720 = super throw, and two independent sources say super against one
    # label. NOT renamed on that alone; see the overlay entry at 0x046E32.
    # [OPEN]
    0x046E32: ("SA_SPCL_BigSledge", "sasquatch.lua 0x0E isEX; motion is 720+K"),
}

# EX/CommaEX handlers no recogniser branches to. Each has a reason; a NEW one
# appearing means a super was lost.
EX_HANDLERS_NOT_REACHED = [
    0x02918A,   # CHAR_CommaEX_Checks -- shared, called not branched to
    0x03BB12,   # AN_EX_P.Decoration-L3-Variant -- reached from inside L3
                #   (0x03BAD6), not from the block. Anakaris' second version
                #   of one super, the same shape as Aulbath's AquaSpread pair
                #   but resolved INSIDE the handler instead of by a second
                #   recogniser.
]


def annotations() -> dict:
    """label lookup keyed by hardware address, as an int -> str map."""
    root = G._find_fbneo_rr()
    if root is None:
        raise SystemExit("could not locate fbneo-rr (annotations live there)")
    path = Path(root) / "annotations" / ANNOTATIONS
    raw = json.loads(path.read_text())
    return {int(k, 16): (v.get("label") or "") for k, v in raw.items()
            if v.get("label")}


def disasm(addr: int, n: int = 160) -> list:
    """The real disassembler. Walking bytes by hand mis-parses; see
    roll_handlers_from_rom.py, which produced a full plausible table off a
    hand-rolled decoder that had drifted out of alignment."""
    tf = Path(tempfile.mktemp(suffix=".json"))
    try:
        subprocess.run([sys.executable, str(TOOLS / "m68k_english.py"),
                        hex(addr), "--max-insns", str(n), "--json", str(tf)],
                       capture_output=True)
        return json.loads(tf.read_text()).get("function", {}).get(
            "instructions", [])
    except Exception:
        return []
    finally:
        tf.unlink(missing_ok=True)


LEA_RE = re.compile(r"^lea\.l 0x([0-9a-f]+)\(a6\), a4$")
JSR_RE = re.compile(r"^jsr 0x([0-9a-f]+)\.l$")
BNE_RE = re.compile(r"^bne\.[bwl] 0x([0-9a-f]+)$")
TERM_RE = re.compile(r"^(bra\.[bwl]|jmp) ")


def block_starts() -> dict:
    """CHAR_ID -> block address, read from Special_Attempt_Handlers itself.

    Read as DATA. CPS2 decrypts instruction fetches only, so a pointer table
    below 0x100000 comes out of the raw image, not the decrypted one.
    """
    raw = bytes(G.dump_data(SPECIAL_ATTEMPT_HANDLERS,
                            SPECIAL_ATTEMPT_HANDLERS + 0x80))
    return {i: struct.unpack_from(">I", raw, i * 4)[0] for i in range(32)}


def decode_block(start: int, labels: dict) -> dict:
    """One character's recogniser block, entry by entry, up to its `rts`.

    Linear: the block is straight-line code and every recogniser falls through
    to the next on a miss. Anything that is not part of the lea/jsr/bne shape
    is kept as a `guard` so an unexplained instruction is visible rather than
    dropped -- Bishamon and Oboro both open with one.
    """
    ins = disasm(start)
    entries, guards, pend_lea, pend_label = [], [], None, None
    terminator = None

    for i in ins:
        addr, asm = int(i["addr"], 16), i["asm"]
        # `rts`, or an unconditional branch out -- see docstring point 4. Two
        # blocks end on `bra.w` with their `rts` beyond it, and running past
        # the `bra` decodes handler code as recognisers.
        if asm == "rts" or TERM_RE.match(asm):
            terminator = "0x%06X %s" % (addr, asm)
            break

        m = LEA_RE.match(asm)
        if m:
            # Two `lea`s with no `jsr` between them would mean the shape is not
            # what this assumes; record the abandoned one as a guard.
            if pend_lea is not None:
                guards.append({"addr": "0x%06X" % pend_lea[0],
                               "asm": "lea.l 0x%x(a6), a4" % pend_lea[1]})
            pend_lea = (addr, int(m.group(1), 16))
            pend_label = i.get("label") or ""
            continue

        m = JSR_RE.match(asm)
        if m:
            entries.append({
                "addr": pend_lea[0] if pend_lea else addr,
                "slot": pend_lea[1] if pend_lea else None,
                "check": int(m.group(1), 16),
                "label": (pend_label if pend_lea else i.get("label")) or "",
                "handler": None,
            })
            pend_lea, pend_label = None, None
            continue

        m = BNE_RE.match(asm)
        if m and entries and entries[-1]["handler"] is None:
            entries[-1]["handler"] = int(m.group(1), 16)
            continue

        guards.append({"addr": "0x%06X" % addr, "asm": asm})

    out = []
    for e in entries:
        h = e["handler"]
        hl = labels.get(h, "") if h else ""
        out.append({
            "addr": "0x%06X" % e["addr"],
            "slot": ("0x%03X" % e["slot"]) if e["slot"] is not None else None,
            "motion": labels.get(e["check"], "0x%06X" % e["check"]),
            "handler": ("0x%06X" % h) if h else None,
            "handler_label": hl,
            "attempt_label": e["label"],
            "kind": classify(hl),
        })
    return {"start": "0x%06X" % start, "entries": out, "guards": guards,
            "terminator": terminator}


def classify(handler_label: str) -> str:
    """super / special / taunt / unknown, from the HANDLER's label.

    The recogniser's own label almost never says. Six `_Attempt` labels in the
    whole set carry `EX`; the branch targets carry 54.
    """
    if not handler_label:
        return "unknown"
    if re.search(r"_(EX|CommaEX)[_#-]", handler_label):
        return "super"
    if re.search(r"_SPCL[0-9]?[_#-]", handler_label):
        return "special"
    if re.search(r"[Tt]aunt", handler_label):
        return "taunt"
    return "unknown"


def xref() -> list:
    """[(handler, kind_in_rom, isEX_in_movelist, file, move)] for every move a
    char-moves file names with a handler address this decode also reached."""
    rows = []
    for f in sorted(CHAR_MOVES.glob("*.lua")):
        for part in re.split(r"\{value\s*=", f.read_text())[1:]:
            name = re.search(r'name\s*=\s*"([^"]+)"', part)
            is_ex = bool(re.search(r"isEX\s*=\s*true", part))
            for a in re.findall(r"0x([0-9A-Fa-f]{5})\b", part):
                rows.append((int(a, 16), is_ex, f.name,
                             name.group(1) if name else "?"))
    return rows


def build() -> dict:
    labels = annotations()
    starts = block_starts()
    blocks, by_char = {}, {}
    for slot in range(32):
        s = starts[slot]
        if s not in blocks:
            blocks[s] = decode_block(s, labels)
        by_char[slot] = s
    return {"table": "0x%06X" % SPECIAL_ATTEMPT_HANDLERS,
            "slots": {"0x%02X" % k: "0x%06X" % v for k, v in by_char.items()},
            "blocks": {"0x%06X" % k: v for k, v in blocks.items()},
            "names": {"0x%02X" % k: v for k, v in SLOT_NAMES.items()}}


def report(data: dict, only: str | None) -> None:
    starts = {int(k, 16): int(v, 16) for k, v in data["slots"].items()}
    seen = set()
    for slot in range(32):
        s = starts[slot]
        if s in seen:
            continue
        seen.add(s)
        b = data["blocks"]["0x%06X" % s]
        name = SLOT_NAMES.get(slot, "slot %d" % slot)
        pre = b["entries"][0]["attempt_label"][:2] if b["entries"] else "??"
        if only and only.upper() not in (pre.upper(), name.upper()):
            continue
        sup = sum(1 for e in b["entries"] if e["kind"] == "super")
        spc = sum(1 for e in b["entries"] if e["kind"] == "special")
        print("\n%-12s slot 0x%02X  block %s  %d entries "
              "(%d super, %d special)  ends %s"
              % (name, slot, b["start"], len(b["entries"]), sup, spc,
                 b["terminator"] or "[NO TERMINATOR -- TRUNCATED]"))
        for g in b["guards"]:
            print("   guard  %s  %s" % (g["addr"], g["asm"]))
        for e in b["entries"]:
            print("   %s  slot %-5s %-30s -> %s %-34s %s"
                  % (e["addr"], e["slot"] or "-", e["motion"],
                     e["handler"] or "??", e["handler_label"] or "(unnamed)",
                     e["kind"]))


def check(data: dict) -> int:
    """Every gate must be able to fail: each names an address, a motion and a
    handler decoded by hand from the listing, so a decoder that drifts by one
    instruction or mis-sizes an entry breaks a gate rather than emitting a
    plausible table."""
    labels = annotations()
    fails = []

    for (start, idx), (addr, slot, motion, handler) in sorted(ANCHORS.items()):
        b = data["blocks"].get("0x%06X" % start)
        if not b or idx >= len(b["entries"]):
            fails.append("0x%06X[%d]: no such entry" % (start, idx))
            continue
        e = b["entries"][idx]
        want = {"addr": "0x%06X" % addr,
                "slot": ("0x%03X" % slot) if slot is not None else None,
                "motion": motion, "handler": "0x%06X" % handler}
        got = {k: e[k] for k in want}
        if got != want:
            fails.append("0x%06X[%d]: got %s want %s" % (start, idx, got, want))

    # Every block must reach its own terminator; a truncated block is a decode
    # that ran out of instructions, and it looks exactly like a short movelist.
    for a, b in sorted(data["blocks"].items()):
        if not b["terminator"]:
            fails.append("%s: block never terminated" % a)
        if not b["entries"]:
            fails.append("%s: no entries decoded" % a)

    for start, n in sorted(BLOCK_SIZES.items()):
        b = data["blocks"].get("0x%06X" % start)
        got = len(b["entries"]) if b else 0
        if got != n:
            fails.append("0x%06X: %d entries, hand count is %d" % (start, got, n))

    # THE CONTROL, with an independently-known count on both sides. A scan
    # that finds little is indistinguishable from one that looks wrong, so
    # this reconciles the decoded entry set against the annotation label set
    # in BOTH directions and pins each disagreement to a hand-audited list.
    # A decoder that drifts by one instruction moves both numbers.
    ents = {int(e["addr"], 16) for b in data["blocks"].values()
            for e in b["entries"]}
    attempt = {a for a, l in labels.items() if l.endswith("_Attempt")}

    # Decoded entries whose label does not end `_Attempt`. All six ARE named,
    # just with another suffix -- which is precisely why a `grep _Attempt`
    # survey undercounts, and two of the six are supers.
    unlabelled = sorted(a for a in ents if a not in attempt)
    if unlabelled != sorted(ENTRIES_NOT_SUFFIXED_ATTEMPT):
        fails.append("entries lacking an `_Attempt` label changed: %s"
                     % [("0x%06X" % a, labels.get(a, "(none)"))
                        for a in unlabelled])

    # `_Attempt` labels that are NOT recogniser entries. Three sit on a block
    # head that opens with a guard (so the label names the block, correctly);
    # one is an INPUT motion check misnamed `_Attempt`; one sits on a `bra`.
    stray = sorted(a for a in attempt if a not in ents)
    if stray != sorted(ATTEMPT_LABELS_NOT_ENTRIES):
        fails.append("stray `_Attempt` labels changed: %s"
                     % [("0x%06X" % a, labels.get(a, "(none)")) for a in stray])

    # Every decoded entry must carry SOME annotation label. An entry with no
    # label at all would mean the decode found code the RE has never seen,
    # which is a finding rather than a pass.
    nameless = [a for a in ents if a not in labels]
    if nameless:
        fails.append("entries with no annotation at all: %s"
                     % ["0x%06X" % a for a in nameless])

    # The classification is only worth anything if the supers actually land.
    # Exclude labels ending `_Attempt`: those are recognisers, not handlers,
    # and six of them carry an EX prefix -- counting them as unreached
    # handlers is the tool marking its own inputs as misses.
    ex = {a for a, l in labels.items()
          if re.search(r"_(EX|CommaEX)[_#-]", l) and not l.endswith("_Attempt")
          and not l.startswith("SAS_")}
    hit = {int(e["handler"], 16) for b in data["blocks"].values()
           for e in b["entries"] if e["handler"]}
    unreached = sorted(ex - hit)
    if unreached != sorted(EX_HANDLERS_NOT_REACHED):
        fails.append("EX handlers unreachable from a recogniser changed: %s"
                     % [("0x%06X" % a, labels.get(a, "")) for a in unreached])

    # THE CLASSIFICATION GATE. Join the decode onto char-moves by handler
    # ADDRESS -- not by name, which would only be testing two spellings of the
    # same guess against each other.
    kinds = {int(e["handler"], 16): e["kind"] for b in data["blocks"].values()
             for e in b["entries"] if e["handler"]}
    agreed, disagreed = 0, {}
    for h, is_ex, fn, mv in xref():
        if h not in kinds:
            continue
        if (kinds[h] == "super") == is_ex:
            agreed += 1
        else:
            disagreed[h] = "%s %s: char-moves isEX=%s, ROM kind=%s" % (
                fn, mv, is_ex, kinds[h])
    if sorted(disagreed) != sorted(XREF_DISAGREE):
        fails.append("char-moves cross-reference changed: %s"
                     % [(("0x%06X" % h), v) for h, v in sorted(disagreed.items())])
    if agreed < 100:
        fails.append("only %d moves agreed between ROM and char-moves -- the "
                     "join is not landing" % agreed)

    total = sum(len(b["entries"]) for b in data["blocks"].values())
    for f in fails:
        print("FAIL " + f)
    if not fails:
        print("OK  %d blocks, %d entries; %d/%d EX handlers reached; "
              "%d entries not `_Attempt`-labelled, %d stray `_Attempt` labels; "
              "char-moves: %d agree, %d known disagreements"
              % (len(data["blocks"]), total, len(ex) - len(unreached), len(ex),
                 len(unlabelled), len(stray), agreed, len(disagreed)))
    return 1 if fails else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--char", help="restrict the report to one character")
    ap.add_argument("--json", metavar="FILE", help="write the decode as JSON")
    ap.add_argument("--check", action="store_true", help="run the gates")
    a = ap.parse_args()

    data = build()
    if a.json:
        Path(a.json).write_text(json.dumps(data, indent=1))
        print("wrote " + a.json)
    if a.check:
        return check(data)
    if not a.json:
        report(data, a.char)
    return 0


if __name__ == "__main__":
    sys.exit(main())
