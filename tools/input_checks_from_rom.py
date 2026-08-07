#!/usr/bin/env python3
"""Decode VSAV's MOTION RECOGNISERS from ROM and regenerate input-checks.lua.

    tools/input_checks_from_rom.py                 # the report
    tools/input_checks_from_rom.py --json out.json # machine-readable
    tools/input_checks_from_rom.py --write         # scripts/state/input-checks.lua
    tools/input_checks_from_rom.py --check         # gates, exit 1 on any failure

WHAT THIS DECODES

    The run at 0x029DC2..0x029F49 plus two standalone routines at 0x02A5F0
    and 0x02A606. Every one is reached by `jsr` from a per-character
    special-attempt block (tools/attempt_tables_from_rom.py) and answers one
    question about the stick: did this motion just complete?

    Almost all of them are TWO-INSTRUCTION STUBS, not routines:

        0x029DCA  lea.l   0x2a616(pc), a3     ; 236P_input, the PATTERN
        0x029DCE  bra.w   CheckArcInput       ; the shared ENGINE

    so a "recogniser" is a (pattern, engine) pair. Eight engines carry all
    fifty: CheckArcInput, Check2SpecialInput, CheckCommandEXInput, 0x02A128,
    Check360720Input, Check4628Input, CheckMashInput, Check6644Input, plus
    two routines that inline their own test against the button word at
    player+0x1AC.

WHY IT IS A TOOL AND NOT A TABLE

    The committed input-checks.lua was generated from a `grep INPUT_` over the
    Ghidra labels. Four things a label survey gets wrong here, all of which
    this decodes instead:

    1. TWO RECOGNISERS HAVE NO LABEL. 0x029F26 and 0x029F30 sit inside the run
       between INPUT_44_Check and INPUT_P-x5_Check, in exactly the shape of
       the two beside them (`lea 0x1f0/0x1f8(a6), a4; moveq #N, d1; bra
       Check6644Input`). A label survey reports the run as 46 entries with two
       unexplained "gaps" of 22 and 30 bytes -- which is what the committed
       header says, in prose, as if the gaps were a fact about the table.

    2. THE RUN IS CONTIGUOUS. Every byte from 0x029DC2 to the first engine is
       part of some recogniser; gate 1 sums the sizes and checks it. The
       committed header's "a few entries sit well away from the main run"
       describes a decode artefact, not the ROM.

    3. FOUR RECOGNISERS HAVE NO CALLER AT ALL. Nothing anywhere in the 4MB
       image `jsr`s 0x029EAA, 0x029F26, 0x029F30 or 0x029F3A. Ghidra already
       noticed one of them -- it named the pattern at 0x02A700
       `HK-LP-2-LK-HP_input_unused` -- but the label on the recogniser itself
       gives no hint, so arming all of them and waiting looks exactly like
       arming a live one that never fired.

    4. A LABEL CAN DISAGREE WITH ITS OWN INSTRUCTIONS. `INPUT_2+KK_Check`
       (0x02A5F0) reads player+0x1AC, masks 0x7000 and requires ALL THREE of
       those bits -- the three KICK bits -- with no direction test anywhere.
       Its three callers are Gallon's Quick Move, Victor's Minimum Step and
       Bulleta's Tell Me Why, all three of which char-moves annotates with the
       wiki's "player is holding towards" and none of which is a down input.
       So the motion is KKK. The name is carried through unchanged (renaming
       upstream RE needs a deliberate overlay entry) but `display` says KKK.

THE JOIN, WHICH IS THE POINT

    Hooking a recogniser tells you a motion was TESTED, never that it matched:
    the per-character block is straight-line code that `jsr`s every entry in
    turn until one branches away, so on any actionable tick most of them run.
    scripts/playground_sprite_explorer.lua arms all of them today and reports
    "the motion the game recognised", which is poll order.

    The MATCH is the branch being taken, and the branch target is the move's
    handler -- which the game already publishes, as the move id it writes to
    player+0x106. So this emits MOVE_MOTION[char_id][move_value]: the motion
    the ROM matched to produce that move, joined at generation time through
    the handler address that char-moves/*.lua cites in its own `notes`.

    127 of the cast's 145 reversal moves resolve. No hook required.
"""
from __future__ import annotations

import argparse
import json
import re
import struct
import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
sys.path.insert(0, str(TOOLS))

import attempt_tables_from_rom as AT   # noqa: E402  (annotations, disasm, build)
import ghidra_rom as G                 # noqa: E402

RUN_START = 0x029DC2
CHAR_MOVES = ROOT / "scripts" / "state" / "char-moves"
OUT = ROOT / "scripts" / "state" / "input-checks.lua"

# The two self-contained recognisers past the engines. They are NOT in the run
# and are not reachable by walking it, so they are named rather than found --
# but their shape is still decoded and gated, not assumed.
STANDALONE = (0x02A5F0, 0x02A606)

# player+0x1AC, the word those two test. Every mask in this region is drawn
# from the 0x770F layout that memory-map.lua documents for INPUT_HELD (+0x122)
# -- bits 8/9/10 punches, 12/13/14 kicks -- and the two routines' masks (0x700
# and 0x7000) fall exactly on those. What +0x1AC ITSELF is has one writer
# (0x022212) and no annotation, so the field is [OPEN]; the bit positions are
# not.
BUTTON_WORD = 0x1AC

LEA_PC_RE = re.compile(r"^lea\.l 0x([0-9a-f]+)\(pc\), a3$")
LEA_A6_RE = re.compile(r"^lea\.l 0x([0-9a-f]+)\(a6\), a4$")
MOVEQ_RE = re.compile(r"^moveq 0x([0-9a-f]+), d1$")
BRA_RE = re.compile(r"^bra\.w 0x([0-9a-f]+)$")

# Ghidra's own pattern-table labels spell the command sequences with numpad
# directions (`LP-MP-6-MK-MK_input` at 0x02A6BA) while the recogniser labels
# spell the same motion `Towards`. Same ROM, two spellings; this renders the
# recogniser's spelling into the pattern table's, which is the one a player
# reads. Charge motions get the standard bracket. Nothing here is a new claim
# about the input -- each is a rewrite of the token beside it, except KKK,
# which is decoded from the instructions (see the module docstring).
DISPLAY = {
    "2+KK": "KKK",                     # [ROM] andi.w #0x7000 / cmpi.w #0x7000
    "Taunts": "Taunt",
    "P-x5": "P x5",
    "K-x5": "K x5",
    "Charge28+P": "[2]8+P",
    "Charge28+KK": "[2]8+KK",
    "Charge46+P": "[4]6+P",
    "Charge46+K": "[4]6+K",
    "LP-MP-Towards-MK-MK": "LP MP 6 MK MK",
    "LP-MP-Towards-LK-MK": "LP MP 6 LK MK",
    "LP-LP-Towards-LK-HP": "LP LP 6 LK HP",
    "MP-LP-Away-LK-MK": "MP LP 4 LK MK",
    "Towards-HP-MP-LP-Towards": "6 HP MP LP 6",
    "MK-LP-2-LK-MP": "MK LP 2 LK MP",
    "HK-MP-2-MK-HP": "HK MP 2 MK HP",
    "HK-MP-LK-2-LP-MK-HP": "HK MP LK 2 LP MK HP",
    "HK-LP-2-LK-HP": "HK LP 2 LK HP",
    "LK-HK-MP-MP-Up": "LK HK MP MP 8",
}


def motion_of(label: str | None) -> str | None:
    """The motion token a recogniser label carries, or None if unlabelled.

    `INPUT_MK-LP-2-LK-MP-Check` has no underscore before its suffix, so a
    naive strip leaves the motion as `MK-LP-2-LK-MP-Check` -- which is what
    the committed module says today. Both separators are handled.
    """
    if not label or not label.startswith("INPUT_"):
        return None
    m = label[len("INPUT_"):]
    for suffix in ("_Check", "-Check", "_Attempt"):
        if m.endswith(suffix):
            return m[: -len(suffix)]
    return m


def image() -> bytes:
    """The decrypted instruction view, for the caller scan.

    A `jsr` is an INSTRUCTION, so it lives in the true image. Reading the raw
    image here would find nothing and report every recogniser as dead, which
    is indistinguishable from the four that really are.
    """
    if not G.has_true_image():
        G.dump(RUN_START, RUN_START + 2)           # builds the cached image
    return G.TRUE_IMAGE.read_bytes()


def callers(img: bytes, addr: int) -> list[int]:
    pat = b"\x4e\xb9" + struct.pack(">I", addr)
    out, i = [], 0
    while True:
        i = img.find(pat, i)
        if i < 0:
            return out
        out.append(i)
        i += 2


def decode_run(labels: dict) -> tuple[list[dict], int]:
    """Every recogniser in the run, by walking it -- not by listing labels.

    The run ENDS at the first engine, and the engines are the `bra.w` targets
    of the stubs themselves, so the terminator is derived from the data rather
    than chosen: walk while addr < min(target seen so far).
    """
    ins = AT.disasm(RUN_START, 220)
    if not ins:
        raise SystemExit("disassembly of the recogniser run came back empty")

    recs: list[dict] = []
    cur: dict | None = None
    end = None

    for i in ins:
        addr, asm = int(i["addr"], 16), i["asm"]
        if end is not None and addr >= end:
            break
        if cur is None:
            cur = {"addr": addr, "label": labels.get(addr),
                   "engine": None, "pattern": None,
                   "tracker": None, "mask": None, "asm": []}
        cur["asm"].append(asm)

        m = LEA_PC_RE.match(asm)
        if m:
            cur["pattern"] = int(m.group(1), 16)
        m = LEA_A6_RE.match(asm)
        if m:
            cur["tracker"] = int(m.group(1), 16)
        m = MOVEQ_RE.match(asm)
        if m:
            cur["mask"] = int(m.group(1), 16)

        m = BRA_RE.match(asm)
        if m:
            target = int(m.group(1), 16)
            cur["engine"] = target
            cur["size"] = addr + 4 - cur["addr"]
            recs.append(cur)
            cur = None
            if target > RUN_START:
                end = target if end is None else min(end, target)

    return recs, (end or 0)


def decode_standalone(addr: int, labels: dict) -> dict:
    """One of the two `rts`-terminated recognisers past the engines."""
    ins = AT.disasm(addr, 12)
    asm, size = [], 0
    for i in ins:
        a = int(i["addr"], 16)
        asm.append(i["asm"])
        if i["asm"] == "rts":
            size = a + 2 - addr
            break
    return {"addr": addr, "label": labels.get(addr), "engine": None,
            "pattern": None, "tracker": None, "mask": None,
            "asm": asm, "size": size}


def char_move_values() -> list[tuple[int, int, str, str]]:
    """(handler, move_value, move_name, file) for every char-moves entry that
    cites a ROM handler address in its notes.

    Same parse attempt_tables_from_rom.xref() uses for isEX, extended with the
    move VALUE -- the byte the game writes to player+0x106, which is the only
    thing a live consumer has to key on.
    """
    rows = []
    for f in sorted(CHAR_MOVES.glob("*.lua")):
        for part in re.split(r"\{value\s*=", f.read_text())[1:]:
            value = re.match(r"\s*(0x[0-9A-Fa-f]+)", part)
            name = re.search(r'name\s*=\s*"([^"]+)"', part)
            if not value:
                continue
            for a in re.findall(r"0x([0-9A-Fa-f]{5})\b", part):
                rows.append((int(a, 16), int(value.group(1), 16),
                             name.group(1) if name else "?", f.name))
    return rows


def build() -> dict:
    labels = AT.annotations()
    recs, run_end = decode_run(labels)
    for a in STANDALONE:
        recs.append(decode_standalone(a, labels))

    img = image()
    attempts = AT.build()

    # jsr sites that ARE an attempt-block entry, computed from the decode:
    # a 14-byte entry's jsr is at +4, a taunt entry has no `lea` so it is at +0.
    entry_jsr = {}
    for start, blk in attempts["blocks"].items():
        for e in blk["entries"]:
            a = int(e["addr"], 16)
            entry_jsr[a + (4 if e["slot"] else 0)] = (start, e)

    for r in recs:
        r["motion"] = motion_of(r["label"])
        r["display"] = DISPLAY.get(r["motion"], r["motion"])
        sites = callers(img, r["addr"])
        r["callers"] = sites
        r["entry_sites"] = sum(1 for s in sites if s in entry_jsr)
        r["other_sites"] = [s for s in sites if s not in entry_jsr]

    by_addr = {r["addr"]: r for r in recs}

    # ---- the join: char_id -> move_value -> motion -----------------------
    handler_motion = {}          # (block_start, handler) -> recogniser
    for start, blk in attempts["blocks"].items():
        for e in blk["entries"]:
            if not e["handler"] or not e["motion"]:
                continue
            for r in recs:
                if r["label"] == e["motion"]:
                    handler_motion[(start, int(e["handler"], 16))] = r
                    break

    moves_by_handler = {}
    for handler, value, name, f in char_move_values():
        moves_by_handler.setdefault(handler, []).append((value, name, f))

    move_motion: dict[int, dict[int, dict]] = {}
    for cid_hex, start in attempts["slots"].items():
        cid = int(cid_hex, 16)
        for (blk_start, handler), r in handler_motion.items():
            if blk_start != start:
                continue
            for value, name, f in moves_by_handler.get(handler, []):
                move_motion.setdefault(cid, {})[value] = {
                    "motion": r["motion"], "display": r["display"],
                    "handler": handler, "move": name, "source": f,
                }

    return {"run": {"start": RUN_START, "end": run_end},
            "recognisers": recs, "by_addr": by_addr,
            "move_motion": move_motion, "attempts": attempts,
            "entry_jsr": entry_jsr}


# ---------------------------------------------------------------------------
# report
# ---------------------------------------------------------------------------

def report(data: dict) -> None:
    engines = {}
    labels = AT.annotations()
    for r in data["recognisers"]:
        if r["engine"]:
            engines.setdefault(r["engine"], []).append(r)
    print("run 0x%06X..0x%06X, %d recognisers (%d labelled), %d engines"
          % (data["run"]["start"], data["run"]["end"] - 1,
             len(data["recognisers"]),
             sum(1 for r in data["recognisers"] if r["label"]),
             len(engines)))
    for r in data["recognisers"]:
        eng = ("-> %s" % (labels.get(r["engine"]) or "0x%06X" % r["engine"])
               ) if r["engine"] else "(inline, rts)"
        print("  0x%06X %-28s %-24s %-22s %2d callers%s"
              % (r["addr"], r["motion"] or "(UNLABELLED)",
                 r["display"] or "", eng, len(r["callers"]),
                 "  DEAD" if not r["callers"] else ""))
    joined = sum(len(v) for v in data["move_motion"].values())
    print("\nmove join: %d (char_id, move_value) pairs carry a ROM motion"
          % joined)


# ---------------------------------------------------------------------------
# the Lua module
# ---------------------------------------------------------------------------

HEADER = '''--[[
  VSAV's MOTION RECOGNISERS, decoded from ROM.
  DO NOT HAND-EDIT -- regenerate with:

      python3 tools/input_checks_from_rom.py --write
      python3 tools/input_checks_from_rom.py --check    # audits this file

  %(nrec)d recognisers: %(nrun)d in the contiguous run 0x%(rs)06X..0x%(re)06X, plus
  two self-contained routines at 0x02A5F0 and 0x02A606. %(nlab)d carry a Ghidra
  label; the two unlabelled ones sit inside the run, in the same shape as the
  pair beside them.

  WHAT A RECOGNISER IS. Almost every one is a two-instruction stub: point A3
  at a motion PATTERN, branch to a shared ENGINE. Eight engines carry the set.
  The per-character SPECIAL-ATTEMPT BLOCK (tools/attempt_tables_from_rom.py,
  docs/per-character-tables.md) is what calls them, one `jsr` per move, and
  the branch after the `jsr` is the move.

  *** HOOKING ONE DOES NOT TELL YOU WHAT MATCHED. *** [ROM] The block is
  straight-line code that calls every entry in turn until one branches away,
  so on an actionable tick most recognisers run and the last one to fire is
  poll order, not a verdict. The MATCH is the branch being taken, and its
  target is the move's handler -- which the game already publishes as the move
  id it writes to player+0x106 (MemoryMap.Player.INCOMING_MOVE_VALUE).

  So the useful direction is MOVE_MOTION below: read +0x106, get the motion
  the ROM matched to produce that move. No hook, no poll order, no guessing.

  %(dead)d recognisers have NO caller anywhere in the 4MB image and are listed with
  `callers = 0`. Arming one and waiting looks exactly like arming a live one
  that never fired, which is why the count is carried rather than dropped.

  The recognisers are GLOBAL, not per-character. [ROM] Verified by absence:
  zero occurrences of the CHAR_ID displacement (0x0382) anywhere in
  0x029DC2..0x02A610, which spans every stub and all eight engines. Everything
  per-character lives in Special_Attempt_Handlers (0x0BD57A) instead -- which
  entries a character has, and which handler each reaches.
]]

local InputChecks = {}
'''


def emit(data: dict) -> str:
    labels = AT.annotations()
    recs = sorted(data["recognisers"], key=lambda r: r["addr"])
    run = [r for r in recs if r["engine"]]
    dead = [r for r in recs if not r["callers"]]

    out = [HEADER % {
        "nrec": len(recs), "nrun": len(run), "nlab": sum(1 for r in recs if r["label"]),
        "rs": data["run"]["start"], "re": data["run"]["end"] - 1,
        "dead": len(dead),
    }]

    out.append("\n-- The engine each stub branches to. A shared engine means a shared\n"
               "-- pattern FORMAT, which is why these are worth carrying.\n"
               "InputChecks.ENGINES = {\n")
    for a in sorted({r["engine"] for r in recs if r["engine"]}):
        out.append('  [0x%06X] = "%s",\n' % (a, labels.get(a) or "engine_0x%06X" % a))
    out.append("}\n")

    out.append("""
--[[ Every recogniser, in address order.

    addr        where the routine starts -- the `jsr` target in a block
    motion      the Ghidra label's motion token, verbatim, or nil
    display     the same motion as a player reads it (see the tool's DISPLAY)
    label       the Ghidra label, or nil for the two unlabelled ones
    engine      the shared routine it branches to, or nil if self-contained
    pattern     the motion pattern table it points A3 at, or nil
    tracker     player-struct offset of its progress slot, for the inline form
    mask        the direction bit that form tests (bit 0 back, 1 forward,
                2 down, 3 up -- memory-map.lua's INPUT_HELD layout)
    callers     how many `jsr` sites in the whole image reach it
    entries     how many of those are special-attempt block entries
]]
InputChecks.RECOGNISERS = {
""")
    for r in recs:
        parts = ["addr = 0x%06X" % r["addr"]]
        parts.append('motion = %s' % ('"%s"' % r["motion"] if r["motion"] else "nil"))
        parts.append('display = %s' % ('"%s"' % r["display"] if r["display"] else "nil"))
        parts.append('label = %s' % ('"%s"' % r["label"] if r["label"] else "nil"))
        parts.append("engine = %s" % ("0x%06X" % r["engine"] if r["engine"] else "nil"))
        parts.append("pattern = %s" % ("0x%06X" % r["pattern"] if r["pattern"] else "nil"))
        parts.append("tracker = %s" % ("0x%03X" % r["tracker"] if r["tracker"] else "nil"))
        parts.append("mask = %s" % ("0x%X" % r["mask"] if r["mask"] else "nil"))
        parts.append("callers = %d" % len(r["callers"]))
        parts.append("entries = %d" % r["entry_sites"])
        out.append("  { %s },\n" % ", ".join(parts))
    out.append("}\n")

    out.append("""
--[[ char_id -> move value (player+0x106) -> the motion that produces it.

  Joined at GENERATION time: the special-attempt block says motion -> handler,
  and scripts/state/char-moves/*.lua cites that handler address in each move's
  own `notes`. So this is the ROM's answer to "what did the game match to give
  me this move", keyed on the one thing a live consumer can read cheaply.

  char_id is the index into Special_Attempt_Handlers, i.e. the byte at
  player + MemoryMap.Player.CHAR_ID. Ids 0x10..0x1F duplicate 0x00..0x0F
  except 0x18, exactly as the dispatch table does -- carried, not collapsed,
  so a caller never has to know that rule.

  A move with no entry here is not an error: taunts, throws, normals and the
  moves whose char-moves notes cite no handler simply have no row.
]]
InputChecks.MOVE_MOTION = {
""")
    for cid in sorted(data["move_motion"]):
        rows = data["move_motion"][cid]
        out.append("  [0x%02X] = {\n" % cid)
        for value in sorted(rows):
            e = rows[value]
            out.append('    [0x%02X] = { motion = "%s", display = "%s", '
                       'handler = 0x%05X },  -- %s\n'
                       % (value, e["motion"], e["display"], e["handler"], e["move"]))
        out.append("  },\n")
    out.append("}\n")

    out.append('''
-- ---------------------------------------------------------------------
-- Pure lookups. No `memory`, no globals -- every string this can produce is
-- reachable from a spec, following MoveEligibility and PhaseStrip.
-- ---------------------------------------------------------------------

local by_addr, by_motion = {}, {}
for _, e in ipairs(InputChecks.RECOGNISERS) do
  by_addr[e.addr] = e
  if e.motion then by_motion[e.motion] = e end
end

function InputChecks.at(addr) return by_addr[addr] end

function InputChecks.by_motion(motion) return by_motion[motion] end

-- The recogniser row for a move, or nil. `char_id` is the raw byte; a nil or
-- out-of-range id returns nil rather than raising, because this is called
-- from a menu that draws on screens where the player struct is not populated.
function InputChecks.for_move(char_id, move_value)
  local rows = char_id and InputChecks.MOVE_MOTION[char_id]
  return rows and rows[move_value] or nil
end

-- What a menu prints: the motion as a player reads it, or nil for a move this
-- decode has no row for. Nil rather than "?" so the caller can leave the line
-- out entirely instead of drawing a shrug.
function InputChecks.motion_text(char_id, move_value)
  local e = InputChecks.for_move(char_id, move_value)
  return e and e.display or nil
end

return InputChecks
''')
    return "".join(out)


# ---------------------------------------------------------------------------
# --engines : what each shared engine actually reads, and the window it arms
# ---------------------------------------------------------------------------
#
# A recogniser stub only picks (pattern, engine). Everything a player would
# call "the input buffer" lives in the ENGINE: which of the player's two
# facing-normalised input words it reads, whether a button RELEASE counts, and
# how many ticks you get before the motion in progress is thrown away.
#
# None of that is guessable from the labels, and two of the three answers are
# NOT uniform across the eight engines -- which is the whole point of decoding
# it here rather than writing a number into a doc.

# The shared epilogues every engine falls into. Named rather than found (they
# sit past the last engine and are reached only by branch), but gated: the
# gates assert the bytes, so a moved tail fails loudly instead of silently
# reporting "no engine arms a window".
TAIL_RNG_WINDOW = 0x02A524      # addq.b #2,1(a4); jsr Get_Next_RNG; window := table[rng & 0x1F]
TAIL_RNG_WINDOW_2 = 0x02A53A    # the same, a second copy
TAIL_FIXED_12 = 0x02A550        # addq.b #2,(a4); window := 12
# Both RNG tails are entered TWO ways: at the top, which also advances the
# pattern index, or four bytes in, which arms the window and leaves the index
# alone. Check360720Input only ever uses the second door (0x02A528), so a
# whitelist holding just the two heads reports it as arming no window at all --
# which is how this read "-" for the 360/720 engine before the doors were added.
RNG_TAIL_DOORS = (TAIL_RNG_WINDOW, TAIL_RNG_WINDOW + 4,
                  TAIL_RNG_WINDOW_2, TAIL_RNG_WINDOW_2 + 4)
WINDOW_TABLE = 0x02A55A         # 32 bytes, indexed by Get_Next_RNG() & 0x1F
WINDOW_TABLE_END = 0x02A57A     # 0x02A57A is the reset tail, so the table ends here
GET_NEXT_RNG = 0x014E8A

# Player-struct words the engines read. TWO PARALLEL LANES carry the same raw
# bits (Input_LatchHistory, 0x022114, loads both from +0x394) and differ only
# in which facing byte normalises their direction nibble -- see
# docs/input-system-decoded.md. Naming them apart is the point: an engine that
# reads lane A and one that reads lane B can disagree about which way is
# "forward" on the same tick.
INPUT_FIELDS = {
    0x122: "A.held", 0x124: "A.prev", 0x126: "A.pressed", 0x128: "A.released",
    0x12A: "B.held", 0x12C: "B.prev", 0x1AC: "B.pressed", 0x1AE: "B.released",
    0x394: "raw", 0x396: "raw.prev",
}
RELEASE_FIELDS = (0x128, 0x1AE)

# `move.b #imm, 0x4(a4)`  -- an engine arming a window from a literal. Matched
# WORD-ALIGNED only: a byte-granular search over 68000 code finds the tail of
# one instruction and the head of the next and reports a window that is not
# there. It did, twice, before this was aligned -- "fixed = 10, fixed = 2" out
# of Check4628Input, which arms no literal window at all.
FIXED_WINDOW = b"\x19\x7c\x00"          # + imm byte + b"\x00\x04"
# `move.w (a3), d0` then `move.b d0, 0x4(a4)` -- window from pattern word 0.
PATTERN_WINDOW = b"\x30\x13\x19\x40\x00\x04"
# `jsr 0x014e8a.l` -- Get_Next_RNG, called only to index the window table.
JSR_RNG = b"\x4e\xb9" + struct.pack(">I", GET_NEXT_RNG)


def _a6_field_reads(seg: bytes, base: int) -> dict:
    """Every `<op> 0xNNN(a6), <reg>` in a byte range, by field.

    A source (d16,A6) effective address is mode 5 / register 6, i.e. the low
    six bits of the opword are 0b101110. That single test covers move.w
    (0x302E), and.w (0xC06E) and or.w (0x806E) alike, which is what the
    engines actually use. Writes (dest (d16,A6), low six bits 0) are NOT
    matched, and there are none to these fields inside any engine.
    """
    seen: dict[str, list[int]] = {}
    for i in range(0, len(seg) - 3, 2):
        w = struct.unpack_from(">H", seg, i + 2)[0]
        if w not in INPUT_FIELDS:
            continue
        if struct.unpack_from(">H", seg, i)[0] & 0x3F == 0x2E:
            seen.setdefault(INPUT_FIELDS[w], []).append(base + i)
    return seen


def _reaches(seg: bytes, base: int, targets: tuple) -> set:
    """Which of `targets` this byte range branches to.

    68000 `Bcc.w`/`BRA.w`/`BSR.w` is 0x6X00 followed by a 16-bit signed
    displacement from the extension word's own address. Scanning word-aligned
    from an instruction boundary still steps over operand words, so a stray
    match is possible -- which is why the computed target must land EXACTLY on
    one of the three known tails to count. That whitelist is what makes this
    safe to read off; without it the answer would be "some address", and any
    address is plausible.
    """
    hit = set()
    for i in range(0, len(seg) - 3, 2):
        w = struct.unpack_from(">H", seg, i)[0]
        if w & 0xF000 != 0x6000 or w & 0x00FF:
            continue
        disp = struct.unpack_from(">h", seg, i + 2)[0]
        t = base + i + 2 + disp
        if t in targets:
            hit.add(t)
    return hit


def window_table() -> list[int]:
    """The 32 tick-counts a completed motion element arms, indexed by RNG.

    CODE view, and that is not a coin flip: the table is fetched by
    `move.b 0x2a55a(pc, d0.w), 0x4(a4)`, PC-relative alongside the instruction
    that reads it, so it decrypts with the opcodes -- the same rule the
    Input_FacingSwapTable entry (0x0221C8) records after getting it wrong once.
    The data view here is noise; a gate below asserts the shape so picking the
    wrong one cannot pass quietly.
    """
    return list(G.dump(WINDOW_TABLE, WINDOW_TABLE_END, view="code"))


def engines(data: dict) -> list[dict]:
    """Each shared engine's byte span, input lane, and window source."""
    img = image()
    addrs = sorted({r["engine"] for r in data["recognisers"] if r["engine"]})
    bounds = addrs[1:] + [TAIL_RNG_WINDOW]
    labels = AT.annotations()

    out = []
    for start, end in zip(addrs, bounds):
        seg = img[start:end]
        fields = _a6_field_reads(seg, start)
        local = []
        for i in range(0, len(seg) - 5, 2):
            if seg[i:i + 3] == FIXED_WINDOW and seg[i + 4:i + 6] == b"\x00\x04":
                local.append(("fixed", seg[i + 3]))
        if PATTERN_WINDOW in seg:
            local.append(("pattern word 0", None))
        tails = _reaches(seg, start, RNG_TAIL_DOORS + (TAIL_FIXED_12,))
        if TAIL_FIXED_12 in tails:
            local.append(("fixed", 12))
        if tails - {TAIL_FIXED_12}:
            local.append(("RNG table", None))
        out.append({
            "tails": sorted(tails),
            "addr": start, "end": end,
            "label": labels.get(start) or "engine_0x%06X" % start,
            "lanes": fields,
            "lane": ("A" if any(k.startswith("A.") for k in fields) else "") +
                    ("B" if any(k.startswith("B.") for k in fields) else "") +
                    ("+raw" if "raw" in fields else ""),
            "negative_edge": any(k.endswith(".released") for k in fields),
            "local_window": local,
            "calls_rng": JSR_RNG in seg,
            "recognisers": [r for r in data["recognisers"] if r["engine"] == start],
        })
    return out


def engines_report(data: dict) -> None:
    tab = window_table()
    dist: dict[int, int] = {}
    for v in tab:
        dist[v] = dist.get(v, 0) + 1

    print("THE EIGHT ENGINES -- input lane, negative edge, window source\n")
    print("  %-24s %-8s %-6s %-5s %s" %
          ("engine", "span", "lane", "neg?", "window armed by"))
    for e in engines(data):
        src = ", ".join("%s%s" % (k, "" if v is None else " = %d" % v)
                        for k, v in e["local_window"]) or "-"
        print("  %-24s %-8s %-6s %-5s %s"
              % (e["label"], "%d B" % (e["end"] - e["addr"]), e["lane"] or "?",
                 "yes" if e["negative_edge"] else "NO", src))
        print("       reads %s" %
              ", ".join("%s x%d" % (k, len(v)) for k, v in sorted(e["lanes"].items())))

    print("\nTHE WINDOW TABLE at 0x%06X -- %d entries, indexed by Get_Next_RNG() & 0x1F"
          % (WINDOW_TABLE, len(tab)))
    print("  " + " ".join("%d" % v for v in tab))
    print("  ticks : " + "  ".join("%d x%d (%.0f%%)" % (v, n, 100.0 * n / len(tab))
                                   for v, n in sorted(dist.items())))
    print("  so a completed element arms %d..%d ticks, mean %.2f -- REDRAWN PER"
          % (min(tab), max(tab), sum(tab) / float(len(tab))))
    print("  ELEMENT, not per motion, and it consumes the game's RNG each time.")
    print("\n  Dashes are the exception: Check6644Input arms a FIXED 12 at "
          "0x%06X," % TAIL_FIXED_12)
    print("  never the table, and it is the one engine reading lane A.")


# ---------------------------------------------------------------------------
# --precedence : which motion wins when two of a character's can both complete
# ---------------------------------------------------------------------------
#
# Two facts make this a real question rather than a theoretical one, and both
# are [ROM]:
#
#   1. A direction that matches NOTHING does not reset a motion in progress.
#      CheckArcInput's case_1 (0x029F96) branches to 0x02A57C on a mismatch,
#      which is `moveq #0,d0; rts` -- state and pattern index untouched. The
#      ONLY reset is the window expiring (0x02A57A, which clears (a4)). So a
#      recogniser matches a SUBSEQUENCE of the stick path, not a contiguous run.
#
#   2. Every motion has its own tracker slot in the player struct (the `lea
#      0xNNN(a6), a4` in each attempt-block entry), so all of a character's
#      motions advance independently and in parallel.
#
# Therefore two motions can both be complete, and which one the player gets is
# decided twice over: by which completed on an earlier TICK, and -- for a tie
# on the same tick -- by which is polled first in the character's block, since
# the block is straight-line `jsr ...; bne handler` and the first match branches
# away. This reports both.

# Direction nibble -> numpad, using the facing-normalised layout memory-map.lua
# documents for INPUT_HELD: bit 0 BACK, 1 FORWARD, 2 DOWN, 3 UP.
NUMPAD = {0x0: "n", 0x1: "4", 0x2: "6", 0x4: "2", 0x5: "1", 0x6: "3",
          0x8: "8", 0x9: "7", 0xA: "9"}

# Engines whose pattern is a flat list of direction words terminated by the
# FINAL bit, then one button word. Only these are compared: the command-EX,
# 22-family, mash and 360 formats interleave buttons or are tracked by the
# engine itself, so a subsequence test over them would be comparing different
# things. They are listed as "not compared" rather than silently dropped.
FLAT_DIR_ENGINES = {0x029F4A, 0x02A128}
CHARGE_ENGINE = 0x02A2EA        # same, but pattern word 0 is the charge count

FINAL_BIT = 0x0010              # last direction element; next word is buttons
ANY_OF_BIT = 0x0080             # match if ANY of these bits is held, not all


def pattern_words(addr: int, n: int) -> list[int]:
    """DATA view: the engines reach these through A3, an ordinary data fetch."""
    b = bytes(G.dump(addr, addr + 2 * n, view="data"))
    return [struct.unpack_from(">H", b, i)[0] for i in range(0, len(b), 2)]


def motion_shape(r: dict) -> dict | None:
    """A recogniser's direction sequence and button family, or None."""
    if r["engine"] not in FLAT_DIR_ENGINES and r["engine"] != CHARGE_ENGINE:
        return None
    w = pattern_words(r["pattern"], 8)
    i = 1 if r["engine"] == CHARGE_ENGINE else 0
    charge = w[0] if r["engine"] == CHARGE_ENGINE else None
    dirs, final = [], None
    while i < len(w):
        dirs.append((w[i] & 0x000F, bool(w[i] & ANY_OF_BIT)))
        if w[i] & FINAL_BIT:
            final = w[i + 1] if i + 1 < len(w) else 0
            break
        i += 1
    else:
        return None
    return {
        "dirs": dirs, "charge": charge,
        "text": "".join(NUMPAD.get(d, "?") for d, _ in dirs),
        "button": ("P" if final & 0x0700 else "") + ("K" if final & 0x7000 else ""),
    }


def subsequence(small: list, big: list) -> bool:
    it = iter(big)
    return all(any(s[0] == b[0] for b in it) for s in small)


def precedence(data: dict) -> dict:
    shapes = {r["label"]: motion_shape(r)
              for r in data["recognisers"] if r["pattern"] and r["label"]}
    rows = {}
    for cid_hex, start in data["attempts"]["slots"].items():
        blk = data["attempts"]["blocks"][start]
        order = [e["motion"] for e in blk["entries"]]
        pairs = []
        for i, a in enumerate(order):
            for j, b in enumerate(order):
                if i == j or not shapes.get(a) or not shapes.get(b):
                    continue
                sa, sb = shapes[a], shapes[b]
                if len(sa["dirs"]) >= len(sb["dirs"]):
                    continue
                if not subsequence(sa["dirs"], sb["dirs"]):
                    continue
                pairs.append({"contained": a, "container": b,
                              "contained_first": i < j,
                              "same_button": sa["button"] == sb["button"]})
        rows[cid_hex] = {"start": start, "order": order, "pairs": pairs}
    return {"shapes": shapes, "chars": rows}


def precedence_report(data: dict) -> None:
    p = precedence(data)
    names = data["attempts"]["names"]

    print("MOTION SHAPES decoded from the pattern tables (DATA view)\n")
    for label, s in sorted(p["shapes"].items()):
        if not s:
            continue
        chg = "  charge %d ticks" % s["charge"] if s["charge"] else ""
        print("  %-32s %-8s +%-3s%s"
              % (label.replace("INPUT_", "").replace("_Check", ""),
                 s["text"], s["button"], chg))
    skipped = sorted(k for k, v in p["shapes"].items() if v is None)
    print("\n  not compared (the engine's pattern format is not a flat direction "
          "list): %d\n  %s" % (len(skipped),
                               ", ".join(x.replace("INPUT_", "").replace("_Check", "")
                                         for x in skipped)))

    print("\nPOLL ORDER per character. The block is straight-line code, so on a "
          "tick\nwhere two motions are both complete the EARLIER entry wins and "
          "the rest\nof the block never runs.\n")
    seen = set()
    for cid_hex in sorted(p["chars"], key=lambda k: int(k, 16)):
        row = p["chars"][cid_hex]
        key = row["start"]
        tag = "" if key not in seen else "   (alias of the block above)"
        seen.add(key)
        if tag:
            continue
        print("  %-12s cid 0x%02X  %s" % (
            names.get(cid_hex, "?"), int(cid_hex, 16),
            " > ".join((m or "?").replace("INPUT_", "").replace("_Check", "")
                       for m in row["order"])))

    print("\nCONTAINMENT: one motion's element list is a SUBSEQUENCE of another's,")
    print("so any stick path that completes the longer one has already completed")
    print("the shorter one -- on an EARLIER tick, whatever the poll order says.\n")
    hits = 0
    seen = set()
    for cid_hex in sorted(p["chars"], key=lambda k: int(k, 16)):
        row = p["chars"][cid_hex]
        if row["start"] in seen:
            continue
        seen.add(row["start"])
        for q in row["pairs"]:
            hits += 1
            print("  %-12s %s is inside %s -- %s, buttons %s"
                  % (names.get(cid_hex, "?"),
                     q["contained"].replace("INPUT_", "").replace("_Check", ""),
                     q["container"].replace("INPUT_", "").replace("_Check", ""),
                     "polled first too" if q["contained_first"] else
                     "polled LATER, but completes earlier anyway",
                     "SAME family -- a real collision" if q["same_button"]
                     else "different family, disambiguated by the button"))
    if not hits:
        print("  none")

    print("\n623 vs 236, the pair players ask about. Neither contains the other,")
    print("so ROM alone cannot rank them -- but a 236 entered from a held 6 walks")
    print("the stick through 6,2,3, which IS 623, and lands one element early.")
    print("Poll order is what settles the same-tick case:\n")
    seen = set()
    for cid_hex in sorted(p["chars"], key=lambda k: int(k, 16)):
        row = p["chars"][cid_hex]
        if row["start"] in seen:
            continue
        seen.add(row["start"])
        dp = [i for i, m in enumerate(row["order"]) if m and m.startswith("INPUT_623")]
        qc = [i for i, m in enumerate(row["order"]) if m and m.startswith("INPUT_236")]
        if not dp or not qc:
            continue
        print("  %-12s 623 at %s, 236 at %s   -> %s"
              % (names.get(cid_hex, "?"), dp, qc,
                 "623 wins" if min(dp) < min(qc) else "*** 236 WINS ***"))


# ---------------------------------------------------------------------------
# gates
# ---------------------------------------------------------------------------

def check(data: dict) -> int:
    """Every gate names a number this decode produced and a reason it could be
    wrong. Perturbation record is in the module docstring's four points: each
    of those was a real disagreement with the committed table."""
    fails = []

    def gate(name, ok, got):
        print("  %-4s %-52s %s" % ("ok" if ok else "FAIL", name, got))
        if not ok:
            fails.append(name)

    recs = data["recognisers"]
    run = [r for r in recs if r["engine"]]
    span = data["run"]["end"] - data["run"]["start"]
    covered = sum(r["size"] for r in run)

    gate("the run is contiguous (sizes sum to its span)",
         covered == span, "%d bytes of %d" % (covered, span))
    gate("50 recognisers, 48 in the run + 2 standalone",
         len(recs) == 50 and len(run) == 48, "%d, %d in run" % (len(recs), len(run)))
    # Was "48 labelled; 2 do not". INPUT_88_Check and INPUT_22_Check gained
    # names in annotations-overlay.json on 2026-08-07, so all 50 now carry one.
    # The gate is a RATCHET rather than an equality: naming the last unnamed
    # recogniser is progress and must not fail the build, but a label going
    # MISSING means the overlay lost an entry -- which is silent, and is the
    # documented failure mode of that file.
    gate("every recogniser carries a label (50)",
         sum(1 for r in recs if r["label"]) == len(recs),
         "%d of %d labelled" % (sum(1 for r in recs if r["label"]), len(recs)))
    gate("8 shared engines",
         len({r["engine"] for r in run}) == 8,
         "%d" % len({r["engine"] for r in run}))
    gate("every stub carries a pattern or a tracker",
         all(r["pattern"] or r["tracker"] for r in run),
         "%d without either" % sum(1 for r in run
                                   if not r["pattern"] and not r["tracker"]))

    # The attempt decode's entry count, re-derived from a raw byte scan of the
    # whole image rather than from the same walk -- two independent routes to
    # one number is the cheapest check there is.
    in_block = sum(r["entry_sites"] for r in recs)
    n_entries = sum(len(b["entries"]) for b in data["attempts"]["blocks"].values())
    gate("in-block jsr sites == attempt-table entries",
         in_block == n_entries, "%d vs %d" % (in_block, n_entries))

    # Every motion an attempt entry names must resolve to a recogniser here,
    # or the two decodes disagree about what exists.
    have = {r["label"] for r in recs if r["label"]}
    want = {e["motion"] for b in data["attempts"]["blocks"].values()
            for e in b["entries"] if e["motion"]}
    gate("every attempt-block motion resolves to a recogniser",
         want <= have, "%d unresolved: %s" % (len(want - have), sorted(want - have)[:3]))

    dead = [r for r in recs if not r["callers"]]
    gate("exactly 4 recognisers have no caller",
         len(dead) == 4, ", ".join("0x%06X" % r["addr"] for r in dead) or "none")

    # Global, not per-character -- verified by absence, the same shape the
    # chain-table decode used. A CHAR_ID read appearing here would mean a
    # recogniser behaves differently per character and every claim built on
    # "the recognisers are shared" would need requalifying.
    img = image()
    seg = img[RUN_START:0x02A610]
    gate("no CHAR_ID (+0x382) read in the run or any engine",
         seg.count(b"\x03\x82") == 0, "%d occurrences" % seg.count(b"\x03\x82"))

    joined = sum(len(v) for v in data["move_motion"].values())
    gate("move join covers 273 (char_id, move) pairs",
         joined == 273, "%d" % joined)

    # ---- the --engines / --precedence decode -----------------------------
    # Each of these names a number the report prints, so a silent shift in the
    # ROM view or a moved tail fails here instead of being read off a table.
    tail = img[TAIL_RNG_WINDOW:TAIL_RNG_WINDOW + 10]
    gate("the RNG window tail is where the engines branch",
         tail == b"\x54\x2c\x00\x01" + JSR_RNG,
         "0x%06X %s" % (TAIL_RNG_WINDOW, tail.hex()))
    gate("the fixed-12 tail is `addq.b #2,(a4); move.b #12,0x4(a4)`",
         img[TAIL_FIXED_12:TAIL_FIXED_12 + 8]
         == b"\x54\x14\x19\x7c\x00\x0c\x00\x04",
         img[TAIL_FIXED_12:TAIL_FIXED_12 + 8].hex())

    tab = window_table()
    even_all_14 = all(v == 14 for v in tab[0::2])
    gate("window table is 32 entries, 14..19, every even slot 14",
         len(tab) == 32 and min(tab) == 14 and max(tab) == 19 and even_all_14,
         "%d entries, %d..%d, mean %.2f" % (len(tab), min(tab), max(tab),
                                            sum(tab) / float(len(tab))))

    engs = engines(data)
    lane_a = [e["label"] for e in engs if "A" in (e["lane"] or "")]
    gate("Check6644Input is the ONLY engine reading lane A (+0x122/+0x126)",
         lane_a == ["Check6644Input"], ", ".join(lane_a) or "none")
    # NEGATIVE EDGE is not a property of the game, it is a property of the
    # ENGINE, and it splits 4/4. Half the motions in this game fire on a button
    # RELEASE and half do not, which no wiki page distinguishes.
    no_neg = sorted(e["label"] for e in engs if not e["negative_edge"])
    gate("4 of the 8 engines refuse a button RELEASE as the trigger",
         len(no_neg) == 4, ", ".join(no_neg))

    shapes = precedence(data)["shapes"]
    arc = shapes.get("INPUT_236+P_Check"), shapes.get("INPUT_623+P_Check")
    gate("236+P decodes as 236 and 623+P as 623 (pattern DATA view)",
         all(arc) and arc[0]["text"] == "236" and arc[1]["text"] == "623",
         " / ".join(s["text"] if s else "?" for s in arc))
    chg = shapes.get("INPUT_Charge46+P_Check")
    gate("[4]6+P carries a 60-tick charge in pattern word 0",
         bool(chg) and chg["charge"] == 60,
         "%s ticks" % (chg["charge"] if chg else "?"))

    # Which character's block puts 236 before 623 -- one does, and a table that
    # says "623 always wins" is wrong about him.
    pr = precedence(data)
    flipped = []
    seen_blocks = set()
    for cid_hex, row in pr["chars"].items():
        if row["start"] in seen_blocks:
            continue
        seen_blocks.add(row["start"])
        dp = [i for i, m in enumerate(row["order"])
              if m and m.startswith("INPUT_623")]
        qc = [i for i, m in enumerate(row["order"])
              if m and m.startswith("INPUT_236")]
        if dp and qc and min(qc) < min(dp):
            flipped.append(pr and data["attempts"]["names"].get(cid_hex, cid_hex))
    gate("exactly one character polls 236 before 623 (Bishamon)",
         flipped == ["Bishamon"], ", ".join(flipped) or "none")

    # And the committed copy must match, or this tool is documenting a file
    # nobody regenerated.
    want_text = emit(data)
    have_text = OUT.read_text() if OUT.exists() else ""
    gate("scripts/state/input-checks.lua is up to date",
         want_text == have_text,
         "in sync" if want_text == have_text else "STALE -- run --write")

    if fails:
        print("\n%d gate(s) failed" % len(fails))
        return 1
    print("\nOK  %d recognisers, %d engines, %d dead, %d move rows"
          % (len(recs), len({r["engine"] for r in run}), len(dead), joined))
    return 0


def main() -> int:
    p = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--json", metavar="FILE")
    p.add_argument("--write", action="store_true",
                   help="regenerate scripts/state/input-checks.lua")
    p.add_argument("--check", action="store_true", help="gates, exit 1 on failure")
    p.add_argument("--engines", action="store_true",
                   help="each engine's input lane, negative edge and window source")
    p.add_argument("--precedence", action="store_true",
                   help="poll order and motion containment, per character")
    a = p.parse_args()

    data = build()

    if a.engines:
        engines_report(data)
    if a.precedence:
        if a.engines:
            print()
        precedence_report(data)

    if a.json:
        Path(a.json).write_text(json.dumps({
            "run": data["run"],
            "recognisers": [{k: v for k, v in r.items() if k != "asm"}
                            for r in data["recognisers"]],
            "move_motion": {str(k): {str(kk): vv for kk, vv in v.items()}
                            for k, v in data["move_motion"].items()},
        }, indent=1))
        print("wrote %s" % a.json)
    if a.write:
        OUT.write_text(emit(data))
        print("wrote %s" % OUT)
    if a.check:
        return check(data)
    if not (a.json or a.write or a.engines or a.precedence):
        report(data)
    return 0


if __name__ == "__main__":
    sys.exit(main())
