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
    gate("48 carry a Ghidra label; 2 do not",
         sum(1 for r in recs if r["label"]) == 48,
         "%d labelled" % sum(1 for r in recs if r["label"]))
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
    a = p.parse_args()

    data = build()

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
    if not (a.json or a.write):
        report(data)
    return 0


if __name__ == "__main__":
    sys.exit(main())
