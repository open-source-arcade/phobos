#!/usr/bin/env python3
"""Resolve CPS2 jump tables, which Ghidra's analyzer does not understand.

WHY THIS EXISTS
    Ghidra mis-analyses both of VSAV's dispatch idioms. For the second it
    decides the program has a global jump table, marks the data as pointers,
    and makes a mess (MBD, 2023-12-16). The practical consequence for us is
    that a jump-table TARGET has no xrefs at all: the table stores
    self-relative 16-bit offsets, so the target address never appears
    literally anywhere in the image.

    That is not a theoretical gap. Trying to find what invokes
    `0x025FBA RecoverFromHitstun` -- the routine that ends block/hit stun --
    a scan of the entire true image below 0x100000 for jsr.l/jmp.l/bsr.w/bsr.b
    found ZERO callers, and the search was abandoned as a dead end. It is
    reached through pattern 1 below.

THE TWO PATTERNS

  1. PC-relative offset table (this file resolves it):

        move.b  (d16,A6),D0
        move.w  (d8,PC,D0.w),D1      ; D1 = 16-bit SIGNED offset from table
        jmp     (d8,PC,D1.w)         ; target = table_base + D1

     Both the `move.w` and the `jmp` name the SAME table base. Entries are
     signed 16-bit offsets relative to that base.

  2. Absolute pointer table (--pattern2 --resolve):

        move.b  0x382(A6),D0         ; CHAR_ID -- checked, not assumed
        lsl.w   #2,D0
        movea.l #imm32,A0
        movea.l (A0,D0.w),A0
        jmp     (A0)

     The one that confuses Ghidra worst -- it concludes the program has a
     global jump table and marks the data as pointers. Only 20 sites, and all
     of them are per-character handler tables in 0x0BDxxx/0x0BFxxx.

     THE ENTRY COUNT IS NOT 16. Reading 16 truncates exactly at the specials.
     The tables are 0x80 apart = 32 longwords, and ids 0x10..0x1B ALIAS to
     their base character's handler: Dark Gallon (0x12) -> Gallon's case_2,
     Oboro (0x18) -> Bishamon's case_8. That aliasing is the interesting part
     and a 16-row read hides it completely.

THE ADDRESSING TRAP, WHICH IS ALREADY DOCUMENTED AND STILL EASY TO GET WRONG
    The (d8,PC,Xn) brief extension word's displacement is the LOW 8 BITS,
    SIGNED -- not all 16. Reading 16 agrees by luck wherever the high byte is
    zero, which is most of the early image. See docs/dasm/WORKFLOW.md §4.
    The base is the address OF THE EXTENSION WORD, not of the opcode.

WHERE A TABLE ENDS
    Not guessed: the first entry whose target is ODD. A 68000 cannot execute
    at an odd address, so an odd target is past the end. This reproduces the
    independently-derived result for Status 1 -- 11 entries, with index 0x16
    landing on the odd address 0x0225A1 (docs/move-record-notes.md Phase 24).
    Targets outside the program image end it too.

    Run --selftest to check that invariant before trusting any output.

USAGE
    tools/jump_tables.py --selftest              # validate against Status 1
    tools/jump_tables.py --scan                  # every pattern-1 table
    tools/jump_tables.py --at 0x022456           # resolve one dispatch
    tools/jump_tables.py --find 0x025FBA         # which table reaches this?
    tools/jump_tables.py --pattern2              # locate pattern-2 sites
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ghidra_rom as G  # noqa: E402

IMAGE_LO, IMAGE_HI = 0x000000, 0x100000

# jmp (d8,PC,Xn) = 0x4EFB and jsr (d8,PC,Xn) = 0x4EBB.
# BOTH forms exist and the jsr one is NOT optional: Status1_2 (0x0237C6)
# dispatches Status 2 through `jsr 0x237d6(pc,d1.w)`, and scanning only for
# jmp made RecoverFromHitstun look unreachable by any means for an entire
# session. A calling dispatch also RETURNS, so its table entries are
# subroutines rather than tail-called states.
JMP_PCIDX = b"\x4e\xfb"
JSR_PCIDX = b"\x4e\xbb"
PCIDX_FORMS = (JMP_PCIDX, JSR_PCIDX)
# jmp (An) -- 0100 1110 1101 0nnn ; 0x4ED0..0x4ED7
JMP_AN = {0x4ED0 + n for n in range(8)}
# movea.l #imm32,An -- 0010 nnn 001 111 100 -> 0x207C | (n << 9)
MOVEA_IMM = {0x207C | (n << 9) for n in range(8)}


def s8(b: int) -> int:
    return b - 0x100 if b & 0x80 else b


def s16(v: int) -> int:
    return v - 0x10000 if v & 0x8000 else v


def load_image() -> bytes:
    # TRUE / decrypted image: we are reading INSTRUCTIONS. Using the data view
    # below 0x100000 returns different bytes entirely and would look plausible.
    # view="code": this scans for `jmp (d8,PC,Xn)` dispatch shapes,
    # i.e. instructions. The data view of this range is a different
    # image entirely and would yield nothing but false positives.
    return bytes(G.dump(IMAGE_LO, IMAGE_HI, view="code"))


def table_base_for_jmp(img: bytes, addr: int) -> int | None:
    """Table base for a `jmp`/`jsr (d8,PC,Xn)` at `addr`."""
    if img[addr : addr + 2] not in PCIDX_FORMS:
        return None
    ext_addr = addr + 2
    disp = s8(img[ext_addr + 1])
    return ext_addr + disp


def resolve_table(img: bytes, base: int, cap: int = 256) -> list[int]:
    """Entries are signed 16-bit offsets from `base`. Stops at the first odd
    or out-of-image target -- see WHERE A TABLE ENDS -- and then at the
    structural bound below.

    THE BOUND: a table cannot extend past its own nearest forward target. The
    entries are data and the target is code; they cannot occupy the same bytes.
    So the largest possible entry count is (min(forward target) - base) / 2.

    This replaces a hardcoded cap of 64, which was wrong in BOTH directions and
    silently so, because a truncated or padded table still resolves to plausible
    addresses rather than erroring:

      * UNDERCOUNT. The hit-type assigner at 0x02385C has 80 entries. Capped at
        64 it looked complete, and every hit type above 63 -- including 73, the
        one every knockdown measurement in this project used -- appeared to fall
        outside the table entirely.
      * OVERCOUNT. The sub-state dispatch at 0x0247FE reported 29 entries; the
        bound says 28. memory-map.lua had already recorded that all 28 even
        values 0..54 have writers and that "56 has no writer and aliases into
        another handler's body" -- that alias IS the 29th entry, and the bound
        removes it rather than leaving it to be explained in prose.

    `cap` remains as a runaway guard, not as the answer.
    """
    out: list[int] = []
    for i in range(cap):
        off_at = base + i * 2
        if off_at + 2 > len(img):
            break
        target = base + s16(int.from_bytes(img[off_at : off_at + 2], "big"))
        if target % 2 or not (IMAGE_LO <= target < IMAGE_HI):
            break
        out.append(target)

    forward = [t for t in out if t > base]
    if forward:
        limit = (min(forward) - base) // 2
        if limit < len(out):
            out = out[:limit]
    return out


# Largest gap we will accept between a table target and an address we claim
# lives inside it, when the target is the table's last entry and therefore has
# no natural end. Generous next to a real handler (the +0x140 cases run a few
# hundred bytes) and far short of the ROM.
MAX_HANDLER_SPAN = 0x1000


def find_dispatches(img: bytes) -> list[tuple[int, int]]:
    """(jmp_addr, table_base) for every pattern-1 dispatch."""
    found = []
    for form in PCIDX_FORMS:
        i = img.find(form)
        while i != -1:
            if i % 2 == 0:
                base = table_base_for_jmp(img, i)
                if base is not None and IMAGE_LO <= base < IMAGE_HI:
                    found.append((i, base))
            i = img.find(form, i + 2)
    return sorted(found)


# `move.b (d16,A6),Dn` -- 0001 nnn 000 101 110 -> 0x1028 | (n << 9)
MOVE_B_A6_DISP = {0x102E | (n << 9) for n in range(8)}


def index_is_char_id(img: bytes, site: int, window: int = 16) -> bool:
    """Is the index register loaded from CHAR_ID (player+0x382)?

    A DISCRIMINATOR, not a vibe (WORKFLOW.md §4). Without it, "these tables are
    indexed by character" is an assumption that happens to fit the sites looked
    at first -- which is the shape of nearly every retraction in this project.
    Requires a `move.b 0x382(a6),Dn` within a short window before the load.
    """
    for k in range(site - window, site, 2):
        if k < 0:
            continue
        if int.from_bytes(img[k : k + 2], "big") in MOVE_B_A6_DISP:
            if int.from_bytes(img[k + 2 : k + 4], "big") == 0x0382:
                return True
    return False


def find_pattern2(img: bytes) -> list[tuple[int, int, bool]]:
    """(site, imm32, index_is_char_id) for `movea.l #imm32,An` .. `jmp (An)`."""
    hits = []
    for i in range(0, len(img) - 12, 2):
        op = int.from_bytes(img[i : i + 2], "big")
        if op not in MOVEA_IMM:
            continue
        imm = int.from_bytes(img[i + 2 : i + 6], "big")
        if not (IMAGE_LO <= imm < 0x400000):
            continue
        # `jmp (An)` within a few instructions of the load.
        for j in range(i + 6, min(i + 18, len(img) - 2), 2):
            if int.from_bytes(img[j : j + 2], "big") in JMP_AN:
                hits.append((i, imm, index_is_char_id(img, i)))
                break
    return hits


def xrefs(img: bytes, want: int) -> list[tuple[int, str]]:
    """EVERY way control can reach `want`. Six forms, because missing one reads
    exactly like the target having no callers.

    That is not hypothetical: an earlier hand-rolled scan here covered bsr.b,
    bsr.w, jsr.l and jmp.l, found nothing for RecoverFromHitstun, and the lead
    was written off. It never checked the PC-RELATIVE forms, which are the
    68000's most ordinary way to call something nearby.
    """
    out: list[tuple[int, str]] = []

    # Absolute long: jsr $xxxxxxxx / jmp $xxxxxxxx
    for op, name in ((b"\x4e\xb9", "jsr.l"), (b"\x4e\xf9", "jmp.l")):
        pat = op + want.to_bytes(4, "big")
        i = img.find(pat)
        while i != -1:
            out.append((i, name))
            i = img.find(pat, i + 1)

    for i in range(0, len(img) - 6, 2):
        op = int.from_bytes(img[i : i + 2], "big")
        # bsr.b / bsr.w
        if (op >> 8) == 0x61:
            lo = op & 0xFF
            if lo == 0x00:
                d = s16(int.from_bytes(img[i + 2 : i + 4], "big"))
                if i + 2 + d == want:
                    out.append((i, "bsr.w"))
            elif lo != 0xFF:
                if i + 2 + s8(lo) == want:
                    out.append((i, "bsr.b"))
        # PC-relative: jsr (d16,PC) = 0x4EBA, jmp (d16,PC) = 0x4EFA.
        # Base is the EXTENSION WORD's address, i.e. i+2.
        elif op in (0x4EBA, 0x4EFA):
            d = s16(int.from_bytes(img[i + 2 : i + 4], "big"))
            if i + 2 + d == want:
                out.append((i, "jsr (d16,PC)" if op == 0x4EBA else "jmp (d16,PC)"))
    return out


def table_entry_bound(imm: int, all_bases: list[int]) -> int:
    """UPPER BOUND on entry count, from the gap to the next known table.

    Deliberately a bound and not a count. The gap only says where the next
    table WE FOUND begins -- an unfound table in between would make the real
    table shorter. Refusing to state a count we cannot bound is the rule that
    kept a projectile-record figure out of the wiki (WORKFLOW.md).

    Do NOT use 16. char_id runs past the 16 main slots -- game_memory.lua has
    Dark Gallon at 0x12 and Oboro at 0x18 -- so a 16-row read truncates exactly
    at the specials, which is where every previous generalisation in this
    project died.
    """
    later = [b for b in all_bases if b > imm]
    gap = (min(later) - imm) if later else 0x80
    return max(1, min(gap // 4, 32))


def roster() -> dict:
    """char_id -> name, PARSED from scripts/utilities/game_memory.lua.

    Not restated here. That file owns the mapping (CLAUDE.md), and a
    hand-written copy in this repo once had Demitri and Morrigan inverted,
    which armed one character's breakpoints while driving the other's inputs
    for a whole run.

    Caveat kept rather than resolved: char_id 0x0B is PHASE-DEPENDENT -- it is
    Random Select on the character-select screen and Zabel in a match, and
    game_memory.lua records the select-screen meaning. These tables are indexed
    in-match, so treat index 11 with suspicion rather than as a name.
    """
    src = Path(__file__).resolve().parent.parent / "scripts/utilities/game_memory.lua"
    names: dict[int, str] = {}
    for line in src.read_text().splitlines():
        line = line.strip()
        if line.startswith("[0x") and "=" in line:
            key, val = line.split("=", 1)
            try:
                idx = int(key.strip().strip("[]"), 16)
            except ValueError:
                continue
            name = val.strip().strip(",").strip('"')
            if name:
                names[idx] = name
    return names


ROSTER = roster()


def resolve_pattern2(imm: int, count: int = 16) -> list[int]:
    """Longword pointers out of a pattern-2 table.

    *** THESE TABLES ARE DATA, AND THEY LIVE BELOW 0x100000. *** They must be
    read through the DATA view, never the instruction view -- below 0x100000
    the two images differ in 1,044,428 of 1,048,576 bytes, and the wrong one
    returns plausible garbage rather than an error (CLAUDE.md, WORKFLOW.md §1).
    Every observed pattern-2 immediate so far is in 0x0BDxxx/0x0BFxxx, i.e.
    squarely inside that range, so this is the common case and not an edge one.

    16 entries by default: every table found so far is indexed by CHAR_ID
    (player+0x382), and the roster is 16.
    """
    raw = bytes(G.dump_data(imm, imm + count * 4))
    return [int.from_bytes(raw[i * 4 : i * 4 + 4], "big") for i in range(count)]


def emit_index(img: bytes, out: Path) -> dict:
    """Write the dispatch index other tools consume.

    A SIBLING FILE, regenerated, never committed -- the same shape as
    tools/rewrite_annotations_hw.py's vsavj-hw.json, and for the same reason.
    Ghidra was only ever the tool the original annotation effort happened to
    use (CLAUDE.md); resolving jump tables should not make it a standing
    dependency of everything downstream. Consumers read this JSON and need no
    ROM, no Ghidra and no disassembler.

    Shape:
      dispatches[]        {site, form, table, targets[]}
      xrefs{target_hex}   [{site, table, index}]   -- the reverse index, which
                          is the whole point: "who reaches X" is the question
                          that had no answer for a session.
    """
    dispatches, xrefs_idx = [], {}
    for site, base in find_dispatches(img):
        form = "jsr" if img[site : site + 2] == JSR_PCIDX else "jmp"
        targets = resolve_table(img, base)
        if not targets:
            continue
        dispatches.append({
            "site": f"{site:06X}", "form": form, "table": f"{base:06X}",
            "targets": [f"{t:06X}" for t in targets],
        })
        for i, t in enumerate(targets):
            xrefs_idx.setdefault(f"{t:06X}", []).append(
                {"site": f"{site:06X}", "form": form,
                 "table": f"{base:06X}", "index": i * 2})

    sites2 = find_pattern2(img)
    bases2 = sorted({imm for _, imm, _ in sites2})
    per_char = []
    for site, imm, by_char in sites2:
        rec = {"site": f"{site:06X}", "table": f"{imm:06X}",
               "char_id_indexed": by_char}
        if by_char:
            n = table_entry_bound(imm, bases2)
            ents = resolve_pattern2(imm, n)
            rec["entry_bound"] = n
            rec["targets"] = [f"{t:06X}" for t in ents]
            for i, t in enumerate(ents):
                xrefs_idx.setdefault(f"{t:06X}", []).append(
                    {"site": f"{site:06X}", "form": "char_table",
                     "table": f"{imm:06X}", "index": i})
        per_char.append(rec)

    doc = {
        "_generated_by": "tools/jump_tables.py --emit",
        "_note": ("Hardware addresses. Entry counts for pattern-2 are BOUNDS "
                  "(gap to the next known table), not confirmed lengths."),
        "dispatches": dispatches,
        "pattern2": per_char,
        "xrefs": xrefs_idx,
    }
    out.write_text(json.dumps(doc, indent=1))
    return doc


def annotations_dir() -> Path:
    """Locate the annotations directory by CONTENT, never a hardcoded path.

    Same rule as tools/annotations_xref.py and lemalta: these checkouts have
    been renamed and regrouped more than once and every hardcoded path broke.
    """
    env = os.environ.get("VSAV_ANNOTATIONS")
    if env:
        p = Path(env)
        return p if p.is_dir() else p.parent
    home = Path.home()
    for root in (home / "dev" / "anita", home / "dev"):
        if not root.is_dir():
            continue
        for cand in sorted(root.glob("*/annotations")):
            if (cand / "vsavj.json").exists() or (cand / "vsavj-hw.json").exists():
                return cand
    raise SystemExit("no annotations/ directory found; set $VSAV_ANNOTATIONS")


def annotations() -> dict:
    d = annotations_dir()
    for name in ("vsavj-hw.json", "vsavj.json"):
        p = d / name
        if p.exists():
            return json.load(open(p))
    return {}


def label_for(ann: dict, addr: int) -> str:
    e = ann.get(f"{addr:06X}")
    if e and e.get("label"):
        return e["label"]
    for back in range(0, 0x200, 2):
        e = ann.get(f"{addr - back:06X}")
        if e and e.get("label"):
            return f"{e['label']}+0x{back:X}"
    return ""


def selftest(img: bytes) -> int:
    """The invariant must be shown to fail, not just to pass."""
    ok = True
    base = table_base_for_jmp(img, 0x022456)
    if base != 0x02245A:
        print(f"FAIL: Status 1 table base {base and hex(base)} != 0x02245A")
        ok = False
    entries = resolve_table(img, 0x02245A)
    if len(entries) != 11:
        print(f"FAIL: Status 1 resolved {len(entries)} entries, expected 11")
        ok = False
    else:
        print(f"ok  Status 1 table at 0x02245A -> 11 entries (independently "
              f"derived in Phase 24)")
    # The terminator must be the documented odd address, or the stop rule is
    # coincidence rather than a rule.
    twelfth = 0x02245A + s16(int.from_bytes(img[0x02245A + 22 : 0x02245A + 24], "big"))
    if twelfth % 2 == 0:
        print(f"FAIL: entry 12 is 0x{twelfth:06X}, even -- the stop rule did not fire")
        ok = False
    else:
        print(f"ok  entry 12 resolves to odd 0x{twelfth:06X}, terminating the table")
    # Reading the displacement as 16 bits instead of 8 must give a DIFFERENT,
    # wrong answer somewhere -- otherwise the trap is untested here.
    wrong = 0x022458 + int.from_bytes(img[0x022458 : 0x022458 + 2], "big")
    print(f"{'ok ' if wrong != 0x02245A else 'FAIL'} 16-bit misread gives "
          f"0x{wrong:06X}, not 0x02245A -- the low-8-bits rule is load-bearing")
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--scan", action="store_true")
    ap.add_argument("--at")
    ap.add_argument("--find")
    ap.add_argument("--pattern2", action="store_true")
    ap.add_argument("--emit", action="store_true",
                    help="write the dispatch index next to the annotations")
    ap.add_argument("--resolve", action="store_true",
                    help="with --pattern2: read the per-character pointer table (DATA view)")
    ap.add_argument("--cap", type=int, default=64)
    a = ap.parse_args()

    img = load_image()
    ann = annotations()

    if a.emit:
        out = annotations_dir() / "vsavj-dispatch.json"
        doc = emit_index(img, out)
        print(f"wrote {out}")
        print(f"  {len(doc['dispatches'])} pattern-1 dispatches")
        print(f"  {len(doc['pattern2'])} pattern-2 sites")
        print(f"  {len(doc['xrefs'])} distinct targets indexed")
        return 0

    if a.selftest:
        return selftest(img)

    if a.at:
        addr = int(a.at, 16)
        base = table_base_for_jmp(img, addr)
        if base is None:
            print(f"0x{addr:06X} is not a `jmp (d8,PC,Xn)`")
            return 1
        print(f"dispatch 0x{addr:06X} -> table 0x{base:06X}")
        for i, t in enumerate(resolve_table(img, base, a.cap)):
            print(f"  [{i*2:#04x}] 0x{t:06X}  {label_for(ann, t)}")
        return 0

    if a.find:
        want = int(a.find, 16)
        hits = 0

        for at, kind in xrefs(img, want):
            hits += 1
            print(f"0x{at:06X}  {kind:<14} {label_for(ann, at)}")

        for jmp_at, base in find_dispatches(img):
            for i, t in enumerate(resolve_table(img, base, a.cap)):
                if t == want:
                    hits += 1
                    print(f"0x{want:06X} is entry [{i*2:#04x}] of the table at "
                          f"0x{base:06X}, dispatched by jmp at 0x{jmp_at:06X}"
                          f"  {label_for(ann, jmp_at)}")

        sites = find_pattern2(img)
        bases = sorted({imm for _, imm, _ in sites})
        for site, imm, by_char in sites:
            if not by_char:
                continue
            n = table_entry_bound(imm, bases)
            for i, t in enumerate(resolve_pattern2(imm, n)):
                if t == want:
                    hits += 1
                    who = ROSTER.get(i, f"id 0x{i:02X}")
                    print(f"0x{want:06X} is the {who} entry of the "
                          f"per-character table at 0x{imm:06X}, "
                          f"dispatched at 0x{site:06X}  {label_for(ann, site)}")

        if not hits:
            # NOT A TABLE TARGET IS NOT THE SAME AS NOT IN A HANDLER, and the
            # bare "no entry" reads as the latter. Chasing what increments the
            # pursuit counter at 0x024E84, this printed "no entry" for an
            # address sitting 0x28 bytes inside case_5 of the +0x140 dispatch --
            # true, useless, and easy to read as "nothing dispatches here".
            #
            # So fall back to CONTAINMENT: the nearest table entry at or below
            # the address, bounded by the next entry, which is the handler the
            # address actually lives in.
            best = None   # (target, index, base, jmp_at, end)
            for jmp_at, base in find_dispatches(img):
                targets = resolve_table(img, base, a.cap)
                ordered = sorted(set(targets))
                for i, t in enumerate(targets):
                    if t <= want:
                        nxt = next((u for u in ordered if u > t), None)
                        if nxt is not None and want >= nxt:
                            continue
                        # The LAST entry of a table has no next target, so its
                        # "handler" would otherwise run to the end of the ROM
                        # and swallow any address above it. Without this bound
                        # the fallback can never answer "nowhere": 0x3FFFF0
                        # was reported as living 0x31CF4A bytes inside a
                        # handler, which is a fabricated answer, not a weak one.
                        if nxt is None and want - t > MAX_HANDLER_SPAN:
                            continue
                        if best is None or t > best[0]:
                            best = (t, i, base, jmp_at, nxt)
            if best is None:
                print(f"0x{want:06X}: no xref, no pattern-1 entry, "
                      f"no pattern-2 entry, and inside no known handler")
            else:
                t, i, base, jmp_at, nxt = best
                end = f"0x{nxt:06X}" if nxt else "end"
                print(f"0x{want:06X} is INSIDE entry [{i*2:#04x}] of the table "
                      f"at 0x{base:06X} (handler 0x{t:06X}..{end}, "
                      f"+0x{want - t:X}), dispatched by jmp at 0x{jmp_at:06X}"
                      f"  {label_for(ann, jmp_at)}")
                print(f"  the dispatch index [{i*2:#04x}] is the switch value, "
                      f"not the ordinal -- entry {i} of the table")
        return 0

    if a.pattern2:
        sites = find_pattern2(img)
        bases = sorted({imm for _, imm, _ in sites})
        for site, imm, by_char in sites:
            flag = "char_id-indexed" if by_char else "INDEX UNVERIFIED"
            print(f"0x{site:06X}  movea.l #0x{imm:06X},An ... jmp (An)   "
                  f"[{flag}]  {label_for(ann, site)}")
            if a.resolve:
                if not by_char:
                    print("     skipped: index register is not loaded from CHAR_ID,"
                          " so a per-character read would be a guess")
                    continue
                n = table_entry_bound(imm, bases)
                print(f"     up to {n} entries (bounded by the gap to the next"
                      f" known table, NOT a confirmed count)")
                for i, t in enumerate(resolve_pattern2(imm, n)):
                    ok = IMAGE_LO <= t < 0x400000 and t % 2 == 0
                    name = ROSTER.get(i, "")
                    tag = name if name else f"id 0x{i:02X} (unnamed)"
                    print(f"     {tag:<22} 0x{t:06X}"
                          f"{'' if ok else '  <- implausible, likely past the end'}"
                          f"  {label_for(ann, t) if ok else ''}")
        return 0

    if a.scan:
        d = find_dispatches(img)
        print(f"{len(d)} pattern-1 dispatches")
        for jmp_at, base in d:
            ents = resolve_table(img, base, a.cap)
            print(f"  jmp 0x{jmp_at:06X}  table 0x{base:06X}  "
                  f"{len(ents):3} entries  {label_for(ann, jmp_at)}")
        return 0

    ap.print_help()
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
