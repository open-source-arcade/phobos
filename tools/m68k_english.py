#!/usr/bin/env python3
"""Translate Motorola 68000 assembly from the VSAV program ROM into English.

    tools/m68k_english.py 0x0282B8                 # annotated listing
    tools/m68k_english.py 0x0282B8 --json out.json # machine-readable
    tools/m68k_english.py 0x0282B8 --emit-r2 x.r2  # annotate r2 itself

WHAT THIS IS
    A pipeline, not a paraphraser. Four stages, each of which can be audited:

      bytes -> disassembly -> symbol resolution -> idiom recognition -> prose

    Stage 3 is the product. `MOVE.W (d16,A4),D0` is worthless on its own; what
    a reverse engineer wants is "read the player's graphics bank". That needs
    the RAM map, the 16,453 Ghidra annotations, and the player-struct field
    table -- all of which this project already has, in three different address
    conventions. tools/m68k_symbols.py owns the merge.

WHY IT REFUSES TO GUESS
    The failure mode of an English rendering is that it launders a guess into
    a fact. This project has already paid for that once: `0x03D664 ->
    player+0x44` was concluded because a `MOVE.W ...,(d16,A4)` displacement
    was READ AS a player-struct offset -- but A4 is not the player base (A6
    is), and the annotations describe A4 as holding a graphics RAM bank
    allocation. The conclusion is still tagged [REOPENED], not [WRONG]: the
    refutation was itself premature.

    So this tool NEVER assumes an address register's base. It infers one per
    function from how the register is actually used, scores the hypothesis
    against the known RAM map, and reports the score. A register it cannot
    place is rendered `(a4 + 0x44)` with the base marked unknown -- not as a
    field name. Every name carries an evidence level from evidence.lua and a
    `why` string naming its source.

THE TWO IMAGES
    Disassembly reads program-image-true.bin (CPS2 decrypts INSTRUCTION
    FETCHES only). Data tables below 0x100000 must be read from
    program-image-data.bin instead -- 1,044,428 of the first 1,048,576 bytes
    differ. `--data-tables` follows PC-relative tables using the right one.
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from m68k_symbols import (  # noqa: E402
    EV_NAMES, MEASURED, OBSERVED, REFUTED, ROM, TENTATIVE,
    Annotations, MemoryMap, Resolved, SymbolDB, ghidra_addr, image_path,
)

SCHEMA = "vsav-m68k-english/1"


# ===========================================================================
# Stage 1: disassembly backend
# ===========================================================================
class R2Backend:
    """radare2, driven as a batch subprocess.

    Chosen over capstone-in-process because r2 bundles the same capstone
    m68k decoder AND gives us the annotation surface (flags/comments) the
    knowledge base wants to write back into -- see --emit-r2. Driven by
    subprocess rather than r2pipe so the only dependency is the r2 binary.

    NOTE ON r2's m68k TEXT OUTPUT -- do not read it by eye:
      * immediates lose their '#'. `move.w 0x807d, d1` is `MOVE.W #$807D,D1`,
        an immediate load, NOT a read of address 0x807D.
      * `asm.pseudo` is broken for m68k: `move.w 0x282d4(pc,d0.w),0x18(a6)`
        renders as `d0) = 0x282d4(pc`, and `rts` renders as empty.
    Both are why this tool reads the STRUCTURED `opex` operands instead, and
    why r2's own pseudo mode is not a substitute for this translator.
    """

    name = "radare2"

    def __init__(self, image: Path):
        self.image = image
        self.exe = shutil.which("r2") or shutil.which("radare2")
        if not self.exe:
            raise RuntimeError(
                "radare2 not found. Build it:\n"
                "  git clone https://github.com/radareorg/radare2 ~/dev/radare2\n"
                "  cd ~/dev/radare2 && ./sys/user.sh    # installs to ~/.local\n"
                "  export PATH=$HOME/.local/bin:$PATH")

    def version(self) -> str:
        out = subprocess.run([self.exe, "-v"], capture_output=True, text=True)
        return out.stdout.splitlines()[0] if out.stdout else "?"

    def disasm(self, start: int, count: int) -> list[dict]:
        cmd = f"s {start}; aoj {count}"
        out = subprocess.run(
            [self.exe, "-q", "-n", "-a", "m68k", "-b", "32",
             "-e", "scr.color=0", "-c", cmd, str(self.image)],
            capture_output=True, text=True)
        txt = out.stdout.strip()
        if not txt:
            raise RuntimeError(f"r2 produced no output for {cmd}: {out.stderr[:200]}")
        try:
            return json.loads(txt)
        except json.JSONDecodeError:
            m = re.search(r"\[.*\]", txt, re.S)
            if not m:
                raise
            return json.loads(m.group(0))


@dataclass
class Operand:
    kind: str                      # reg | imm | mem
    text: str = ""
    reg: str = ""
    base_reg: str = ""
    index_reg: str = ""
    disp: int = 0
    value: int = 0
    resolved: Resolved | None = None
    target: int | None = None      # absolute address this operand refers to

    def to_json(self) -> dict:
        d = {"kind": self.kind, "text": self.text}
        for k in ("reg", "base_reg", "index_reg"):
            if getattr(self, k):
                d[k] = getattr(self, k)
        if self.kind == "mem":
            d["disp"] = self.disp
        if self.kind == "imm":
            d["value"] = self.value
        if self.target is not None:
            d["target"] = f"0x{self.target:06X}"
        if self.resolved:
            d["resolved"] = self.resolved.to_json()
        return d


@dataclass
class Insn:
    addr: int
    size: int
    bytes_hex: str
    mnemonic: str
    text: str
    optype: str
    jump: int | None = None
    operands: list[Operand] = field(default_factory=list)
    english: str = ""
    notes: list[str] = field(default_factory=list)
    label: str = ""
    comment: str = ""

    def to_json(self) -> dict:
        d = {
            "addr": f"0x{self.addr:06X}",
            "bytes": self.bytes_hex,
            "asm": self.text,
            "mnemonic": self.mnemonic,
            "english": self.english,
            "operands": [o.to_json() for o in self.operands],
        }
        if self.label:
            d["label"] = self.label
        if self.comment:
            d["annotation_comment"] = self.comment
        if self.notes:
            d["notes"] = self.notes
        return d


def _signed16(v: int) -> int:
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def parse_operands(op: dict) -> list[Operand]:
    out = []
    for o in (op.get("opex") or {}).get("operands", []):
        t = o.get("type")
        if t == "reg":
            out.append(Operand("reg", reg=o.get("value", o.get("reg", "")) or ""))
        elif t == "imm":
            out.append(Operand("imm", value=int(o.get("value", 0) or 0)))
        elif t == "mem":
            out.append(Operand(
                "mem",
                base_reg=(o.get("base_reg") or ""),
                index_reg=(o.get("index_reg") or ""),
                disp=int(o.get("disp", 0) or 0)))
        elif t == "invalid":
            # r2 emits this for branch displacements; the real target is in
            # the instruction-level `jump` field, filled in by the caller.
            out.append(Operand("branch"))
        else:
            out.append(Operand(t or "?", text=str(o.get("value", ""))))
    return out


# ===========================================================================
# Stage 2: base-register inference -- THE ANTI-GUESS MACHINERY
# ===========================================================================
# Priors. These are conventions this codebase believes, each with a source.
# They are PRIORS ONLY: the decision below comes from how the register is
# actually used in the function under analysis, so a function that violates
# the convention reports a conflict instead of a wrong field name.
BASE_PRIORS = {
    "a5": (0xFF8000, "SYSTEM_BASE",
           "wiki Memory Map writes A5 displacements and absolutes together, "
           "e.g. `0xFFF9BE (0x79BE, A5)`; the annotation at 0x016F8E says "
           "'look at firball counter at FFF9BE' and the instruction there is "
           "tst.b 0x79be(a5)"),
    "a6": (None, "player struct base (P1 or P2)",
           "0x0282B8 reads 0x382(a6)=CHAR_ID and writes 0x18(a6)=GFX_BANK, "
           "both memory-map.lua Player offsets"),
}
# Registers this project has explicitly established are NOT the player base.
# Plain strings, deliberately: a one-element parenthesised "tuple" here is
# just a string, and indexing it yielded the single character "A" in the
# rendered conflict line. Caught by running the tool on 0x03D64A.
BASE_NEGATIVE = {
    "a4": ("A4 is NOT the player base. The wiki player-struct table lists "
           "0x32 'Opponent's RAM Bank Allocation, loaded into register A4' "
           "and 0x354 'Graphics RAM Bank Allocation, loaded into register "
           "A4'. Reading a (d16,A4) displacement as a player offset is the "
           "documented 0x03D664 -> player+0x44 mistake, still tagged "
           "[REOPENED] in phobos/docs/per-character-tables.md."),
}


@dataclass
class BaseHypothesis:
    reg: str
    base: int | None
    label: str
    evidence: int
    why: str
    hits: int = 0
    total: int = 0
    conflicts: list[str] = field(default_factory=list)

    def to_json(self) -> dict:
        return {
            "register": self.reg,
            "base": (f"0x{self.base:06X}" if self.base is not None else None),
            "means": self.label,
            "evidence": EV_NAMES[self.evidence],
            "evidence_level": self.evidence,
            "why": self.why,
            "offsets_seen": self.total,
            "offsets_resolved": self.hits,
            "conflicts": self.conflicts,
        }


class BaseInference:
    """Decide what each address register points at, from the evidence.

    The scoring rule: for a candidate base B, count how many of the
    register's actual displacements land on an address the RAM map or the
    annotations can NAME. A wrong base scores near zero, because RAM names
    are sparse and a 16-bit displacement space is large. That is what makes
    this a measurement rather than an assumption.
    """

    CANDIDATES = [
        (0xFF8000, "SYSTEM_BASE (global RAM base)"),
        (0xFF8400, "P1 player struct base"),
        (0xFF8800, "P2 player struct base"),
    ]

    def __init__(self, sym: SymbolDB):
        self.sym = sym

    def run(self, insns: list[Insn]) -> dict[str, BaseHypothesis]:
        used: dict[str, list[int]] = {}
        for i in insns:
            for o in i.operands:
                if o.kind == "mem" and re.fullmatch(r"a[0-7]", o.base_reg or ""):
                    used.setdefault(o.base_reg, []).append(_signed16(o.disp))

        out: dict[str, BaseHypothesis] = {}
        for reg, disps in used.items():
            out[reg] = self._decide(reg, disps)
        return out

    def _score(self, base: int, disps: list[int]) -> int:
        n = 0
        for d in disps:
            addr = base + d
            if not (0xFF0000 <= addr <= 0xFFFFFF):
                continue
            if self.sym.mmap and self.sym.mmap.absolute.get(addr):
                n += 1
                continue
            if self.sym.anno and self.sym.anno.label(addr):
                n += 1
                continue
            # inside a player struct at a NAMED offset
            if self.sym.mmap:
                for pb in (self.sym.mmap.P1_BASE, self.sym.mmap.P2_BASE):
                    if pb <= addr < pb + self.sym.mmap.STRIDE and \
                            self.sym.mmap.player_field(addr - pb):
                        n += 1
                        break
        return n

    def _decide(self, reg: str, disps: list[int]) -> BaseHypothesis:
        total = len(disps)
        prior = BASE_PRIORS.get(reg)
        conflicts: list[str] = []

        # A register used with a displacement at or beyond the 0x400 player
        # stride CANNOT be a player-struct pointer -- the next struct starts
        # there. This is a structural impossibility, so it eliminates the
        # candidate outright rather than merely counting against it.
        #
        # It has to be a filter and not a tie-break: in Get_CPS2_Inputs, A5's
        # displacements run up to 0x7425, yet scoring alone still preferred
        # the P2 base (12 of 25) over SYSTEM_BASE, because the P2 struct
        # region carries far more annotations than the sparse global region.
        # Ranking on hit count alone therefore picked a base that the stride
        # rules out.
        max_disp = max((abs(d) for d in disps), default=0)
        too_big_for_player = max_disp >= 0x400

        feasible = []
        for b, lab in self.CANDIDATES:
            if too_big_for_player and b in (0xFF8400, 0xFF8800):
                continue
            if reg in BASE_NEGATIVE and b in (0xFF8400, 0xFF8800):
                continue
            feasible.append((b, lab))
        if not feasible:
            why = (f"every candidate base is ruled out for {reg}: largest "
                   f"displacement 0x{max_disp:X}")
            if reg in BASE_NEGATIVE:
                conflicts.append(BASE_NEGATIVE[reg])
            return BaseHypothesis(reg, None, "unknown (not established)",
                                  TENTATIVE, why, 0, total, conflicts)

        scores = [(self._score(b, disps), b, lab) for b, lab in feasible]
        scores.sort(key=lambda t: -t[0])
        best, base, label = scores[0]

        if best == 0:
            why = (f"no displacement of {reg} resolves to a named address under "
                   f"any known base; the base is NOT established")
            if reg in BASE_NEGATIVE:
                conflicts.append(BASE_NEGATIVE[reg])
            h = BaseHypothesis(reg, None, "unknown", TENTATIVE, why,
                               0, total, conflicts)
            if prior:
                h.conflicts.append(
                    f"convention expects {reg} = {prior[1]}, but nothing in "
                    f"this function corroborates it")
            return h

        rate = best / total
        # Evidence ladder. Deliberately conservative: a single lucky hit is
        # TENTATIVE, and nothing here reaches ROM without an in-function load.
        if best >= 3 and rate >= 0.6:
            ev = MEASURED
        elif best >= 2:
            ev = OBSERVED
        else:
            ev = TENTATIVE

        why = (f"{best} of {total} {reg} displacements resolve to named "
               f"addresses under {label} (0x{base:06X})")
        if prior and prior[0] is not None and prior[0] != base:
            conflicts.append(
                f"convention says {reg} = {prior[1]}, evidence here favours "
                f"{label}")
        elif prior:
            why += f"; consistent with the documented convention ({prior[2]})"
            # Convergence of two independent lines -- a documented convention
            # AND every displacement in this function landing on a named
            # address -- is what MEASURED means here. A short function with
            # 2/2 hits is not weaker evidence than a long one with 3/5.
            if best >= 2 and rate == 1.0:
                ev = MEASURED
            elif ev < OBSERVED:
                ev = OBSERVED
        if reg in BASE_NEGATIVE:
            conflicts.append(BASE_NEGATIVE[reg])

        # Below OBSERVED the hypothesis is not good enough to STATE. Report it
        # as unknown and demote the candidate into `why`, so a reader skimming
        # the base table cannot mistake a single coincidental hit for a
        # finding. One hit out of one access is exactly how "A4 is the player
        # base" would look if we let it print.
        if ev < OBSERVED:
            return BaseHypothesis(
                reg, None, "unknown (not established)", ev,
                f"best candidate was {label} (0x{base:06X}) on {best} of "
                f"{total} displacements -- too weak to state", best, total,
                conflicts)
        return BaseHypothesis(reg, base, label, ev, why, best, total, conflicts)


# ===========================================================================
# Stage 3: English rendering
# ===========================================================================
SIZE_WORD = {"b": "8-bit", "w": "16-bit", "l": "32-bit"}

VERBS = {
    "move": "copy", "movea": "load address", "moveq": "set",
    "add": "add", "adda": "add to address", "addq": "add",
    "addi": "add", "sub": "subtract", "subq": "subtract", "subi": "subtract",
    "muls": "multiply (signed)", "mulu": "multiply (unsigned)",
    "divs": "divide (signed)", "divu": "divide (unsigned)",
    "and": "bitwise AND", "andi": "bitwise AND", "or": "bitwise OR",
    "ori": "bitwise OR", "eor": "bitwise XOR", "eori": "bitwise XOR",
    "not": "bitwise NOT", "neg": "negate",
    "lsl": "shift left", "lsr": "shift right",
    "asl": "arithmetic shift left", "asr": "arithmetic shift right",
    "rol": "rotate left", "ror": "rotate right",
    "clr": "clear", "tst": "test", "cmp": "compare", "cmpi": "compare",
    "cmpa": "compare address", "btst": "test bit", "bset": "set bit",
    "bclr": "clear bit", "bchg": "toggle bit",
    "lea": "load effective address", "pea": "push effective address",
    "swap": "swap halves of", "ext": "sign-extend",
    "jmp": "jump to", "jsr": "call", "bsr": "call", "rts": "return",
    "rte": "return from exception", "nop": "do nothing",
    "link": "set up stack frame", "unlk": "tear down stack frame",
}

CONDITIONS = {
    "ra": "always", "t": "always", "f": "never",
    "eq": "equal / zero", "ne": "not equal / non-zero",
    "mi": "negative", "pl": "positive or zero",
    "cs": "carry set (unsigned <)", "cc": "carry clear (unsigned >=)",
    "lo": "unsigned <", "hs": "unsigned >=",
    "hi": "unsigned >", "ls": "unsigned <=",
    "gt": "signed >", "ge": "signed >=", "lt": "signed <", "le": "signed <=",
    "vs": "overflow set", "vc": "overflow clear",
}


class Translator:
    def __init__(self, sym: SymbolDB, bases: dict[str, BaseHypothesis]):
        self.sym = sym
        self.bases = bases

    # -- operands -----------------------------------------------------------
    def describe_operand(self, ins: Insn, o: Operand) -> str:
        if o.kind == "reg":
            return o.reg.upper()
        if o.kind == "imm":
            v = o.value
            return f"0x{v:X}" if abs(v) > 9 else str(v)
        if o.kind == "mem":
            return self._describe_mem(ins, o)
        return o.text or "?"

    def _describe_mem(self, ins: Insn, o: Operand) -> str:
        base, idx, disp = o.base_reg, o.index_reg, _signed16(o.disp)

        # PC-relative, usually a table read. The target is computable: the
        # m68k PC for an extension-word displacement is the address of the
        # extension word, i.e. instruction address + 2.
        if base == "pc":
            target = ins.addr + 2 + disp
            o.target = target
            r = self.sym.address(target)
            o.resolved = r
            where = r.name if (r and r.name) else f"0x{target:06X}"
            if idx:
                return (f"the table at {where} (0x{target:06X}), "
                        f"indexed by {idx.upper()}")
            return f"{where} (0x{target:06X})"

        # No base register. Two very different cases that r2 renders
        # identically in opex, and conflating them invents address 0x000000:
        #   * a genuine absolute address  -> disp carries it
        #   * a register indirect like (a0)+ -> disp is 0 and r2 simply did
        #     not describe it. `movea.w (a0)+,a4` was rendering as "read from
        #     _SP_INIT (0x000000)", which is nonsense.
        if not base:
            if disp == 0:
                # r2 zeroes `disp` in opex for absolute-long operands too, so
                # `move.w d0, 0x804122.l` looked like a register indirect and
                # rendered as "(indirect)" -- hiding a CPS2 I/O port write.
                # Recover the address from the rendered text.
                am = re.search(r"0x([0-9a-fA-F]+)\.[lw]\b", ins.text)
                if am:
                    disp = int(am.group(1), 16)
                else:
                    m = re.search(r"(-?\([ad]\d\)\+?)", ins.text)
                    return ((m.group(1) if m else "(indirect)")
                            + " (address held in a register)")
            target = disp & 0xFFFFFF
            o.target = target
            r = self.sym.address(target)
            o.resolved = r
            if r and r.name:
                q = " [name unverified]" if r.evidence <= TENTATIVE else ""
                return f"{r.name}{q} (0x{target:06X})"
            if r and r.kind == "region":
                return f"0x{target:06X} [unnamed, in the {r.comment.split('in the ')[-1]}]"
            return f"0x{target:06X}"

        # (d16,An) -- the case that requires the base hypothesis.
        h = self.bases.get(base)
        if h and h.base is not None and h.evidence >= OBSERVED:
            target = h.base + disp
            o.target = target
            r = self.sym.address(target)
            o.resolved = r
            if r and r.name:
                q = "" if h.evidence >= MEASURED else " [base unconfirmed]"
                if r.evidence <= TENTATIVE:
                    q += " [name unverified]"
                return f"{r.name}{q}"
            return f"0x{target:06X} [via {base.upper()}={h.label}]"
        # Base not established: render structurally and say so. This is the
        # branch that prevents the 0x03D664 mistake.
        sign = "+" if disp >= 0 else "-"
        ins.notes.append(
            f"{base.upper()} base is not established here, so "
            f"{base.upper()}{sign}0x{abs(disp):X} is NOT resolved to a field name")
        return f"[{base.upper()} {sign} 0x{abs(disp):X}] (unknown structure)"

    def describe_target(self, ins: Insn) -> str:
        """Where a branch/call goes, named if we know the name.

        r2 does NOT put branch displacements in `opex` -- it emits
        {"type": "invalid"} there and carries the real destination in the
        instruction-level `jump` field. Reading only opex rendered every
        branch as "jump to ?".
        """
        if ins.jump is None:
            return "?"
        r = self.sym.address(ins.jump)
        if r and r.name:
            return f"{r.name} (0x{ins.jump:06X})"
        return f"0x{ins.jump:06X}"

    # -- instructions -------------------------------------------------------
    def translate(self, ins: Insn) -> str:
        m = ins.mnemonic.lower()
        stem, _, sz = m.partition(".")
        width = SIZE_WORD.get(sz, "")
        ops = [self.describe_operand(ins, o) for o in ins.operands]
        # Control flow: prefer the resolved jump target over any operand text.
        if ins.jump is not None and (stem.startswith("b") or stem in
                                     ("jmp", "jsr", "bsr", "dbra") or
                                     stem.startswith("db")):
            tgt = self.describe_target(ins)
            if stem in ("jmp", "jsr", "bsr"):
                ops = [tgt]
            elif stem.startswith("db"):
                ops = (ops[:1] or ["the counter"]) + [tgt]
            else:
                ops = [tgt]

        if stem == "rts":
            return "Return to the caller."
        if stem == "rte":
            return "Return from the interrupt handler."
        if stem == "nop":
            return "Do nothing."

        # branches
        if stem.startswith("b") and stem[1:] in CONDITIONS and len(stem) <= 3:
            cond = CONDITIONS[stem[1:]]
            tgt = ops[0] if ops else "?"
            if stem[1:] in ("ra", "t"):
                return f"Jump to {tgt}."
            return f"If the last comparison was {cond}, jump to {tgt}."
        if stem == "dbra" or stem.startswith("db"):
            reg = ops[0] if ops else "the counter"
            tgt = ops[1] if len(ops) > 1 else "?"
            return (f"Decrement {reg} and loop back to {tgt} until it passes "
                    f"-1 (a counted loop of {reg}+1 iterations).")
        if stem in ("jsr", "bsr"):
            return f"Call {ops[0] if ops else '?'}."
        if stem == "jmp":
            return f"Jump to {ops[0] if ops else '?'}."

        verb = VERBS.get(stem)
        if not verb:
            return f"{ins.mnemonic.upper()} {', '.join(ops)}"

        if stem in ("move", "movea") and len(ops) == 2:
            w = f"the {width} value " if width else ""
            if ins.operands[0].kind == "imm":
                return f"Set {ops[1]} to {ops[0]}."
            return f"Read {w}from {ops[0]} into {ops[1]}."
        if stem == "moveq" and len(ops) == 2:
            return f"Set {ops[1]} to {ops[0]}."
        if stem == "clr" and ops:
            return f"Clear {ops[0]} to zero ({width})." if width else f"Clear {ops[0]}."
        if stem == "tst" and ops:
            return f"Test whether {ops[0]} is zero ({width})."
        if stem in ("cmp", "cmpi", "cmpa") and len(ops) == 2:
            return f"Compare {ops[1]} against {ops[0]}."
        if stem in ("add", "addq", "addi") and len(ops) == 2:
            if ops[0] == ops[1]:
                return f"Double {ops[1]} (add it to itself)."
            return f"Add {ops[0]} to {ops[1]}."
        if stem in ("sub", "subq", "subi") and len(ops) == 2:
            return f"Subtract {ops[0]} from {ops[1]}."
        if stem in ("lsl", "lsr", "asl", "asr") and len(ops) == 2:
            direction = "left" if "l" in stem[-1] else "right"
            try:
                n = int(ops[0].replace("0x", ""), 16 if "0x" in ops[0] else 10)
                mult = 1 << n
                extra = (f" (multiply by {mult})" if direction == "left"
                         else f" (divide by {mult})")
            except ValueError:
                extra = ""
            return f"Shift {ops[1]} {direction} by {ops[0]} bits{extra}."
        if stem in ("and", "andi") and len(ops) == 2:
            return f"Mask {ops[1]} with {ops[0]} (keep only those bits)."
        if stem in ("or", "ori") and len(ops) == 2:
            return f"Set the bits of {ops[0]} in {ops[1]}."
        if stem == "lea" and len(ops) == 2:
            return f"Point {ops[1]} at {ops[0]}."
        if stem == "btst" and len(ops) == 2:
            return f"Test bit {ops[0]} of {ops[1]}."
        return f"{verb.capitalize()} {' -> '.join(ops)}."


# ===========================================================================
# Stage 4: idiom recognition
# ===========================================================================
@dataclass
class Idiom:
    kind: str
    start: int
    end: int
    english: str
    evidence: int
    why: str

    def to_json(self) -> dict:
        return {"kind": self.kind, "start": f"0x{self.start:06X}",
                "end": f"0x{self.end:06X}", "english": self.english,
                "evidence": EV_NAMES[self.evidence],
                "evidence_level": self.evidence, "why": self.why}


class IdiomMatcher:
    """Describe recognised sequences at their own level, not instruction by
    instruction. Each match states the byte pattern it fired on, so a wrong
    match is falsifiable rather than merely unconvincing."""

    def __init__(self, sym: SymbolDB, bases: dict[str, BaseHypothesis]):
        self.sym = sym
        self.bases = bases

    def run(self, insns: list[Insn]) -> list[Idiom]:
        out: list[Idiom] = []
        out += self._char_id_index(insns)
        out += self._pc_tables(insns)
        out += self._dbra_loops(insns)
        return out

    def _stem(self, i: Insn) -> str:
        return i.mnemonic.lower().partition(".")[0]

    def _char_id_index(self, insns: list[Insn]) -> list[Idiom]:
        """CHAR_ID read, then scaled, then used to index a table.

        The canonical VSAV per-character dispatch. Scale x2 = word table,
        x4 = longword/pointer table.
        """
        out = []
        for n, i in enumerate(insns):
            hit = None
            for o in i.operands:
                if o.kind == "mem" and o.resolved and o.resolved.name.endswith("CHAR_ID"):
                    hit = o
                if o.kind == "mem" and not o.base_reg and (o.disp & 0xFFFFFF) == 0xFF8782:
                    hit = o
            if not hit:
                continue
            scale, j = 1, n + 1
            while j < min(n + 5, len(insns)):
                s = self._stem(insns[j])
                ops = insns[j].operands
                if s in ("add", "addq") and len(ops) == 2 and \
                        ops[0].kind == "reg" and ops[1].kind == "reg" and \
                        ops[0].reg == ops[1].reg:
                    scale *= 2
                elif s in ("lsl", "asl") and ops and ops[0].kind == "imm":
                    scale *= 1 << ops[0].value
                else:
                    break
                j += 1
            if scale == 1:
                continue
            tbl = None
            for k in range(j, min(j + 3, len(insns))):
                for o in insns[k].operands:
                    if o.kind == "mem" and o.base_reg == "pc" and o.index_reg:
                        tbl = (insns[k], o)
                        break
                if tbl:
                    break
            width = {2: "16-bit word", 4: "32-bit longword"}.get(scale, f"{scale}-byte")
            if tbl:
                ins, o = tbl
                out.append(Idiom(
                    "char_id_table_index", i.addr, ins.addr + ins.size,
                    f"Look up this character's entry in the {width} table at "
                    f"0x{o.target:06X}: read the character ID, scale it by "
                    f"{scale}, and index. The table has one {width} entry per "
                    f"character ID.",
                    MEASURED,
                    f"CHAR_ID read at 0x{i.addr:06X}, scaled x{scale}, then "
                    f"used as the index register of a PC-relative table read "
                    f"at 0x{ins.addr:06X}"))
            else:
                out.append(Idiom(
                    "char_id_scale", i.addr, insns[j - 1].addr,
                    f"Read the character ID and scale it by {scale}, i.e. turn "
                    f"it into a byte offset into a {width} per-character table.",
                    OBSERVED,
                    f"CHAR_ID read at 0x{i.addr:06X} then scaled x{scale}; the "
                    f"table it indexes was not found within 3 instructions"))
        return out

    def _pc_tables(self, insns: list[Insn]) -> list[Idiom]:
        out = []
        for i in insns:
            if self._stem(i) != "jmp":
                continue
            for o in i.operands:
                if o.kind == "mem" and o.base_reg == "pc" and o.index_reg:
                    out.append(Idiom(
                        "jump_table_dispatch", i.addr, i.addr + i.size,
                        f"Dispatch through a jump table at 0x{o.target:06X} "
                        f"selected by {o.index_reg.upper()} -- this is a "
                        f"switch statement.",
                        MEASURED,
                        f"JMP through a PC-relative indexed effective address "
                        f"at 0x{i.addr:06X}"))
        return out

    def _dbra_loops(self, insns: list[Insn]) -> list[Idiom]:
        out = []
        for i in insns:
            if not self._stem(i).startswith("db"):
                continue
            tgt = None
            for o in i.operands:
                if o.kind == "imm":
                    tgt = o.value
            if tgt is None or tgt >= i.addr:
                continue
            body = [x for x in insns if tgt <= x.addr < i.addr]
            out.append(Idiom(
                "counted_loop", tgt, i.addr + i.size,
                f"A counted loop: the {len(body)} instructions from "
                f"0x{tgt:06X} repeat once per iteration, controlled by "
                f"{i.operands[0].reg.upper() if i.operands and i.operands[0].kind=='reg' else 'a counter'}.",
                MEASURED,
                f"DBcc at 0x{i.addr:06X} branching backwards to 0x{tgt:06X}"))
        return out


# ===========================================================================
# Driver
# ===========================================================================
TERMINATORS = {"rts", "rte", "rtr"}


def analyse(entry: int, sym: SymbolDB, backend: R2Backend,
            max_insns: int = 200) -> dict:
    raw = backend.disasm(entry, max_insns)

    insns: list[Insn] = []
    stop_reason = "reached --max-insns without a terminator"
    # Forward branch targets seen so far. A function does not end at an
    # unconditional JMP if something still branches past it -- that is how
    # a switch's default arm gets truncated.
    furthest_branch = 0
    for op in raw:
        addr = int(op["addr"])
        mn = op.get("mnemonic", "?")
        stem = mn.lower().partition(".")[0]
        i = Insn(addr=addr, size=int(op.get("size", 2)),
                 bytes_hex=op.get("bytes", ""),
                 mnemonic=mn, text=op.get("opcode", ""),
                 optype=op.get("type", ""),
                 jump=(int(op["jump"]) if op.get("jump") not in (None, "") else None),
                 operands=parse_operands(op))
        # An undecodable word means we have walked off the end of the code
        # into a data table -- which is exactly what happens at 0x03D65E,
        # where the jump table at 0x03D664 sits immediately after the JMP.
        if stem in ("invalid", "?") or mn == "invalid":
            stop_reason = f"hit an undecodable word at 0x{addr:06X} (data, not code)"
            break
        r = sym.address(addr)
        # A region-level hit is a fallback for OPERANDS, not a fact about the
        # instruction. Without this guard every single instruction gets the
        # comment "unnamed location in the program ROM".
        if r and r.kind != "region":
            i.label = r.name
            i.comment = r.comment
        insns.append(i)
        if i.jump is not None and i.jump > furthest_branch:
            furthest_branch = i.jump
        if stem in TERMINATORS:
            stop_reason = f"RTS/RTE at 0x{addr:06X}"
            break
        if stem == "jmp" and addr + i.size > furthest_branch:
            stop_reason = (f"unconditional JMP at 0x{addr:06X} with no "
                           f"outstanding forward branch past it")
            break

    bases = BaseInference(sym).run(insns)
    tr = Translator(sym, bases)
    for i in insns:
        i.english = tr.translate(i)
    idioms = IdiomMatcher(sym, bases).run(insns)

    head = sym.address(entry)
    end = insns[-1].addr + insns[-1].size if insns else entry
    return {
        "schema": SCHEMA,
        "sources": {**sym.sources(),
                    "backend": backend.name,
                    "backend_version": backend.version(),
                    "image": str(backend.image),
                    "image_view": "true (CPS2-decrypted opcodes)"},
        "function": {
            "entry": f"0x{entry:06X}",
            "ghidra_addr": f"0x{ghidra_addr(entry):06X}",
            "name": (head.name if head else ""),
            "name_evidence": (EV_NAMES[head.evidence] if head else "TENTATIVE"),
            "name_why": (head.why if head else "no annotation at this address"),
            "annotation_comment": (head.comment if head else ""),
            "extent": {
                "start": f"0x{entry:06X}", "end": f"0x{end:06X}",
                "instructions": len(insns),
                "how": ("disassembled linearly; stopped because: "
                        f"{stop_reason}. The annotations carry no function "
                        "extent (every code label is size 1), so this is a "
                        "reconstruction, not a proven end"),
                "evidence": EV_NAMES[OBSERVED],
            },
            "base_registers": {k: v.to_json() for k, v in sorted(bases.items())},
            "idioms": [i.to_json() for i in idioms],
            "instructions": [i.to_json() for i in insns],
        },
    }


def render_text(doc: dict) -> str:
    f = doc["function"]
    L = []
    name = f["name"] or "(unnamed)"
    L.append(f"{f['entry']}  {name}   [{f['name_evidence']}]")
    L.append(f"  source: {f['name_why']}")
    if f["annotation_comment"]:
        L.append(f"  note:   {f['annotation_comment']}")
    L.append("")
    L.append("BASE REGISTERS (inferred, not assumed)")
    if not f["base_registers"]:
        L.append("  (none used with a displacement)")
    for reg, h in f["base_registers"].items():
        base = h["base"] or "UNKNOWN"
        L.append(f"  {reg.upper()} = {base}  {h['means']}   [{h['evidence']}]")
        L.append(f"      {h['why']}")
        for c in h["conflicts"]:
            L.append(f"      !! {c}")
    L.append("")
    if f["idioms"]:
        L.append("IDIOMS RECOGNISED")
        for i in f["idioms"]:
            L.append(f"  {i['start']}..{i['end']}  {i['kind']}  [{i['evidence']}]")
            L.append(f"      {i['english']}")
            L.append(f"      why: {i['why']}")
        L.append("")
    L.append("LISTING")
    for i in f["instructions"]:
        if i.get("label"):
            L.append(f"  ;-- {i['label']}")
        L.append(f"  {i['addr']}  {i['bytes']:<14} {i['asm']}")
        L.append(f"  {'':10}  {'':14} -> {i['english']}")
        if i.get("annotation_comment"):
            L.append(f"  {'':10}  {'':14}    ; ghidra: {i['annotation_comment']}")
        for n in i.get("notes", []):
            L.append(f"  {'':10}  {'':14}    !! {n}")
    return "\n".join(L)


def _r2_safe(s: str) -> str:
    """r2's command parser splits on quotes, so an apostrophe in prose kills
    the whole script with 'Unterminated single quote'. Found by sourcing a
    generated script that said "this character's entry"."""
    return (s.replace("'", "").replace('"', "")
             .replace(";", ",").replace("@", "at").replace("\n", " "))


def render_r2(doc: dict) -> str:
    """An r2 script that writes this knowledge back into radare2 itself.

    This is the 'automatically translate our variables and annotations' half:
    source it in r2 and `pdf` shows our names and English inline, so the
    knowledge base and the disassembler agree by construction.
    """
    f = doc["function"]
    out = ["# generated by tools/m68k_english.py -- do not edit",
           "e asm.comments=true", "e asm.flags=true"]
    if f["name"]:
        out.append(f"f sym.{re.sub(r'[^A-Za-z0-9_]', '_', f['name'])} 1 @ {f['entry']}")
    for i in f["instructions"]:
        eng = _r2_safe(i["english"])
        out.append(f'CCu {eng} @ {i["addr"]}')
        for o in i.get("operands", []):
            r = o.get("resolved")
            if r and r.get("name") and o.get("target"):
                fl = re.sub(r"[^A-Za-z0-9_]", "_", r["name"])
                out.append(f'f {fl} 1 @ {o["target"]}')
    for i in f["idioms"]:
        out.append(f'CCu [{i["kind"]}] {_r2_safe(i["english"])} @ {i["start"]}')
    return "\n".join(out)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("address", help="function entry, e.g. 0x0282B8")
    ap.add_argument("--max-insns", type=int, default=200)
    ap.add_argument("--json", metavar="FILE", help="write the JSON document")
    ap.add_argument("--emit-r2", metavar="FILE", help="write an r2 annotation script")
    ap.add_argument("--image", help="override the program image path")
    a = ap.parse_args()

    entry = int(a.address, 16 if a.address.lower().startswith("0x") else 16)
    img = Path(a.image) if a.image else image_path("true")
    if not img or not img.exists():
        print("program-image-true.bin not found. Set VSAV_IMAGE_TRUE or pass "
              "--image. It is built by tools/anim_names_from_rom.py / "
              "ghidra_rom.py into <phobos>/.ghidra-cache/.", file=sys.stderr)
        return 2

    sym = SymbolDB.load()
    if not sym.anno:
        print("warning: annotations/vsavj.json not found -- names unavailable",
              file=sys.stderr)
    backend = R2Backend(img)
    doc = analyse(entry, sym, backend, a.max_insns)

    if a.json:
        Path(a.json).write_text(json.dumps(doc, indent=2))
        print(f"wrote {a.json}", file=sys.stderr)
    if a.emit_r2:
        Path(a.emit_r2).write_text(render_r2(doc))
        print(f"wrote {a.emit_r2}", file=sys.stderr)
    if not a.json or a.emit_r2 is None:
        print(render_text(doc))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
