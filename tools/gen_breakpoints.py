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

PREFIXED = re.compile(r"^([A-Z]{2})[_-]")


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

    out = [
        "--[[",
        "  GENERATED FILE -- do not edit by hand.",
        "  Regenerate with: tools/gen_breakpoints.py",
        "",
        f"  Source: {src.name} (Ghidra annotation export), {len(rows)} character-scoped",
        f"  code addresses. Kinds: {kinds}.",
        "",
        "  Every entry here is verified = false. These addresses are inferred from",
        "  their labels, NOT confirmed by watching a hook fire. Flip an entry to",
        "  verified only after observing it live -- and note that",
        "  MemoryMap.ExecHooks is the separate, hand-verified set. The two are",
        "  deliberately not merged: five proven addresses should not become",
        "  indistinguishable from several hundred inferred ones.",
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
            "verified = false",
        ]
        line = "    {" + ", ".join(parts) + "}"
        if r["comment"]:
            line += ",  -- " + r["comment"][:70]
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

    if a.check:
        return 0

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(render(rows, src, prefixes))
    print(f"\nwrote {OUT.relative_to(REPO)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
