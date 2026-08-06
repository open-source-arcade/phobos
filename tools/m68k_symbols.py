#!/usr/bin/env python3
"""Symbol/knowledge sources for the m68k->English translator.

WHY THIS IS A SEPARATE MODULE
    Translating an instruction is easy; knowing what its operands MEAN is the
    entire product. That knowledge already exists in this project, in three
    places with three different address conventions, and getting any of them
    wrong yields confident garbage rather than an error:

      1. scripts/state/memory-map.lua  -- the authoritative RAM map. Player
         fields are OFFSETS from P1_BASE/P2_BASE; other tables are absolute.
      2. annotations/vsavj.json        -- 16,453 Ghidra annotations, keyed by
         a 6-char uppercase hex string with NO 0x prefix, and at a GHIDRA
         address which is SHIFTED from the hardware address in two of three
         regions (see ghidra_rom.SHIFTS).
      3. the RE wiki                   -- prose tables, lowest priority.

    This module owns the merge and the address-space conversions so the
    translator never has to think about them.

WHAT IT DELIBERATELY DOES NOT DO
    It does not guess. A lookup that finds nothing returns None, and the
    caller must render "unknown" rather than inventing a plausible name.
"""
from __future__ import annotations

import json
import os
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ghidra_rom as _gr  # noqa: E402

# ---------------------------------------------------------------------------
# Path resolution. Same rule as ghidra_rom.py and lemalta: resolve by content,
# never hardcode a path between checkouts -- they have been renamed and
# regrouped more than once and every hardcoded path broke.
# ---------------------------------------------------------------------------
_ROOTS = [Path.home() / "dev" / "anita", Path.home() / "dev", Path.home()]


def _find(relative: str, env: str | None = None) -> Path | None:
    if env and os.environ.get(env):
        p = Path(os.environ[env])
        if p.exists():
            return p
    here = Path(__file__).resolve().parent.parent
    local = here / relative
    if local.exists():
        return local
    for root in _ROOTS:
        if not root.is_dir():
            continue
        for cand in root.glob(f"*/{relative}"):
            if cand.exists():
                return cand
    return None


def evidence_path() -> Path | None:
    return _find("scripts/state/evidence.lua", "VSAV_EVIDENCE")


# ---------------------------------------------------------------------------
# Evidence levels. PARSED from scripts/state/evidence.lua rather than
# hand-mirrored -- this used to be a hardcoded copy ("if evidence.lua changes,
# change this"), which is exactly the kind of duplicate-source-of-truth this
# project is trying to stop accumulating. evidence.lua's own enum is 5 lines
# of `Evidence.NAME = int`, the same shape MemoryMap._scalar already parses,
# so there is no real cost to reading it instead of retyping it.
#
# Falls back to the literal values if evidence.lua can't be found (a partial
# checkout without phobos's full tree) rather than hard-failing the whole
# translator over 5 integer constants.
# ---------------------------------------------------------------------------
_EVIDENCE_ENTRY_RE = re.compile(r"^\s*Evidence\.([A-Z_]+)\s*=\s*(\d+)\s*$", re.M)
_EVIDENCE_FALLBACK = {"REFUTED": 0, "TENTATIVE": 1, "OBSERVED": 2, "MEASURED": 3, "ROM": 4}


def _parse_evidence_enum() -> dict[str, int]:
    p = evidence_path()
    if not p:
        return dict(_EVIDENCE_FALLBACK)
    text = p.read_text()
    found = {name: int(val) for name, val in _EVIDENCE_ENTRY_RE.findall(text)}
    # Sanity check rather than trust: an evidence.lua that parses to something
    # unrecognisable (a rewrite, a renamed constant) should fall back loudly
    # rather than hand the translator a wrong or incomplete enum.
    if set(found) != set(_EVIDENCE_FALLBACK):
        return dict(_EVIDENCE_FALLBACK)
    return found


_EV = _parse_evidence_enum()
REFUTED, TENTATIVE, OBSERVED = _EV["REFUTED"], _EV["TENTATIVE"], _EV["OBSERVED"]
MEASURED, ROM = _EV["MEASURED"], _EV["ROM"]
EV_NAMES = {v: k for k, v in _EV.items()}


def memory_map_path() -> Path | None:
    return _find("scripts/state/memory-map.lua", "VSAV_MEMORY_MAP")


def annotations_path() -> Path | None:
    """The Ghidra-keyed source. Prefer annotations_hw_path() when it exists --
    this is the raw file every lookup here has to shift at read time."""
    return _find("annotations/vsavj.json", "VSAV_ANNOTATIONS")


def annotations_hw_path() -> Path | None:
    """The hardware-keyed rewrite (tools/rewrite_annotations_hw.py), if it has
    been generated. No shifting needed at lookup time when this is used --
    see that script's docstring for why the shift is a one-time rewrite and
    not a standing dependency on Ghidra."""
    return _find("annotations/vsavj-hw.json", "VSAV_ANNOTATIONS_HW")


def image_path(view: str = "true") -> Path | None:
    """view: 'true' (decrypted opcodes, hardware addrs) or 'data' (raw reads).

    BELOW 0x100000 THESE ARE DIFFERENT BYTES and picking the wrong one is the
    single most expensive mistake available here: CPS2 decryption applies to
    instruction fetches only, so 1,044,428 of the first 1,048,576 bytes differ.
    Disassemble 'true'; read data tables from 'data'.
    """
    name = {"true": "program-image-true.bin", "data": "program-image-data.bin"}[view]
    return _find(f".ghidra-cache/{name}", f"VSAV_IMAGE_{view.upper()}")


# ---------------------------------------------------------------------------
# Ghidra <-> hardware address conversion.
#
# This used to duplicate ghidra_rom.SHIFTS locally ("Copied from
# tools/ghidra_rom.py" -- a documented, deliberate risk of drift). Now that
# this module lives beside ghidra_rom.py, import it instead: one definition
# of the shift, not two that could disagree.
#
# NOTE: this conversion is what a lookup against the RAW vsavj.json needs.
# When annotations_hw_path() finds tools/rewrite_annotations_hw.py's output,
# Annotations skips this entirely and reads hardware-keyed data directly --
# see that script's docstring for why the shift is a one-time rewrite, not a
# standing runtime dependency on Ghidra.
# ---------------------------------------------------------------------------
ghidra_addr = _gr.ghidra_addr
true_addr = _gr.true_addr


# ---------------------------------------------------------------------------
# memory-map.lua
# ---------------------------------------------------------------------------
_TABLE_RE = re.compile(r"^MemoryMap\.(\w+)\s*=\s*\{", re.M)
_ENTRY_RE = re.compile(r"^\s*(\w+)\s*=\s*(0x[0-9A-Fa-f]+)\s*,?\s*(?:--\s*(.*))?$")
# A comment-only line. Group 1 is everything before `--`, so its LENGTH is the
# column the `--` sits in -- which is what separates a continuation of the
# previous entry's trailing comment (same column) from a new block comment
# introducing the next entry (shallower column).
_COMMENT_RE = re.compile(r"^([^\S\n]*)--(?:[^\S\n](.*))?$")
# `NAME = { key = {0x..., ...}, key = {...} },` -- an entry whose value is a
# table of tables rather than a hex literal. ProximityDispatch is the only one
# in memory-map.lua today, and it was invisible to every consumer until this
# existed: the near/far dispatch for 13 characters parsed to nothing at all.
_GROUP_ENTRY_RE = re.compile(r"^\s*(\w+)\s*=\s*\{(.*)\}\s*,?\s*(?:--\s*(.*))?$")
_GROUP_LIST_RE = re.compile(r"(\w+)\s*=\s*\{([^}]*)\}")
_HEX_RE = re.compile(r"0x[0-9A-Fa-f]+")


@dataclass
class Field:
    name: str
    value: int
    comment: str = ""
    table: str = ""
    # The literal hex text as WRITTEN in memory-map.lua ("0x0120", "0x00",
    # "0x3B4" -- digit width is not consistent across the file). Consumers
    # that need to reproduce the source text exactly (gen_memory_map.py's
    # JSON mirror) must use this, not reformat `value` -- an int has already
    # lost the original width/leading zeros, and reformatting it can silently
    # change what a byte-for-byte mirror is supposed to preserve.
    raw: str = ""
    # The BLOCK comment sitting immediately above this entry, joined into one
    # paragraph. Most of memory-map.lua's decoded content is here rather than
    # in `comment`: the trailing `-- ...` is a label, the block above it is the
    # state machine. Dropping it is how 33 of 245 fields reached the published
    # site with an empty meaning column while their source had paragraphs.
    note: str = ""


@dataclass
class Group:
    """One entry of a table-of-tables section (see _GROUP_ENTRY_RE)."""
    name: str
    lists: dict[str, list[str]]   # key -> the hex literals AS WRITTEN
    comment: str = ""
    note: str = ""
    table: str = ""


def _join_comment_block(lines: list[str]) -> str:
    """A run of comment bodies -> one paragraph.

    Blank comment lines (a bare `--`) are paragraph breaks and become a blank
    line; everything else is soft-wrapped source text and is rejoined with a
    space so the consumer can wrap it itself.
    """
    out: list[str] = []
    para: list[str] = []
    for ln in lines:
        # `-- ------------------` rules are section dividers, not prose.
        if ln.strip() and not ln.strip().strip("-=~"):
            continue
        if ln.strip():
            para.append(ln.strip())
        elif para:
            out.append(" ".join(para))
            para = []
    if para:
        out.append(" ".join(para))
    return "\n\n".join(out).strip()


class MemoryMap:
    """The authoritative RAM map, parsed out of the Lua module.

    Parsed rather than re-typed on purpose: a hand-copied char_id table in
    this project once had two characters inverted, and a whole run armed one
    character's breakpoints while driving the other's inputs.
    """

    # Tables whose values are OFFSETS from a player base, not absolute.
    OFFSET_TABLES = {"Player"}
    # Tables whose values are offsets from SYSTEM_BASE.
    SYSTEM_OFFSET_TABLES = {"Match"}
    # Entries that are values, not addresses, and must never be resolved.
    NOT_ADDRESSES = {("CharSelect", "RANDOM_SLOT")}

    # Per-table confidence. `Unconfirmed` is not merely lower-ranked, it is
    # actively dangerous to prefer: it holds PROJECTILE_TRIGGER_FLAG =
    # 0xFF8782, which is P1_BASE + Player.CHAR_ID. memory-map.lua says that
    # collision is "certainly a coincidental overlap ... not actually
    # CHAR_ID. Kept unconfirmed rather than aliased to CHAR_ID to avoid
    # asserting the wrong meaning." A resolver that takes the first hit
    # renders SetPlayerGraphicsBank as reading a projectile flag. It does not.
    TABLE_EVIDENCE = {"Unconfirmed": TENTATIVE}
    DEFAULT_TABLE_EVIDENCE = MEASURED

    def __init__(self, path: Path):
        self.path = path
        text = path.read_text()
        self.tables: dict[str, dict[str, Field]] = {}
        # Section-level prose: the comment block above `MemoryMap.X = {`.
        self.table_notes: dict[str, str] = {}
        # Table-of-tables sections (ProximityDispatch), which have no hex value
        # of their own and so are not representable as Fields.
        self.groups: dict[str, dict[str, Group]] = {}
        self.P1_BASE = self._scalar(text, "P1_BASE", 0xFF8400)
        self.P2_BASE = self._scalar(text, "P2_BASE", 0xFF8800)
        self.SYSTEM_BASE = self._scalar(text, "SYSTEM_BASE", 0xFF8000)
        # PLAYER_STRIDE is an EXPRESSION in the Lua (P2_BASE - P1_BASE), not a
        # literal, so it cannot be regexed -- compute it the same way.
        self.STRIDE = self.P2_BASE - self.P1_BASE
        self._parse_tables(text)
        self._build_indexes()

    @staticmethod
    def _scalar(text: str, name: str, default: int) -> int:
        m = re.search(rf"MemoryMap\.{name}\s*=\s*(0x[0-9A-Fa-f]+)", text)
        return int(m.group(1), 16) if m else default

    def _parse_tables(self, text: str) -> None:
        lines = text.splitlines()
        starts = {}
        for m in _TABLE_RE.finditer(text):
            starts[text[: m.start()].count("\n")] = m.group(1)
        current = None
        pending: list[str] = []      # comment block accumulating for the NEXT entry
        last: Field | Group | None = None   # entry a continuation line belongs to
        cont_col: int | None = None  # column of that entry's trailing `--`
        buf: list[str] = []          # partial multi-line group entry
        depth = 0
        # A block comment introduces the whole CONTIGUOUS RUN of entries under
        # it, not only the first -- `-- Written together (both 0x01 ...)` above
        # INPUT_LOCK_1 documents INPUT_LOCK_2 just as much. The run ends at the
        # next comment block, a blank line, or the end of the table.
        run_note = ""

        for i, line in enumerate(lines):
            if i in starts:
                current = starts[i]
                self.tables.setdefault(current, {})
                if pending:
                    self.table_notes[current] = _join_comment_block(pending)
                pending, last, cont_col, buf, depth = [], None, None, [], 0
                run_note = ""
                continue
            if line.strip().startswith("}") and not buf:
                current, last, cont_col = None, None, None
                pending, run_note = [], ""
                continue

            cm = _COMMENT_RE.match(line)
            if cm and not buf:
                body = cm.group(2) or ""
                # Same column as the previous entry's own `--` => this is that
                # comment wrapping onto a second line, not a new block.
                if last is not None and cont_col is not None and len(cm.group(1)) == cont_col:
                    last.comment = (last.comment + " " + body.strip()).strip()
                else:
                    pending.append(body)
                continue
            if not line.strip() and not buf:
                # A blank line ends continuation mode but does NOT discard a
                # block comment: `-- prose\n\n  FIELD = 0x..` still documents
                # the field. This is also how a section's own block comment
                # survives the gap before `MemoryMap.X = {`.
                last, cont_col, run_note = None, None, ""
                continue
            if current is None:
                pending, last, cont_col, run_note = [], None, None, ""
                continue

            em = _ENTRY_RE.match(line) if not buf else None
            if em:
                name, val, comment = em.group(1), em.group(2), (em.group(3) or "")
                if pending:
                    run_note = _join_comment_block(pending)
                f = Field(name=name, value=int(val, 16), comment=comment.strip(),
                          table=current, raw=val, note=run_note)
                self.tables[current][name] = f
                pending, last = [], f
                cont_col = line.index("--") if "--" in line else None
                continue

            # Table-of-tables entry, possibly spanning several lines.
            if buf or re.match(r"^\s*\w+\s*=\s*\{", line):
                buf.append(line)
                depth += line.count("{") - line.count("}")
                if depth > 0:
                    continue
                joined = " ".join(s.strip() for s in buf)
                buf, depth = [], 0
                gm = _GROUP_ENTRY_RE.match(joined)
                if gm:
                    lists = {k: _HEX_RE.findall(v)
                             for k, v in _GROUP_LIST_RE.findall(gm.group(2))}
                    if pending:
                        run_note = _join_comment_block(pending)
                    g = Group(name=gm.group(1), lists=lists,
                              comment=(gm.group(3) or "").strip(),
                              note=run_note, table=current)
                    self.groups.setdefault(current, {})[g.name] = g
                    pending, last = [], g
                    cont_col = None
                continue

            # Anything else (a non-entry line) ends every accumulator.
            pending, last, cont_col, run_note = [], None, None, ""

    def table_evidence(self, table: str) -> int:
        return self.TABLE_EVIDENCE.get(table, self.DEFAULT_TABLE_EVIDENCE)

    def _build_indexes(self) -> None:
        # offset -> [Field], for player-struct field resolution
        self.player_fields: dict[int, list[Field]] = {}
        for f in self.tables.get("Player", {}).values():
            self.player_fields.setdefault(f.value, []).append(f)
        # absolute address -> [Field]. A LIST, not a single entry: several
        # addresses carry more than one name and the collisions are meaningful.
        self.absolute: dict[int, list[Field]] = {}
        for tname, tbl in self.tables.items():
            if tname in self.OFFSET_TABLES:
                continue
            for f in tbl.values():
                if (tname, f.name) in self.NOT_ADDRESSES:
                    continue
                key = (self.SYSTEM_BASE + f.value
                       if tname in self.SYSTEM_OFFSET_TABLES else f.value)
                self.absolute.setdefault(key, []).append(f)

    # -- lookups ------------------------------------------------------------
    def player_field(self, offset: int) -> Field | None:
        got = self.player_fields.get(offset)
        return got[0] if got else None

    def names_at(self, addr: int) -> list[tuple[str, int, str, str]]:
        """Every name this address has: [(name, evidence, why, comment)].

        Sorted strongest first. Returning ALL of them is the point -- an
        address with two competing names is a fact about the knowledge base,
        and picking one silently is how the wrong meaning gets asserted.
        """
        out: list[tuple[str, int, str, str]] = []
        for f in self.absolute.get(addr, []):
            ev = self.table_evidence(f.table)
            out.append((f.name, ev, f"memory-map.lua {f.table}.{f.name}", f.comment))
        for who, base in (("P1", self.P1_BASE), ("P2", self.P2_BASE)):
            if base <= addr < base + self.STRIDE:
                for pf in self.player_fields.get(addr - base, []):
                    out.append((
                        f"{who}.{pf.name}", self.table_evidence("Player"),
                        f"memory-map.lua Player.{pf.name} "
                        f"(+0x{pf.value:X} from {who}_BASE)", pf.comment))
        out.sort(key=lambda t: -t[1])
        return out

    def resolve_absolute(self, addr: int):
        """An absolute RAM address -> (name, evidence, why, comment, aliases)."""
        names = self.names_at(addr)
        if names:
            name, ev, why, comment = names[0]
            aliases = [{"name": n, "evidence": EV_NAMES[e], "why": w}
                       for n, e, w, _ in names[1:]]
            return (name, ev, why, comment, aliases)
        for who, base in (("P1", self.P1_BASE), ("P2", self.P2_BASE)):
            if base <= addr < base + self.STRIDE:
                return (f"{who}+0x{addr - base:03X}", TENTATIVE,
                        f"inside the {who} struct, offset not named in "
                        f"memory-map.lua", "", [])
        return None


# ---------------------------------------------------------------------------
# annotations/vsavj.json
# ---------------------------------------------------------------------------
class Annotations:
    """16,453 Ghidra annotations.

    Two facts that bite regardless of which file this loads:
      * keys are "%06X" with no 0x prefix -- 0x14E8A must be looked up as
        "014E8A"; neither "14E8A" nor "00014E8A" exists.
      * `size` is the Ghidra DATA-item length, not a function extent. Every
        code label is size 1, including known functions. There is no call
        graph and no function end here.

    `hw_keyed` says which file this is. True for
    tools/rewrite_annotations_hw.py's output (keys are already hardware
    addresses -- no shift on any lookup). False for the raw vsavj.json Ghidra
    exports (keys need ghidra_addr()/true_addr() on every lookup, since that
    file is keyed by the shifted Ghidra address, not hardware). Prefer the hw
    file: see that script's docstring for why the shift is meant to happen
    once, not on every read forever.
    """

    def __init__(self, path: Path, hw_keyed: bool = False):
        self.path = path
        self.hw_keyed = hw_keyed
        self.raw: dict[str, dict] = json.loads(path.read_text())
        # Despite the name, `by_g` now holds whichever address space this
        # file is actually keyed by -- hardware if hw_keyed, else Ghidra.
        self.by_g: dict[int, dict] = {int(k, 16): v for k, v in self.raw.items()}
        self.sorted_g = sorted(self.by_g)

    def _key(self, hw_addr: int) -> int:
        return hw_addr if self.hw_keyed else ghidra_addr(hw_addr)

    def _unkey(self, k: int) -> int:
        return k if self.hw_keyed else true_addr(k)

    def at(self, hw_addr: int) -> dict | None:
        """Annotation for a HARDWARE address (converted internally)."""
        return self.by_g.get(self._key(hw_addr))

    def label(self, hw_addr: int) -> str | None:
        a = self.at(hw_addr)
        lab = (a or {}).get("label") or ""
        return lab or None

    def comment(self, hw_addr: int) -> str | None:
        a = self.at(hw_addr)
        c = (a or {}).get("comment") or ""
        return c or None

    def next_label_after(self, hw_addr: int, limit: int = 0x800) -> int | None:
        """Hardware address of the next NAMED annotation, for extent guessing.

        Needed because the JSON carries no function extent -- see class doc.
        """
        k = self._key(hw_addr)
        import bisect
        i = bisect.bisect_right(self.sorted_g, k)
        while i < len(self.sorted_g):
            cand = self.sorted_g[i]
            if cand - k > limit:
                return None
            if (self.by_g[cand].get("label") or ""):
                return self._unkey(cand)
            i += 1
        return None


# ---------------------------------------------------------------------------
# The merged view the translator actually talks to.
# ---------------------------------------------------------------------------
@dataclass
class Resolved:
    """A named thing, with how confident we are and WHY.

    `why` is mandatory in spirit: an unexplained name is exactly the kind of
    laundered guess this project's evidence model exists to prevent.
    """
    name: str
    evidence: int
    why: str
    kind: str = ""          # 'ram' | 'rom' | 'field'
    comment: str = ""
    aliases: list = field(default_factory=list)

    def to_json(self) -> dict:
        d = {"name": self.name, "evidence": EV_NAMES[self.evidence],
             "evidence_level": self.evidence, "why": self.why, "kind": self.kind}
        if self.comment:
            d["comment"] = self.comment
        if self.aliases:
            d["competing_names"] = self.aliases
        return d


class SymbolDB:
    def __init__(self, mmap: MemoryMap | None, anno: Annotations | None):
        self.mmap = mmap
        self.anno = anno

    @classmethod
    def load(cls) -> "SymbolDB":
        mp = memory_map_path()
        hw = annotations_hw_path()
        anno = Annotations(hw, hw_keyed=True) if hw else None
        if anno is None:
            ap = annotations_path()
            anno = Annotations(ap, hw_keyed=False) if ap else None
        return cls(MemoryMap(mp) if mp else None, anno)

    def sources(self) -> dict:
        return {
            "memory_map": str(self.mmap.path) if self.mmap else None,
            "annotations": str(self.anno.path) if self.anno else None,
            "annotations_hw_keyed": self.anno.hw_keyed if self.anno else None,
            "annotation_count": len(self.anno.by_g) if self.anno else 0,
        }

    def address(self, addr: int) -> Resolved | None:
        """Resolve any absolute address -- RAM or ROM."""
        # RAM first: memory-map.lua is authoritative there, and it resolves P1
        # fields that carry no Ghidra annotation at all.
        if addr >= 0xFF0000 and self.mmap:
            got = self.mmap.resolve_absolute(addr)
            if got:
                name, ev, why, comment, aliases = got
                if not comment and self.anno:
                    comment = self.anno.comment(addr) or ""
                # A Ghidra label for the same RAM address is corroboration,
                # not competition -- record it, and let agreement raise
                # confidence the way evidence.lua's observe() would.
                if self.anno:
                    glab = self.anno.label(addr)
                    if glab and glab.lower() not in name.lower():
                        aliases = aliases + [{
                            "name": glab, "evidence": EV_NAMES[MEASURED],
                            "why": f"Ghidra annotation at {ghidra_addr(addr):06X}"}]
                return Resolved(name, ev, why, "ram", comment, aliases)
        if self.anno:
            lab = self.anno.label(addr)
            com = self.anno.comment(addr) or ""
            if lab:
                kind = "ram" if addr >= 0xFF0000 else "rom"
                shifted = ghidra_addr(addr) != addr
                why = f"Ghidra annotation at {ghidra_addr(addr):06X}"
                if shifted:
                    why += f" (hardware 0x{addr:06X}, shift-corrected)"
                ev = MEASURED
                # `wiki_*` labels were scraped from the Mizuumi wiki page and
                # have NOT been verified against this ROM revision -- see the
                # docstring of tools/annotations_xref.py. They are worth
                # showing, but they must not carry the same weight as a name
                # this project confirmed live.
                if lab.startswith("wiki_"):
                    ev = TENTATIVE
                    why += "; scraped from the Mizuumi wiki, unverified " \
                           "against this ROM revision"
                return Resolved(lab, ev, why, kind, com)
            if com:
                return Resolved("", TENTATIVE,
                                f"Ghidra comment only at {ghidra_addr(addr):06X}",
                                "rom", com)
        return self.region(addr)

    # CPS2 address regions, from the wiki's CPS2 Memory Map table. Coarse on
    # purpose: naming the REGION is defensible, naming an individual port is
    # not, because the exact port assignments were not verified here. A
    # region-level answer beats rendering 0x804122 as a bare number, and it
    # beats inventing "IN1".
    REGIONS = (
        (0x000000, 0x400000, "program ROM"),
        (0x400000, 0x800000, "CPS2 object/video RAM region"),
        (0x800000, 0x900000, "CPS2 I/O and control-register region"),
        (0x900000, 0xA00000, "CPS2 palette/graphics register region"),
        (0xFF0000, 0x1000000, "main work RAM"),
    )

    def region(self, addr: int) -> Resolved | None:
        for lo, hi, what in self.REGIONS:
            if lo <= addr < hi:
                return Resolved(
                    "", TENTATIVE,
                    f"no symbol; address falls in the {what} "
                    f"(0x{lo:06X}-0x{hi - 1:06X}) per the wiki CPS2 memory map",
                    "region", f"unnamed location in the {what}")
        return None
