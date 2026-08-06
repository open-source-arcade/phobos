#!/usr/bin/env python3
"""Generate scripts/state/breakpoint-catalog.lua from the Ghidra annotation export.

MemoryMap.ExecHooks proves the pattern: five hand-found ROM addresses, each
hooked with memory.registerexec, each driving a real feature. Each one took an
RE session to find. The annotation export carries roughly six hundred more
named code addresses that nothing reads -- 584 of them tagged with a two-letter
character prefix. This turns those into a catalogue the Lua side can look up,
so hooking "Morrigan attempted Shadow Blade" is a lookup rather than an
investigation.

Everything generated here is `verified = false`. These addresses are inferred
from labels, not confirmed by observing a hook fire, and five proven addresses
must not become indistinguishable from six hundred inferred ones. ExecHooks
stays where it is and is NOT merged in; this tool only asserts the two agree
where they overlap.

Character prefixes come from the wiki JSONs' own `prefix` fields, not a list
hardcoded here -- the same key already joins char-moves headers
("-- PL1 (MO) FF8506") and the annotations ("MO_ShadowBlade_Attempt").

Usage:
    tools/gen_breakpoints.py            # write scripts/state/breakpoint-catalog.lua
    tools/gen_breakpoints.py --check    # report only, don't write (CI-friendly)
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from annotations_xref import find_annotations, load_annotations  # noqa: E402
from addr_lint import MAP_PATH, RAM_LO, REPO  # noqa: E402

OUT = REPO / "scripts" / "state" / "breakpoint-catalog.lua"
VERIFIED = REPO / "breakpoint-verified.json"

PREFIXED = re.compile(r"^([A-Z]{2})[_-]")

RESULTS = {"verified", "disproved", "ambiguous", "unreached"}


def load_verified() -> tuple[dict[int, dict], list[str]]:
    """The verification overlay, address -> entry, plus any problems found.

    Kept OUT of the generated catalogue's source of truth on purpose: the
    catalogue is regenerated wholesale from the annotation export, so a
    `verified = true` typed into it survives until the next regeneration and
    then disappears with no error. This file is where a result that cost a live
    run gets to persist.
    """
    problems: list[str] = []
    if not VERIFIED.exists():
        return {}, problems
    try:
        doc = json.loads(VERIFIED.read_text())
    except (OSError, json.JSONDecodeError) as e:
        return {}, [f"{VERIFIED.name} could not be read: {e}"]
    out: dict[int, dict] = {}
    for i, e in enumerate(doc.get("entries", [])):
        raw = e.get("address")
        if not isinstance(raw, str):
            problems.append(f"entry {i}: address must be a hex string, got {raw!r}")
            continue
        try:
            addr = int(raw, 16)
        except ValueError:
            problems.append(f"entry {i}: address {raw!r} is not hex")
            continue
        result = e.get("result")
        if result not in RESULTS:
            problems.append(
                f"{raw}: result {result!r} is not one of {sorted(RESULTS)}")
            continue
        if addr in out:
            # Two rows for one address is a merge that lost, and silently
            # picking one would hide it -- which is the exact failure mode the
            # overlay's own readme warns about.
            problems.append(f"{raw}: appears twice in the overlay")
            continue
        out[addr] = e
    return out, problems


def find_wiki_dir() -> Path | None:
    """Directory of per-character wiki JSONs, located by content.

    Each file carries its own {"character": ..., "prefix": ...}, which is where
    the character-code vocabulary comes from.
    """
    env = os.environ.get("VSAV_WIKI_JSON")
    if env:
        p = Path(env)
        return p if p.is_dir() else None
    home = Path.home()
    for root in (home / "dev" / "anita", home / "dev"):
        if not root.is_dir():
            continue
        try:
            entries = sorted(root.iterdir())
        except OSError:
            continue
        for entry in entries:
            cand = entry / "wiki"
            if cand.is_dir() and any(cand.glob("*.json")):
                return cand
    return None


# Real characters the wiki has no page for, so their prefix can't be learned
# from the JSONs. Both are variants rather than roster entries: Oboro Bishamon
# is a boss form, Hyper Zabel a variant -- charMoves.lua carries "Hyper Zabel"
# and "Oboro" commented out for the same reason. Listed explicitly rather than
# silently dropped, since they do have labelled addresses (OB in particular has
# a full 11-entry attempt run).
EXTRA_PREFIXES = {"OB": "Oboro Bishamon", "HZ": "Hyper Zabel"}


def character_prefixes() -> dict[str, str]:
    """prefix -> character name, from the wiki JSONs themselves."""
    wiki = find_wiki_dir()
    out: dict[str, str] = {}
    if not wiki:
        return out
    for f in sorted(wiki.glob("*.json")):
        try:
            d = json.loads(f.read_text())
        except (OSError, json.JSONDecodeError):
            continue
        pref, name = d.get("prefix"), d.get("character")
        if pref and name:
            out[pref] = name
    for pref, name in EXTRA_PREFIXES.items():
        out.setdefault(pref, name)
    return out


def classify(label: str) -> str:
    """Sort a label into a kind. Derived from label SHAPE, and deliberately
    coarse -- the point is to make the catalogue filterable, not to assert what
    each address does."""
    low = label.lower()
    if label.endswith("_Attempt"):
        return "attempt"          # per-character input dispatch
    if low.endswith("_anim_table"):
        return "anim_table"       # per-character animation/move data base
    if "chance" in low and ("table" in low or "tbl" in low):
        return "chance_table"     # win-pose / taunt RNG
    if "table" in low or "tbl" in low:
        return "table"
    return "handler"


def execHook_addresses() -> dict[str, int]:
    """The hand-verified ExecHooks, parsed straight from memory-map.lua."""
    text = MAP_PATH.read_text()
    m = re.search(r"MemoryMap\.ExecHooks\s*=\s*\{(.*?)\n\}", text, re.S)
    if not m:
        return {}
    return {name: int(val, 16)
            for name, val in re.findall(r"([A-Z_0-9]+)\s*=\s*(0x[0-9A-Fa-f]+)", m.group(1))}


def collect(ann: dict[int, dict], prefixes: dict[str, str]) -> list[dict]:
    rows = []
    for addr, e in ann.items():
        label = (e.get("label") or "").strip()
        if not label:
            continue
        if addr >= RAM_LO:
            continue                     # work RAM belongs in memory-map.lua
        m = PREFIXED.match(label)
        char = m.group(1) if m and m.group(1) in prefixes else None
        if char is None:
            continue                     # character-scoped entries only, for now
        rows.append({
            "name": label,
            "address": addr,
            "char": char,
            "character": prefixes[char],
            "kind": classify(label),
            "comment": " ".join((e.get("comment") or "").split()),
        })
    rows.sort(key=lambda r: (r["char"], r["address"]))
    return rows


def lua_escape(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"')


def render(rows: list[dict], src: Path, prefixes: dict[str, str]) -> str:
    by_kind: dict[str, int] = {}
    for r in rows:
        by_kind[r["kind"]] = by_kind.get(r["kind"], 0) + 1
    kinds = ", ".join(f"{k}={v}" for k, v in sorted(by_kind.items()))
    n_verified = sum(1 for r in rows if r.get("verified"))

    out = [
        "--[[",
        "  GENERATED FILE -- do not edit by hand.",
        "  Regenerate with: tools/gen_breakpoints.py",
        "",
        f"  Source: {src.name} (Ghidra annotation export), {len(rows)} character-scoped",
        f"  code addresses. Kinds: {kinds}.",
        "",
        f"  VERIFIED: {n_verified} of {len(rows)}. Everything else is inferred from its",
        "  label, NOT confirmed by watching a hook fire. `verified = true` is set",
        "  ONLY from breakpoint-verified.json, which the generator merges by",
        "  address -- editing this file by hand loses the edit at the next",
        "  regeneration, silently. Entries carrying result = \"disproved\" /",
        "  \"ambiguous\" were checked and FAILED, which is different from unchecked.",
        "  MemoryMap.ExecHooks remains the separate, hand-verified set; the two are",
        "  deliberately not merged.",
        "",
        "  A `<XX>_..._Attempt` ENTRY IS NOT AN INITIATION BREAKPOINT. [ROM] It is",
        "  one recogniser in the character's straight-line special-attempt block,",
        "  walked top to bottom on every actionable tick, so it fires constantly",
        "  whether or not a move comes out (measured at ~2.55 hits/frame while",
        "  idle). The initiation event is the recogniser's BRANCH TARGET -- the",
        "  move's handler, kind = \"handler\" here, and carried per character per",
        "  move id as `handler` in scripts/state/input-checks.lua's MOVE_MOTION.",
        "",
        "  Character codes come from the wiki JSONs' own `prefix` fields, the same",
        "  key char-moves headers use (\"-- PL1 (MO) FF8506\").",
        "",
        "  Use scripts/core/breakpoints.lua to filter/arm these rather than",
        "  indexing this table directly.",
        "]]",
        "",
        "return {",
        "  meta = {",
        f'    source = "{lua_escape(src.name)}",',
        f"    count = {len(rows)},",
        f"    characters = {len(prefixes)},",
        "  },",
        "  entries = {",
    ]
    for r in rows:
        parts = [
            f'name = "{lua_escape(r["name"])}"',
            f'address = 0x{r["address"]:06X}',
            f'char = "{r["char"]}"',
            f'kind = "{r["kind"]}"',
            "verified = true" if r.get("verified") else "verified = false",
        ]
        # A result other than `verified` is carried through rather than dropped:
        # an address nobody has checked and one that FAILED its check must not
        # look identical in the catalogue.
        if r.get("result") and r["result"] != "verified":
            parts.append(f'result = "{lua_escape(r["result"])}"')
        if r.get("evidence"):
            parts.append(f'evidence = "{lua_escape(r["evidence"])}"')
        line = "    {" + ", ".join(parts) + "}"
        comment = r["comment"]
        if r.get("result"):
            stamp = f'{r["result"]} {r.get("date", "")}'.strip()
            comment = (comment + "  " if comment else "") + f"[{stamp}]"
        if comment:
            line += ",  -- " + comment[:100]
        else:
            line += ","
        out.append(line)
    out += ["  },", "}", ""]
    return "\n".join(out)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true", help="report only; don't write")
    a = ap.parse_args()

    src = find_annotations()
    if not src:
        print("gen_breakpoints: no annotations found. Set $VSAV_ANNOTATIONS.", file=sys.stderr)
        return 2
    prefixes = character_prefixes()
    if not prefixes:
        print("gen_breakpoints: no wiki JSONs found (need their `prefix` fields). "
              "Set $VSAV_WIKI_JSON.", file=sys.stderr)
        return 2

    ann = load_annotations(src)
    rows = collect(ann, prefixes)

    # ------------------------------------------------------------------
    # Merge the verification overlay
    # ------------------------------------------------------------------
    verified, problems = load_verified()
    by_addr = {r["address"]: r for r in rows}
    unmatched = []
    for addr, e in verified.items():
        row = by_addr.get(addr)
        if row is None:
            # Allowed only when the entry SAYS it is off-catalogue. Otherwise a
            # typo'd address would sit here forever looking like a result.
            if e.get("catalogued") is False:
                unmatched.append((addr, e, True))
            else:
                unmatched.append((addr, e, False))
                problems.append(
                    f"0x{addr:06X} ({e.get('name')}) matches no catalogue row. "
                    f"If that is deliberate, set \"catalogued\": false.")
            continue
        row["verified"] = e["result"] == "verified"
        row["result"] = e["result"]
        row["evidence"] = e.get("evidence")
        row["date"] = e.get("date")

    # Cross-check against the FULL annotation set, not just the generated rows.
    # Checking only the generated set would be vacuous: ExecHooks addresses are
    # system handlers with no character prefix, so none of them can appear there
    # by construction, and the guard could never fail.
    #
    # What this actually measures is how much the two knowledge sets overlap --
    # and the answer is: barely. Most hand-found hooks are absent from the
    # annotations entirely, and one of the few present is labelled 'return', a
    # disassembly artifact rather than a name. So this catalogue ADDS to the
    # hand-verified work rather than subsuming it, which is the real reason not
    # to merge the two.
    hooks = execHook_addresses()
    named = {r["address"]: r["name"] for r in rows}
    print(f"annotations: {src}")
    print(f"characters:  {len(prefixes)} ({', '.join(sorted(prefixes))})")
    print(f"entries:     {len(rows)}")
    by_kind: dict[str, int] = {}
    for r in rows:
        by_kind[r["kind"]] = by_kind.get(r["kind"], 0) + 1
    for k, v in sorted(by_kind.items(), key=lambda x: -x[1]):
        print(f"  {k:14} {v}")
    print(f"\nExecHooks cross-check ({len(hooks)} hand-verified, vs all "
          f"{len(ann)} annotations):")
    known = 0
    for n, v in sorted(hooks.items(), key=lambda x: x[1]):
        e = ann.get(v)
        if not e:
            print(f"  0x{v:06X}  {n:29} annotations don't know it")
            continue
        known += 1
        label = (e.get("label") or "").strip() or "(no label)"
        # A bare 'return'/'sub_xxxx' is Ghidra's own disassembly output, not a
        # name someone chose -- worth flagging so it isn't mistaken for a match.
        artifact = " [generic disassembly label]" if re.fullmatch(
            r"return|sub_[0-9a-fA-F]+|LAB_[0-9a-fA-F]+", label) else ""
        print(f"  0x{v:06X}  {n:29} {label!r}{artifact}")
    print(f"  -> {known}/{len(hooks)} of the hand-verified hooks appear in the "
          f"annotations at all.")

    # ------------------------------------------------------------------
    # Verification coverage -- printed with its DENOMINATOR, always
    # ------------------------------------------------------------------
    counts: dict[str, int] = {}
    for r in rows:
        if r.get("result"):
            counts[r["result"]] = counts.get(r["result"], 0) + 1
    attempts = sum(1 for r in rows if r["kind"] == "attempt")
    handlers = sum(1 for r in rows if r["kind"] == "handler")
    print(f"\nverification overlay ({VERIFIED.name}): {len(verified)} entr"
          f"{'y' if len(verified) == 1 else 'ies'}")
    for k in sorted(counts):
        print(f"  {k:12} {counts[k]}")
    for addr, e, deliberate in unmatched:
        tag = "off-catalogue, declared" if deliberate else "NO CATALOGUE ROW"
        print(f"  0x{addr:06X}  {e.get('name', '?'):32} {tag}")
    done = counts.get("verified", 0)
    print(f"  -> {done} of {len(rows)} catalogue entries are verified "
          f"({handlers} handlers and {attempts} attempt/recogniser entries in "
          f"the file).")
    if problems:
        print("\noverlay PROBLEMS:")
        for p in problems:
            print(f"  FAIL {p}")

    if a.check:
        return 1 if problems else 0
    if problems:
        print("\nrefusing to write with a broken overlay.", file=sys.stderr)
        return 1

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(render(rows, src, prefixes))
    print(f"\nwrote {OUT.relative_to(REPO)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
