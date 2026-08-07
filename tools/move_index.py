#!/usr/bin/env python3
"""Join the four move datasets into one keyed model, and audit the join.

    python3 tools/move_index.py                 # the report + coverage table
    python3 tools/move_index.py --coverage      # just the per-character table
    python3 tools/move_index.py --json out.json # machine-readable
    python3 tools/move_index.py --write         # scripts/state/move-index.lua
    python3 tools/move_index.py --check         # gates, exit 1 on any failure

WHAT THIS JOINS, AND WHY IT NEEDED A JOIN

    Four committed datasets describe the same moves and each keys differently,
    so until now they only met in a human's head:

      scripts/state/input-checks.lua      char_id -> move value -> motion, handler
      scripts/state/breakpoint-catalog.lua  ROM address -> label, char PREFIX, verified
      scripts/state/char-moves/*.lua      character FILE -> move value -> name, flags
      scripts/state/anim-names.lua        block ADDRESS -> animation label (Demitri only)

    Three different character keys (numeric char_id, two-letter prefix,
    file basename) and three different move keys (move value, ROM address,
    animation label). This emits the bridges, and only the bridges.

STRENGTH IS A PARAMETER, NOT A KEY  [ROM]

    The `_Attempt` index is the HANDLER, and L/M/H and ES share one entry;
    strength is resolved inside the handler by CHAR_SPCL_StrengthAllocation
    (0x02904A / 0x029062). So there is no "Soul Fist -> Heavy" row anywhere in
    the game, and there is none here. Where strength IS visible is on the
    ANIMATION side: Demitri's annotations carry LP_/MP_/HP_/ES_Chaos_Flare as
    four blocks of one move. That is what MOVE_ANIM's `strength` field is, and
    it hangs off the move rather than keying it.

ANCHOR ON HANDLERS, NOT `_Attempt` ENTRIES  [ROM]

    An `_Attempt` address is one recogniser in a straight-line block walked on
    every actionable tick (~2.55 hits/frame while idle), so 155 of the 585
    catalogued addresses are unverifiable by construction and none of them is
    an initiation event. The branch TARGET -- the handler -- is what fires when
    a move starts. Every row here keys on the handler.
    -> docs/move-breakpoints.md

WHAT IT DELIBERATELY DOES NOT DO

    It does not COPY the sources. The generated Lua carries the bridges
    (char_id <-> prefix <-> char-moves module, and move -> animation blocks)
    and nothing else; names, motions, handler addresses, verification state and
    animation addresses are resolved at load time from the modules that own
    them. A hand-written char_id table shipped here once with Demitri and
    Morrigan inverted, which is exactly what copying costs.

THE DENOMINATORS ARE THE POINT

    A parser that silently drops what it cannot match looks exactly like a
    clean join over a subset. Every stage below reports how many rows entered
    and how many fell out, `--check` gates the totals, and the per-character
    coverage table is emitted rather than summarised -- because coverage is
    very uneven and Demitri is the only character anim-names.lua covers at all.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent

INPUT_CHECKS = ROOT / "scripts" / "state" / "input-checks.lua"
CATALOG = ROOT / "scripts" / "state" / "breakpoint-catalog.lua"
VERIFIED = ROOT / "breakpoint-verified.json"
CHAR_MOVES = ROOT / "scripts" / "state" / "char-moves"
CHAR_MOVES_INDEX = ROOT / "scripts" / "state" / "charMoves.lua"
GAME_MEMORY = ROOT / "scripts" / "utilities" / "game_memory.lua"
ANIM_NAMES = ROOT / "scripts" / "state" / "anim-names.lua"
ANIM_TABLES = {
    "index": ROOT / "scripts" / "state" / "anim-index.lua",
    "attacks": ROOT / "scripts" / "state" / "anim-attacks.lua",
    "throw": ROOT / "scripts" / "state" / "anim-throw.lua",
    "projectile": ROOT / "scripts" / "state" / "anim-projectile.lua",
}
OUT = ROOT / "scripts" / "state" / "move-index.lua"

# A block label's leading strength token. LP/MP/HP are punches, LK/MK/HK kicks,
# ES the EX/"Especial" version -- all four of which the ROM resolves INSIDE one
# handler, which is why they appear here and not as separate moves.
STRENGTH_RE = re.compile(r"^(LP|MP|HP|LK|MK|HK|ES)_(.+)$")

# Tokens that describe WHICH PART of a move an animation block is, not which
# move it is. `Midnight_Bliss_Start`, `_2`.. `_8`, `_End` are one move's nine
# blocks; treating those tokens as part of the name would score every one of
# them as a worse match than a move with a shorter name.
#
# "air" is deliberately NOT here. It is the discriminator between Demitri's
# Ground Chaos Flare and Air Chaos Flare -- two separate char-moves rows and
# two separate animation families -- and treating it as a variant tag made
# BOTH moves match ALL TWELVE Chaos Flare blocks. Measured, not assumed.
VARIANT_TOKENS = {
    "2", "3", "4", "5", "6", "7", "8", "9",
    "start", "end", "recovery", "middle", "hit", "whiff", "variant",
}


def die(msg: str) -> "NoReturn":  # noqa: F821
    raise SystemExit("move_index: " + msg)


# ---------------------------------------------------------------------------
# readers -- one per source. Each returns what it parsed AND what it could not,
# so a silent drop is impossible.
# ---------------------------------------------------------------------------

MOVE_ROW_RE = re.compile(
    r'\s*\[(0x[0-9A-Fa-f]+)\] = \{ motion = "([^"]*)", display = "([^"]*)", '
    r"handler = (0x[0-9A-Fa-f]+) \},\s*--\s*(.*?)\s*$"
)


def read_move_motion() -> tuple[dict[int, dict[int, dict]], int]:
    """char_id -> move value -> {motion, display, handler, name}.

    `name` comes from the trailing Lua COMMENT, which is the only place
    input-checks.lua carries it -- it is cross-checked against char-moves
    below rather than trusted, because a comment is not a field.
    """
    text = INPUT_CHECKS.read_text()
    if "InputChecks.MOVE_MOTION = {" not in text:
        die("input-checks.lua has no MOVE_MOTION table -- did it move?")
    body = text.split("InputChecks.MOVE_MOTION = {")[1]

    out: dict[int, dict[int, dict]] = {}
    cur = None
    unparsed = 0
    for line in body.splitlines():
        if line.startswith("}"):
            break
        head = re.match(r"\s*\[(0x[0-9A-Fa-f]+)\] = \{\s*$", line)
        if head:
            cur = int(head.group(1), 16)
            out[cur] = {}
            continue
        if re.match(r"\s*\},?\s*$", line) or not line.strip():
            continue
        row = MOVE_ROW_RE.match(line)
        if not row or cur is None:
            unparsed += 1
            continue
        out[cur][int(row.group(1), 16)] = {
            "motion": row.group(2), "display": row.group(3),
            "handler": int(row.group(4), 16), "name": row.group(5),
        }
    return out, unparsed


# Tolerant of trailing fields. gen_breakpoints.py appends `evidence = ...` and
# `result = ...` to rows it merged from breakpoint-verified.json, and a regex
# that ended at `verified = X}` dropped exactly those five rows -- the only
# five that carry a verification result. Every handler then read as
# "uncatalogued", which is the clean-join-over-a-subset failure in miniature.
CATALOG_RE = re.compile(
    r'\{name = "([^"]+)", address = (0x[0-9A-Fa-f]+), char = "([A-Z]{2})", '
    r'kind = "(\w+)", verified = (true|false)(.*?)\},'
)


def read_catalog() -> tuple[dict[int, list[dict]], int, int]:
    """address -> [catalogue rows]. Also the meta count, to gate the parse."""
    text = CATALOG.read_text()
    declared = re.search(r"count = (\d+),", text)
    by_addr: dict[int, list[dict]] = {}
    n = 0
    for m in CATALOG_RE.finditer(text):
        n += 1
        tail = m.group(6)
        res = re.search(r'result = "(\w+)"', tail)
        by_addr.setdefault(int(m.group(2), 16), []).append({
            "name": m.group(1), "char": m.group(3), "kind": m.group(4),
            "verified": m.group(5) == "true",
            "result": res.group(1) if res else None,
        })
    return by_addr, n, int(declared.group(1)) if declared else -1


def read_verified() -> dict[int, dict]:
    data = json.loads(VERIFIED.read_text())
    return {int(e["address"], 16): e for e in data.get("entries", [])}


def read_character_names() -> dict[int, str]:
    """char_id -> character name, from game_memory.lua, which owns it."""
    text = GAME_MEMORY.read_text()
    body = text.split("local CHARACTER_NAMES = {")[1].split("}")[0]
    return {int(a, 16): b
            for a, b in re.findall(r'\[(0x[0-9A-Fa-f]+)\] = "([^"]+)"', body)}


def read_moves_modules() -> dict[str, str]:
    """character name -> char-moves module path, from charMoves.lua's own
    moves_lookup. Commented-out rows (Oboro, Hyper Zabel) are not picked up,
    which is correct -- they point at a placeholder character's file."""
    text = CHAR_MOVES_INDEX.read_text()
    out = {}
    for m in re.finditer(
            r'^\s*\["([^"]+)"\]\s*=\s*require\s+\'(scripts\.state\.char-moves\.[a-z]+)\'',
            text, re.M):
        out[m.group(1)] = m.group(2)
    return out


def read_char_moves() -> dict[str, dict[int, list[dict]]]:
    """module path -> move value -> [rows]. A list because anakaris.lua uses
    0x1C twice (its own header flags this); collapsing would hide it."""
    out: dict[str, dict[int, list[dict]]] = {}
    for f in sorted(CHAR_MOVES.glob("*.lua")):
        mod = "scripts.state.char-moves." + f.stem
        rows: dict[int, list[dict]] = {}
        for part in re.split(r"\{value\s*=", f.read_text())[1:]:
            vm = re.match(r"\s*(0x[0-9A-Fa-f]+)", part)
            if not vm:
                continue
            nm = re.search(r'name\s*=\s*"([^"]+)"', part)
            rows.setdefault(int(vm.group(1), 16), []).append({
                "name": nm.group(1) if nm else None,
                "is_ex": "isEX = true" in part.split("{value =")[0],
                "is_reversal": "isReversalMove = true" in part.split("{value =")[0],
            })
        out[mod] = rows
    return out


ANIM_BLOCK_RE = re.compile(
    r'\{ addr = (0x[0-9A-Fa-f]+), frames = (\d+), label = "([^"]+)", char = "([A-Z]{2})"'
)


def read_anim_names() -> list[dict]:
    return [{"addr": int(m.group(1), 16), "frames": int(m.group(2)),
             "label": m.group(3), "char": m.group(4)}
            for m in ANIM_BLOCK_RE.finditer(ANIM_NAMES.read_text())]


ANIM_TABLE_RE = re.compile(
    r'\["([A-Z]{2})"\] = \{ table_addr = (0x[0-9A-Fa-f]+), count = (\d+),\s*\n'
    r"\s*addrs = \{ ([^}]*) \} \}"
)


def read_anim_tables() -> dict[str, dict[str, list[int]]]:
    """table name -> prefix -> [block address by index]."""
    out: dict[str, dict[str, list[int]]] = {}
    for name, path in ANIM_TABLES.items():
        d: dict[str, list[int]] = {}
        for m in ANIM_TABLE_RE.finditer(path.read_text()):
            addrs = [int(x, 16) for x in re.findall(r"0x[0-9A-Fa-f]+", m.group(4))]
            if len(addrs) != int(m.group(3)):
                die("%s: %s declares count=%s but lists %d addrs"
                    % (path.name, m.group(1), m.group(3), len(addrs)))
            d[m.group(1)] = addrs
        out[name] = d
    return out


# ---------------------------------------------------------------------------
# the join
# ---------------------------------------------------------------------------

def tokens(s: str) -> list[str]:
    return [t for t in re.split(r"[^A-Za-z0-9]+", s.lower()) if t]


def split_label(label: str) -> tuple[str | None, set[str], list[str]]:
    """(strength, core name tokens, variant tokens) for an animation label."""
    m = STRENGTH_RE.match(label)
    strength = m.group(1) if m else None
    rest = m.group(2) if m else label
    tk = tokens(rest)
    return (strength,
            {t for t in tk if t not in VARIANT_TOKENS},
            [t for t in tk if t in VARIANT_TOKENS])


def anim_for_move(move_name: str, blocks: list[dict]) -> tuple[list[dict], str, list]:
    """The animation blocks belonging to one move, plus how they were matched.

    SCORING, and why it is not a plain substring test. A block's core tokens
    are scored |shared| - |block tokens the move name lacks|, so a block
    carrying an extra discriminator loses to one that does not:

        move "Ground Chaos Flare"  vs  Chaos_Flare      2 - 0 = 2   <- taken
                                   vs  Air_Chaos_Flare  2 - 1 = 1
        move "Air Chaos Flare"     vs  Air_Chaos_Flare  3 - 0 = 3   <- taken
                                   vs  Chaos_Flare      2 - 0 = 2

    Only the single best-scoring tier is taken, and only at score >= 2 or on an
    exact token-set equality (which is what lets one-word "Taunt" match). Ties
    inside a tier are kept -- they are the strength variants of one move, which
    is the whole point -- but a tier spanning two DIFFERENT core names is
    rejected as ambiguous rather than guessed at.
    """
    mt = set(tokens(move_name))
    scored = []
    for b in blocks:
        strength, core, variants = split_label(b["label"])
        if not core:
            continue
        shared = core & mt
        if not shared:
            continue
        scored.append((len(shared) - len(core - mt), b, strength, core, variants))
    if not scored:
        return [], "none", []

    best = max(s[0] for s in scored)
    tier = [s for s in scored if s[0] == best]
    exact = any(s[3] == mt for s in tier)
    if best < 2 and not exact:
        return [], "weak", [(s[0], s[1]["label"]) for s in scored]

    names = {frozenset(s[3]) for s in tier}
    if len(names) > 1:
        return [], "ambiguous", [(s[0], s[1]["label"]) for s in tier]

    out = [{"addr": s[1]["addr"], "label": s[1]["label"], "strength": s[2],
            "frames": s[1]["frames"], "variant": "_".join(s[4]) or None}
           for s in tier]
    out.sort(key=lambda r: (r["strength"] or "", r["addr"]))
    return out, ("exact" if exact and best >= len(mt) else "token"), \
        [(s[0], s[1]["label"]) for s in scored if s[0] != best]


def build() -> dict:
    move_motion, mm_unparsed = read_move_motion()
    catalog, cat_n, cat_declared = read_catalog()
    verified = read_verified()
    char_names = read_character_names()
    moves_modules = read_moves_modules()
    char_moves = read_char_moves()
    anim_blocks = read_anim_names()
    anim_tables = read_anim_tables()

    # --- char_id -> prefix, DERIVED. Every handler a char_id's moves reach is
    # looked up in the catalogue and its `char` prefix collected. Nothing is
    # hardcoded, so a disagreement inside one char_id is a finding rather than
    # a silent pick -- and it is gated below.
    prefixes: dict[int, dict[str, int]] = {}
    for cid, rows in move_motion.items():
        tally: dict[str, int] = {}
        for r in rows.values():
            for e in catalog.get(r["handler"], []):
                tally[e["char"]] = tally.get(e["char"], 0) + 1
        prefixes[cid] = tally

    # --- blocks by character, for the animation join
    blocks_by_char: dict[str, list[dict]] = {}
    for b in anim_blocks:
        blocks_by_char.setdefault(b["char"], []).append(b)

    # --- block address -> (table, index), for the picker direction
    where: dict[tuple[str, int], list[tuple[str, int]]] = {}
    for tname, per_char in anim_tables.items():
        for pref, addrs in per_char.items():
            for i, a in enumerate(addrs):
                where.setdefault((pref, a), []).append((tname, i))

    characters: dict[int, dict] = {}
    rows_out: list[dict] = []
    problems: list[str] = []

    for cid in sorted(move_motion):
        tally = prefixes[cid]
        prefix = max(tally, key=tally.get) if tally else None
        name = char_names.get(cid)
        characters[cid] = {
            "prefix": prefix, "name": name, "own_name": name,
            "module": moves_modules.get(name) if name else None,
            "prefix_tally": tally,
            "n_moves": len(move_motion[cid]),
        }
        if len(tally) > 1:
            problems.append("char_id 0x%02X handlers span prefixes %s" % (cid, tally))
        if prefix is None:
            problems.append("char_id 0x%02X: no handler resolves to a catalogue row" % cid)

    # canonical char_id: ids 0x10..0x1F duplicate 0x00..0x0F, and the low id is
    # the canonical one. Derived by comparing move sets and handler addresses,
    # not by assuming the +0x10 rule -- the rule has exceptions (0x18 and 0x1B
    # are absent) and an assumption matching 15 of 16 rows is the shape that
    # gets published wrong.
    for cid in sorted(characters):
        c = characters[cid]
        c["canonical"] = cid
        for other in sorted(characters):
            if other >= cid or characters[other]["prefix"] != c["prefix"]:
                continue
            if (set(move_motion[other]) == set(move_motion[cid])
                    and all(move_motion[other][v]["handler"]
                            == move_motion[cid][v]["handler"]
                            for v in move_motion[cid])):
                c["canonical"] = other
                break

    # game_memory.lua names 0x00..0x0F plus 0x12 (Dark Gallon) and 0x18
    # (Oboro); the mirrored ids it does not name inherit their canonical
    # character's name and move module. This is a DERIVED fallback, not a
    # second name table -- 0x12 keeps its own "Dark Gallon" name and Gallon's
    # move file, which is what game_memory and charMoves already say between
    # them, and what a second hand-written table would have flattened.
    for cid in sorted(characters):
        c = characters[cid]
        if c["name"] is None and c["canonical"] != cid:
            src = characters[c["canonical"]]
            c["name"], c["module"] = src["name"], src["module"]
            c["name_from"] = "canonical 0x%02X" % c["canonical"]
        if c["name"] is None:
            problems.append("char_id 0x%02X: no character name anywhere" % cid)
        if c["module"] is None:
            problems.append("char_id 0x%02X (%s): charMoves.lua has no move module"
                            % (cid, c["name"]))

    for cid in sorted(move_motion):
        c = characters[cid]
        prefix, name, module = c["prefix"], c["name"], c["module"]
        cm = char_moves.get(module, {}) if module else {}
        for value in sorted(move_motion[cid]):
            r = move_motion[cid][value]
            entries = catalog.get(r["handler"], [])
            bp = entries[0] if entries else None
            vrow = verified.get(r["handler"])

            if bp is None:
                confidence = "uncatalogued"
            elif bp["verified"]:
                confidence = "verified"
            elif bp["result"]:
                confidence = bp["result"]           # disproved / ambiguous
            else:
                confidence = "unverified"

            cmrows = cm.get(value, [])
            cm_name = cmrows[0]["name"] if cmrows else None
            # Compared STRIPPED. input-checks.lua's generator writes the name
            # into a trailing comment and the comment parse trims it, so
            # char-moves' "Giga Burn " (a trailing space in the source) is a
            # whitespace artefact, not two sources disagreeing about a name.
            if cm_name and cm_name.strip() != r["name"].strip():
                problems.append(
                    "char_id 0x%02X move 0x%02X: input-checks says %r, char-moves says %r"
                    % (cid, value, r["name"], cm_name))

            anim, how, rejected = ([], "no-source", [])
            if prefix in blocks_by_char:
                anim, how, rejected = anim_for_move(r["name"], blocks_by_char[prefix])
            for a in anim:
                a["where"] = where.get((prefix, a["addr"]), [])

            rows_out.append({
                "char_id": cid, "prefix": prefix, "character": name,
                "module": module, "value": value, "name": r["name"],
                "char_moves_name": cm_name,
                "motion": r["motion"], "display": r["display"],
                "handler": r["handler"],
                "breakpoint": bp["name"] if bp else None,
                "kind": bp["kind"] if bp else None,
                "confidence": confidence,
                "verified_note": vrow.get("note") if vrow else None,
                "is_ex": bool(cmrows and cmrows[0]["is_ex"]),
                "is_reversal": bool(cmrows and cmrows[0]["is_reversal"]),
                "anim": anim, "anim_match": how, "anim_rejected": rejected,
                "duplicate_value": len(cmrows) > 1,
            })

    # animation blocks that no move claimed -- the other half of the denominator
    claimed = {(r["prefix"], a["addr"]) for r in rows_out for a in r["anim"]}
    unclaimed = [b for b in anim_blocks if (b["char"], b["addr"]) not in claimed]

    return {
        "characters": characters,
        "rows": rows_out,
        "catalog_parsed": cat_n,
        "catalog_declared": cat_declared,
        "catalog_addrs": catalog,
        "mm_unparsed": mm_unparsed,
        "anim_blocks": anim_blocks,
        "anim_unclaimed": unclaimed,
        "anim_tables": anim_tables,
        "anim_where": where,
        "char_moves": char_moves,
        "problems": problems,
    }


# ---------------------------------------------------------------------------
# report
# ---------------------------------------------------------------------------

def coverage_rows(data: dict) -> list[dict]:
    per: dict[str, dict] = {}
    for r in data["rows"]:
        c = data["characters"][r["char_id"]]
        if c["canonical"] != r["char_id"]:
            continue                          # count each character once
        cm = data["char_moves"].get(r["module"], {})
        p = per.setdefault(r["prefix"] or "??", {
            "prefix": r["prefix"], "character": r["character"],
            "char_id": r["char_id"], "moves": 0, "motion": 0, "handler": 0,
            "catalogued": 0, "verified": 0, "not_verified": 0,
            "named": 0, "anim": 0, "anim_blocks": 0,
            # The OTHER denominator: how many moves the character's char-moves
            # file lists at all. A move there whose notes cite no ROM handler
            # gets no MOVE_MOTION row and so cannot be joined -- Demitri's Dash
            # DP, Pursuit and Crash are the three that fall out this way.
            "char_moves_total": len(cm),
        })
        p["moves"] += 1
        p["motion"] += 1 if r["motion"] else 0
        p["handler"] += 1 if r["handler"] else 0
        p["catalogued"] += 1 if r["breakpoint"] else 0
        p["verified"] += 1 if r["confidence"] == "verified" else 0
        p["not_verified"] += 1 if r["confidence"] != "verified" else 0
        p["named"] += 1 if r["char_moves_name"] else 0
        p["anim"] += 1 if r["anim"] else 0
        p["anim_blocks"] += len(r["anim"])
    return [per[k] for k in sorted(per)]


def coverage_table(data: dict) -> str:
    L = ["| char | id | prefix | char-moves lists | joined | motion | handler | "
         "in catalogue | **verified** | named | with animation | anim blocks |",
         "|---|---|---|---|---|---|---|---|---|---|---|---|"]
    tot = dict.fromkeys(
        ["char_moves_total", "moves", "motion", "handler", "catalogued",
         "verified", "named", "anim", "anim_blocks"], 0)
    for p in coverage_rows(data):
        for k in tot:
            tot[k] += p[k]
        L.append("| %s | 0x%02X | %s | %d | %d | %d | %d | %d | %d | %d | %d | %d |"
                 % (p["character"], p["char_id"], p["prefix"],
                    p["char_moves_total"], p["moves"],
                    p["motion"], p["handler"], p["catalogued"], p["verified"],
                    p["named"], p["anim"], p["anim_blocks"]))
    L.append("| **total** | | | **%d** | **%d** | **%d** | **%d** | **%d** | "
             "**%d** | **%d** | **%d** | **%d** |"
             % (tot["char_moves_total"], tot["moves"], tot["motion"],
                tot["handler"], tot["catalogued"], tot["verified"],
                tot["named"], tot["anim"], tot["anim_blocks"]))
    return "\n".join(L)


def report(data: dict) -> None:
    rows = data["rows"]
    canon = [r for r in rows
             if data["characters"][r["char_id"]]["canonical"] == r["char_id"]]
    print("SOURCES")
    print("  input-checks.lua      %3d char_ids, %4d (char_id, move) rows, "
          "%d unparsed" % (len({r["char_id"] for r in rows}), len(rows),
                           data["mm_unparsed"]))
    print("  breakpoint-catalog    %4d entries parsed, %d declared in meta"
          % (data["catalog_parsed"], data["catalog_declared"]))
    print("  char-moves/           %2d modules" % len(data["char_moves"]))
    print("  anim-names.lua        %4d blocks, characters %s"
          % (len(data["anim_blocks"]),
             sorted({b["char"] for b in data["anim_blocks"]})))
    print("  anim tables           %s"
          % ", ".join("%s=%d chars" % (k, len(v))
                      for k, v in data["anim_tables"].items()))

    print("\nJOIN, and what fell out at each step "
          "(canonical char_ids only, %d rows)" % len(canon))

    def step(label, n):
        print("  %-46s %4d / %4d   %5.1f%%"
              % (label, n, len(canon), 100.0 * n / max(1, len(canon))))

    step("move has a motion", sum(1 for r in canon if r["motion"]))
    step("move has a handler address", sum(1 for r in canon if r["handler"]))
    step("handler resolves to a catalogue entry",
         sum(1 for r in canon if r["breakpoint"]))
    step("catalogue entry is kind = handler",
         sum(1 for r in canon if r["kind"] == "handler"))
    step("breakpoint is VERIFIED",
         sum(1 for r in canon if r["confidence"] == "verified"))
    step("move name confirmed by char-moves",
         sum(1 for r in canon if r["char_moves_name"]))
    step("move has at least one animation block",
         sum(1 for r in canon if r["anim"]))

    fell = {}
    for r in canon:
        if not r["anim"]:
            fell[r["anim_match"]] = fell.get(r["anim_match"], 0) + 1
    print("\n  animation misses by reason: %s"
          % ", ".join("%s=%d" % kv for kv in sorted(fell.items())))
    print("  anim-names blocks: %d total, %d claimed by a move, %d unclaimed"
          % (len(data["anim_blocks"]),
             len(data["anim_blocks"]) - len(data["anim_unclaimed"]),
             len(data["anim_unclaimed"])))

    by_conf: dict[str, int] = {}
    by_kind: dict[str, int] = {}
    for r in canon:
        by_conf[r["confidence"]] = by_conf.get(r["confidence"], 0) + 1
        by_kind[r["kind"]] = by_kind.get(r["kind"], 0) + 1
    print("  confidence: %s" % ", ".join("%s=%d" % kv for kv in sorted(by_conf.items())))
    print("  catalogue kind: %s" % ", ".join("%s=%d" % kv for kv in sorted(by_kind.items())))

    # Moves the character's own move list carries that this join cannot reach.
    gaps = []
    for cid in sorted(data["characters"]):
        c = data["characters"][cid]
        if c["canonical"] != cid:
            continue
        cm = data["char_moves"].get(c["module"], {})
        have = {r["value"] for r in canon if r["char_id"] == cid}
        for v in sorted(set(cm) - have):
            gaps.append("%s 0x%02X %s" % (c["prefix"], v, cm[v][0]["name"]))
    print("\n  char-moves entries with no ROM handler cited, so unjoinable: %d"
          % len(gaps))
    for g in gaps:
        print("      " + g)

    print("\nPER-CHARACTER COVERAGE\n")
    print(coverage_table(data))

    if data["problems"]:
        print("\nDISAGREEMENTS BETWEEN SOURCES (%d)" % len(data["problems"]))
        for p in data["problems"]:
            print("  " + p)

    named = [r for r in canon if r["anim"]]
    if named:
        print("\nMOVES WITH ANIMATION (all of them -- the list is short on purpose)")
        for r in named:
            strengths = [a["strength"] or "-" for a in r["anim"]]
            print("  %-3s 0x%02X %-22s %-8s %2d blocks  strengths %s"
                  % (r["prefix"], r["value"], r["name"], r["anim_match"],
                     len(r["anim"]), ",".join(strengths)))

    misses = [r for r in canon if not r["anim"] and r["anim_match"] != "no-source"]
    if misses:
        print("\nMOVES ON AN ANNOTATED CHARACTER WITH NO ANIMATION MATCH")
        for r in misses:
            near = ", ".join("%+d %s" % t for t in r["anim_rejected"][:3])
            print("  %-3s 0x%02X %-22s %-10s near: %s"
                  % (r["prefix"], r["value"], r["name"], r["anim_match"], near or "-"))


# ---------------------------------------------------------------------------
# the Lua module
# ---------------------------------------------------------------------------

HEADER = '''--[[
  THE MOVE JOIN: character -> move -> {breakpoint, animation, input motion}.
  GENERATED FILE -- do not edit by hand. Regenerate with:

      python3 tools/move_index.py --write
      python3 tools/move_index.py --check    # audits this file against its sources

  WHAT THIS IS FOR. Four committed datasets describe the same moves and each
  keys differently -- numeric char_id, two-letter prefix, char-moves file
  basename; move value, ROM address, animation label -- so they only met in a
  human's head. This carries the BRIDGES between those keys and nothing else.

  IT DELIBERATELY DOES NOT COPY ITS SOURCES. Names, motions, handler
  addresses, verification state and animation addresses are all resolved at
  load time from the modules that own them:

      scripts/state/input-checks.lua       motion + handler, per char_id/move
      scripts/core/breakpoints.lua         handler address -> catalogue entry
      scripts/state/char-moves/*.lua       move name, isEX, isReversalMove
      scripts/state/anim-names.lua         animation label for a block address
      scripts/state/anim-{index,attacks,throw,projectile}.lua   index -> address

  A hand-written char_id table shipped here once with Demitri and Morrigan
  inverted, and a whole run armed one character's breakpoints while driving
  the other's inputs. That is what copying costs, so this stores keys.

  *** STRENGTH IS A PARAMETER OF A MOVE, NEVER A KEY. *** [ROM] The
  special-attempt index is the HANDLER, and L/M/H and ES share one entry;
  strength is resolved inside the handler by CHAR_SPCL_StrengthAllocation
  (0x02904A / 0x029062). There is no "Soul Fist -> Heavy" row in the game and
  there is none here. Strength appears only on the ANIMATION side, as the
  `strength` field of a block -- Demitri's LP_/MP_/HP_/ES_Chaos_Flare are four
  blocks of ONE move.

  *** EVERY ROW CARRIES A CONFIDENCE, AND YOU CANNOT GET AN ADDRESS WITHOUT
  IT. *** %(nverified)d of %(nrows)d joined moves rest on a breakpoint that has actually
  been watched firing; the rest are inferred from a Ghidra label. Browsing an
  inferred address is fine. Arming one as "if Anakaris does this, then that"
  is not -- a wrong address there fires on the wrong thing, silently. So
  MoveIndex.trigger() refuses anything outside the confidence set you pass and
  returns the reason instead of an address.

  COVERAGE IS UNEVEN AND THAT IS NOT A BUG. anim-names.lua covers %(nanimchar)s
  ONLY, so every animation row here is that character's. Per-character
  denominators are in docs/move-index.md; the generator prints them.
]]

local MoveIndex = {}
'''


def lua_str(s) -> str:
    return "nil" if s is None else '"%s"' % s


def emit(data: dict) -> str:
    rows = data["rows"]
    canon = [r for r in rows
             if data["characters"][r["char_id"]]["canonical"] == r["char_id"]]
    anim_chars = sorted({b["char"] for b in data["anim_blocks"]})

    out = [HEADER % {
        "nrows": len(canon),
        "nverified": sum(1 for r in canon if r["confidence"] == "verified"),
        "nanimchar": "/".join(anim_chars),
    }]

    cov = coverage_rows(data)
    out.append("""
MoveIndex.meta = {
  generated_by = "tools/move_index.py",
  -- Denominators, so a partial join can never read as a complete one.
  rows = %d,                 -- (character, move) pairs, canonical char_ids only
  alias_rows = %d,           -- the same moves again under a mirrored char_id
  characters = %d,           -- canonical characters
  char_ids = %d,             -- CHARACTERS entries, mirrors included
  with_motion = %d,
  with_handler = %d,
  catalogued = %d,
  verified = %d,
  with_animation = %d,
  anim_blocks_total = %d,
  anim_blocks_claimed = %d,
  anim_characters = { %s },
}
""" % (len(canon), len(rows) - len(canon), len(cov), len(data["characters"]),
       sum(1 for r in canon if r["motion"]),
       sum(1 for r in canon if r["handler"]),
       sum(1 for r in canon if r["breakpoint"]),
       sum(1 for r in canon if r["confidence"] == "verified"),
       sum(1 for r in canon if r["anim"]),
       len(data["anim_blocks"]),
       len(data["anim_blocks"]) - len(data["anim_unclaimed"]),
       ", ".join('"%s"' % c for c in anim_chars)))

    out.append("""
--[[ char_id -> the other two character keys.

  `prefix` is DERIVED, not transcribed: every handler this char_id's moves
  reach is looked up in the breakpoint catalogue and its `char` field
  collected. All %d char_ids come back unanimous, which is what makes this a
  bridge rather than a guess -- a split would be a finding, and --check fails
  on one.

  `canonical` is the low char_id for characters the dispatch table lists
  twice (0x10..0x1F mirror 0x00..0x0F, with exceptions). It is derived by
  comparing move sets and handler addresses, not by assuming the +0x10 rule.

  `moves` is the char-moves module, reached through charMoves.lua's own
  moves_lookup -- which keys on character NAME, so this is the missing
  char_id -> file step.
]]
MoveIndex.CHARACTERS = {
""" % len(data["characters"]))
    for cid in sorted(data["characters"]):
        c = data["characters"][cid]
        out.append('  [0x%02X] = { prefix = %s, name = %s, moves = %s, canonical = 0x%02X },\n'
                   % (cid, lua_str(c["prefix"]), lua_str(c["name"]),
                      lua_str(c["module"]), c["canonical"]))
    out.append("}\n")

    out.append("""
--[[ prefix -> move value -> the animation blocks that move owns.

  `addr` is the KEY into anim-names.lua (which owns the label and the frame
  data) and, where the block is reachable by index, `tbl`/`index` are the
  table and index a picker would click. A block present here with tbl = nil
  is one that no per-character animation table reaches by index -- %d of the
  %d annotated blocks are like that, and they are carried rather than dropped.

  `strength` is LP/MP/HP/LK/MK/HK/ES or nil. It is a PROPERTY of the block,
  never a key: one handler serves all of them.

  `match` records HOW the block was attached to the move -- "exact" when the
  label's name tokens equal the move name's, "token" when the move name is a
  superset. Nothing else is joined; a move whose best candidate scored below
  that is left with no animation and listed by the generator, because a
  plausible wrong animation in a picker is worse than an empty one.
]]
MoveIndex.MOVE_ANIM = {
""" % (sum(1 for r in rows for a in r["anim"] if not a["where"]),
       len(data["anim_blocks"])))
    by_prefix: dict[str, list] = {}
    for r in canon:
        if r["anim"]:
            by_prefix.setdefault(r["prefix"], []).append(r)
    for pref in sorted(by_prefix):
        out.append('  ["%s"] = {\n' % pref)
        for r in sorted(by_prefix[pref], key=lambda x: x["value"]):
            out.append('    [0x%02X] = { match = "%s", blocks = {\n'
                       % (r["value"], r["anim_match"]))
            for a in r["anim"]:
                w = a["where"][0] if a["where"] else (None, None)
                out.append('      { addr = 0x%06X, strength = %s, tbl = %s, index = %s },\n'
                           % (a["addr"], lua_str(a["strength"]),
                              lua_str(w[0]), "nil" if w[1] is None else str(w[1])))
            out.append("    } },  -- %s\n" % r["name"])
        out.append("  },\n")
    out.append("}\n")

    out.append(r'''
-- ---------------------------------------------------------------------
-- The sources this joins. Required lazily so a spec can stub one, and so
-- requiring MoveIndex never costs more than the query being asked.
-- ---------------------------------------------------------------------

local InputChecks = require 'scripts.state.input-checks'
local Breakpoints = require 'scripts.core.breakpoints'
local AnimNames   = require 'scripts.state.anim-names'
local ANIM_TABLE  = {
  index      = require 'scripts.state.anim-index',
  attacks    = require 'scripts.state.anim-attacks',
  throw      = require 'scripts.state.anim-throw',
  projectile = require 'scripts.state.anim-projectile',
}

local block_by_addr = {}
for _, b in ipairs(AnimNames.BLOCKS or {}) do
  if block_by_addr[b.addr] == nil then block_by_addr[b.addr] = b end
end

local moves_cache = {}
local function moves_module(path)
  if path == nil then return nil end
  if moves_cache[path] == nil then moves_cache[path] = require(path) end
  return moves_cache[path]
end

-- The char-moves row for one move value, or nil. char-moves is a LIST keyed by
-- a `value` field, not a map, and anakaris.lua uses 0x1C twice -- so this
-- returns the first match and never assumes uniqueness.
local function char_moves_row(path, value)
  local t = moves_module(path)
  if not t then return nil end
  for _, m in ipairs(t) do
    if m.value == value then return m end
  end
  return nil
end

-- ---------------------------------------------------------------------
-- Characters
-- ---------------------------------------------------------------------

-- Accepts a char_id (number) or a two-letter prefix (string). Returns the
-- CHARACTERS row plus the char_id it resolved to, or nil.
local function resolve_char(who)
  if type(who) == "number" then
    local c = MoveIndex.CHARACTERS[who]
    return c, who
  end
  if type(who) == "string" then
    local best, best_id
    for cid, c in pairs(MoveIndex.CHARACTERS) do
      if c.prefix == who and c.canonical == cid then return c, cid end
      if c.prefix == who and (best_id == nil or cid < best_id) then
        best, best_id = c, cid
      end
    end
    return best, best_id
  end
  return nil
end

function MoveIndex.character(who)
  local c, cid = resolve_char(who)
  if not c then return nil end
  return { char_id = cid, prefix = c.prefix, name = c.name,
           canonical = c.canonical, moves = c.moves }
end

-- Every character the join covers, canonical ids only, in char_id order.
function MoveIndex.characters()
  local out = {}
  for cid, c in pairs(MoveIndex.CHARACTERS) do
    if c.canonical == cid then
      out[#out + 1] = { char_id = cid, prefix = c.prefix, name = c.name,
                        canonical = cid, moves = c.moves }
    end
  end
  table.sort(out, function(a, b) return a.char_id < b.char_id end)
  return out
end

-- ---------------------------------------------------------------------
-- Moves
-- ---------------------------------------------------------------------

--[[ One joined row, assembled from the modules that own each field.

  `confidence` is the field a consumer must not be able to skip:

    verified     the handler was watched firing for this move and no other
    unverified   inferred from its Ghidra label; nothing has watched it
    ambiguous    it fired in a leg that was not its own
    disproved    it fired when the move was NOT performed
    uncatalogued the catalogue carries no entry for this address at all

  Only `verified` means the address is known to be this move's initiation
  event. -> docs/move-breakpoints.md
]]
local function build_row(cid, value)
  local c = MoveIndex.CHARACTERS[cid]
  if not c then return nil end
  local ic = InputChecks.for_move(cid, value)
  if not ic then return nil end

  local bp = Breakpoints.at(ic.handler)
  local confidence
  if bp == nil then
    confidence = "uncatalogued"
  elseif bp.verified then
    confidence = "verified"
  elseif bp.result then
    confidence = bp.result
  else
    confidence = "unverified"
  end

  local cm = char_moves_row(c.moves, value)
  local anim = MoveIndex.animation(c.prefix, value)

  return {
    char_id = cid, prefix = c.prefix, character = c.name,
    value = value,
    name = cm and cm.name or nil,
    is_ex = cm and cm.isEX == true or false,
    is_reversal = cm and cm.isReversalMove == true or false,
    conditions = cm and cm.conditions or nil,
    motion = ic.motion, display = ic.display,
    handler = ic.handler,
    breakpoint = bp and bp.name or nil,
    kind = bp and bp.kind or nil,
    confidence = confidence,
    anim = anim,
  }
end

-- Every move a character has, in move-value order.
-- Workflow: "what moves does Anakaris have, and what fires when he does one".
function MoveIndex.moves(who)
  local _, cid = resolve_char(who)
  if cid == nil then return {} end
  local rows = InputChecks.MOVE_MOTION[cid]
  if not rows then return {} end
  local values = {}
  for v in pairs(rows) do values[#values + 1] = v end
  table.sort(values)
  local out = {}
  for _, v in ipairs(values) do
    local r = build_row(cid, v)
    if r then out[#out + 1] = r end
  end
  return out
end

-- One move. Workflow: "if Anakaris does move M, then ...".
function MoveIndex.move(who, value)
  local _, cid = resolve_char(who)
  if cid == nil then return nil end
  return build_row(cid, value)
end

-- ---------------------------------------------------------------------
-- Animation
-- ---------------------------------------------------------------------

--[[ The animation blocks a move owns, each resolved through anim-names.lua.

  Returns nil when the move has none -- which is the common case, and honest:
  anim-names.lua covers one character. `strength` is a property of the BLOCK.
]]
function MoveIndex.animation(prefix, value)
  local per = MoveIndex.MOVE_ANIM[prefix]
  local e = per and per[value]
  if not e then return nil end
  local out = { match = e.match, blocks = {} }
  for _, b in ipairs(e.blocks) do
    local block = block_by_addr[b.addr]
    out.blocks[#out.blocks + 1] = {
      addr = b.addr, strength = b.strength, tbl = b.tbl, index = b.index,
      label = block and block.label or nil,
      frames = block and block.frames or nil,
    }
  end
  return out
end

--[[ The reverse direction, for a picker: the user clicked index N of one of a
  character's animation tables -- what move is that, and what would go into a
  macro?

  `tbl` is "index" | "attacks" | "throw" | "projectile" (the four tables
  anim-{index,attacks,throw,projectile}.lua carry). Returns nil when the index
  is out of range, when nothing names that block, or when no move claims it --
  three different answers, so `reason` says which.
]]
function MoveIndex.at_animation(prefix, tbl, index)
  local t = ANIM_TABLE[tbl]
  local per = t and t.BY_CHAR and t.BY_CHAR[prefix]
  if not per then return nil, "no such table for this character" end
  local addr = per.addrs and per.addrs[index + 1]
  if not addr then return nil, "index out of range" end

  local block = block_by_addr[addr]
  local claim, strength
  for value, e in pairs(MoveIndex.MOVE_ANIM[prefix] or {}) do
    for _, b in ipairs(e.blocks) do
      if b.addr == addr then claim, strength = value, b.strength end
    end
  end

  if claim == nil then
    return { addr = addr, label = block and block.label or nil, move = nil },
           block and "block is named but no move claims it"
            or "no annotation names this block"
  end

  local _, cid = resolve_char(prefix)
  local row = build_row(cid, claim)
  return { addr = addr, label = block and block.label or nil,
           strength = strength, move = row }, nil
end

-- ---------------------------------------------------------------------
-- Arming, which is where a wrong address costs the most
-- ---------------------------------------------------------------------

--[[ The address to arm for "if <character> does <move>, then ..." -- and the
  confidence it rests on, which cannot be dropped on the floor.

  Returns  address, row        when the move's confidence is accepted
           nil, reason, row    when it is not

  `accept` is a set of confidence names and DEFAULTS TO `{verified = true}`.
  That default fails for almost the whole cast today (5 of 585 catalogue
  entries have been watched firing), and that is the intended behaviour: a trigger
  built on an inferred address fires on the wrong thing silently, so opting
  into one has to be written down at the call site.

      local addr = MoveIndex.trigger("AN", 0x00)                       -- nil
      local addr = MoveIndex.trigger("AN", 0x00, {unverified = true})  -- 0x03B910
]]
function MoveIndex.trigger(who, value, accept)
  local row = MoveIndex.move(who, value)
  if not row then return nil, "no such move" end
  accept = accept or { verified = true }
  if not accept[row.confidence] then
    return nil, string.format(
      "%s is %s -- pass accept = {%s = true} to arm it anyway",
      row.breakpoint or string.format("0x%06X", row.handler),
      row.confidence, row.confidence), row
  end
  return row.handler, row
end

return MoveIndex
''')
    return "".join(out)


# ---------------------------------------------------------------------------
# gates
# ---------------------------------------------------------------------------

def check(data: dict) -> int:
    fails = []

    def gate(name, ok, got):
        print("  %-4s %-56s %s" % ("ok" if ok else "FAIL", name, got))
        if not ok:
            fails.append(name)

    rows = data["rows"]
    canon = [r for r in rows
             if data["characters"][r["char_id"]]["canonical"] == r["char_id"]]

    # Parser gates first. Every one of these guards a SILENT drop -- the
    # failure where the join looks clean because the rows it could not read
    # never appeared. The catalogue one is not hypothetical: a regex that
    # stopped at `verified = X}` dropped exactly the five rows carrying a
    # verification result, and every handler then read as uncatalogued.
    gate("input-checks MOVE_MOTION parsed with no leftover lines",
         data["mm_unparsed"] == 0, "%d unparsed" % data["mm_unparsed"])
    gate("catalogue rows parsed == its own meta.count",
         data["catalog_parsed"] == data["catalog_declared"],
         "%d parsed, %d declared" % (data["catalog_parsed"], data["catalog_declared"]))
    gate("every char-moves module was read",
         len(data["char_moves"]) == 15, "%d modules" % len(data["char_moves"]))

    # The bridge itself.
    split = [cid for cid, c in data["characters"].items() if len(c["prefix_tally"]) > 1]
    gate("no char_id's handlers span two catalogue prefixes",
         not split, "%d split: %s" % (len(split), ["0x%02X" % c for c in split]))
    gate("every char_id resolved a prefix, a name and a moves module",
         all(c["prefix"] and c["name"] and c["module"]
             for c in data["characters"].values()),
         "%d of %d complete"
         % (sum(1 for c in data["characters"].values()
                if c["prefix"] and c["name"] and c["module"]),
            len(data["characters"])))

    # Join coverage, stated as numbers so a regression is visible rather than
    # merely passing. These are the current measured values; a change here is
    # a real change in one of the sources and should be looked at, not bumped.
    gate("every joined move has a handler address",
         all(r["handler"] for r in canon), "%d rows" % len(canon))
    gate("every handler resolves to a catalogue entry",
         all(r["breakpoint"] for r in canon),
         "%d of %d" % (sum(1 for r in canon if r["breakpoint"]), len(canon)))
    gate("no joined row keys on an _Attempt entry",
         not any(r["kind"] == "attempt" for r in canon),
         "%d attempt-kind rows" % sum(1 for r in canon if r["kind"] == "attempt"))

    # char-moves and input-checks must agree on a move's NAME. input-checks
    # carries it only in a trailing comment, so this is the check that the
    # comment is still true.
    disagree = [p for p in data["problems"] if "input-checks says" in p]
    gate("input-checks' move-name comments match char-moves",
         not disagree, "%d disagreements" % len(disagree))

    # Animation side: every block the join attached must exist in anim-names,
    # and every (tbl, index) must point back at the same address. Two-way, so a
    # stale index cannot pass by being merely present.
    names = {b["addr"] for b in data["anim_blocks"]}
    bad_addr = [a["addr"] for r in rows for a in r["anim"] if a["addr"] not in names]
    gate("every joined animation block exists in anim-names.lua",
         not bad_addr, "%d unknown" % len(bad_addr))

    bad_idx = []
    for r in rows:
        for a in r["anim"]:
            for tname, idx in a["where"]:
                if data["anim_tables"][tname][r["prefix"]][idx] != a["addr"]:
                    bad_idx.append((r["prefix"], tname, idx))
    gate("every (table, index) points back at its own block address",
         not bad_idx, "%d mismatched" % len(bad_idx))

    # A move must not claim two blocks that are indistinguishable -- same
    # strength, same table, same variant tag -- because that is what merging
    # two different moves' animations under one row looks like.
    #
    # The three parts of that key are all load-bearing, measured 2026-08-06:
    #   strength  LP/MP/HP/ES_Chaos_Flare are four blocks of ONE move
    #   variant   ES_Demon_Cradle and ES_Demon_Cradle_2 are two halves of one
    #   tbl       anim-names.lua gives the PROJECTILE its move's label, so
    #             LP_Chaos_Flare exists twice -- 0x12E51A (8 frames, Attacks)
    #             and 0x1333D4 (20 frames, Projectile). Same label, different
    #             table, and the table is the only thing that tells them apart.
    dup = []
    for r in rows:
        seen = set()
        for a in r["anim"]:
            k = (a["strength"], a["variant"],
                 a["where"][0][0] if a["where"] else None)
            if k in seen:
                dup.append((r["prefix"], r["name"], k))
            seen.add(k)
    gate("no move claims two indistinguishable blocks",
         not dup, "%d duplicates: %s" % (len(dup), dup[:3]))

    # And no block may be claimed by two different moves.
    owner = {}
    shared = []
    for r in rows:
        if data["characters"][r["char_id"]]["canonical"] != r["char_id"]:
            continue
        for a in r["anim"]:
            k = (r["prefix"], a["addr"])
            if k in owner and owner[k] != r["value"]:
                shared.append((r["prefix"], a["label"], owner[k], r["value"]))
            owner[k] = r["value"]
    gate("no animation block is claimed by two moves",
         not shared, "%d shared: %s" % (len(shared), shared[:3]))

    # The committed copy must match, or this tool documents a file nobody
    # regenerated.
    want = emit(data)
    have = OUT.read_text() if OUT.exists() else ""
    gate("scripts/state/move-index.lua is up to date",
         want == have, "in sync" if want == have else "STALE -- run --write")

    if fails:
        print("\n%d gate(s) failed" % len(fails))
        return 1
    print("\nOK  %d moves over %d characters, %d verified, %d with animation, "
          "%d anim blocks unclaimed"
          % (len(canon), len(coverage_rows(data)),
             sum(1 for r in canon if r["confidence"] == "verified"),
             sum(1 for r in canon if r["anim"]), len(data["anim_unclaimed"])))
    return 0


def main() -> int:
    p = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--write", action="store_true",
                   help="regenerate scripts/state/move-index.lua")
    p.add_argument("--check", action="store_true", help="gates, exit 1 on failure")
    p.add_argument("--coverage", action="store_true",
                   help="just the per-character coverage table, as markdown")
    p.add_argument("--json", metavar="FILE")
    a = p.parse_args()

    data = build()

    if a.coverage:
        print(coverage_table(data))
        return 0
    if a.json:
        Path(a.json).write_text(json.dumps({
            "characters": {"0x%02X" % k: v for k, v in data["characters"].items()},
            "rows": data["rows"],
            "coverage": coverage_rows(data),
            "anim_unclaimed": data["anim_unclaimed"],
            "problems": data["problems"],
        }, indent=1))
        print("wrote %s" % a.json)
        return 0
    if a.write:
        OUT.write_text(emit(data))
        print("wrote %s" % OUT)
    if a.check:
        return check(data)
    if not a.write:
        report(data)
    return 0


if __name__ == "__main__":
    sys.exit(main())
