#!/usr/bin/env python3
"""Read bytes out of the VSAV program image via Ghidra, as a library.

WHY THIS EXISTS
    Extracting a ROM table used to mean hand-typing an analyzeHeadless
    invocation with absolute paths to the Ghidra install and the project:

        /home/nbee/dev/ghidra/build/dist/ghidra_12.1_DEV/support/analyzeHeadless \\
            /home/nbee/dev/vsav_knowledge vsavj -process -readOnly -noanalysis \\
            -scriptPath .../tools/ghidra -postScript DumpBytes.py 8e60 8ec0 out.json

    That is slow (~30s per call), unmemorable, and hardcodes paths between
    checkouts -- which this project has been bitten by repeatedly, and is
    why lemalta resolves its siblings by CONTENT rather than by name. Same
    rule applies here.

RESOLUTION (env first, then content, never a hardcoded path)
    Ghidra install : $GHIDRA_HOME, else a directory containing
                     support/analyzeHeadless found under the usual roots.
    Project        : $GHIDRA_PROJLOC + $GHIDRA_PROJECT, else a *.gpr found
                     under those roots -- PREFERRING one named for this
                     game. That preference is load-bearing, not cosmetic:
                     this machine holds both vsavj.gpr and revsav.gpr, and
                     picking alphabetically silently reads a DIFFERENT
                     program image. Addresses would still resolve and the
                     bytes would still look plausible, which is the worst
                     kind of wrong. Set $GHIDRA_PROJECT to be explicit.
    These are the same markers lemalta uses (_PATH_MARKERS), so a machine
    configured for one is configured for both.

CACHING
    Dumps are cached under .ghidra-cache/ (gitignored) keyed by range.
    A dump is a pure function of the program image, so a hit is always
    valid; --refresh forces a re-read. This turns a 30-second round trip
    into an instant one, which is the difference between "extract the
    table once" and "explore the ROM".

USE AS A LIBRARY
    from ghidra_rom import dump, u32
    b = dump(0x8E6C, 0x8EAC)          # list of ints
    pattern = u32(b, 0x8E6C, 0x8E8C)  # big-endian longword at an address

USE AS A CLI
    tools/ghidra_rom.py 8e6c 8eac              # hexdump
    tools/ghidra_rom.py 8e6c 8eac --json out.json
    tools/ghidra_rom.py 8e6c 8eac --refresh    # ignore the cache

The image is the decrypted big-endian m68k program at its live addresses,
so offsets here match the emulator, annotations/vsavj.json, and the RE
wiki -- no rebasing needed.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
CACHE = REPO / ".ghidra-cache"
DUMP_SCRIPT = "DumpBytes.py"

# Roots searched when the env vars are unset. Deliberately shallow: a
# deep filesystem walk looking for Ghidra is slower than just asking.
SEARCH_ROOTS = [Path.home() / "dev", Path.home(), Path("/opt")]


def _manifest() -> dict:
    """`[paths]` from lemalta's workspace manifest, or {}.

    THE MANIFEST IS THE AUTHORITY AND NOTHING HERE WAS READING IT.
    `lemalta/CLAUDE.md` says `[paths]` in `$XDG_CONFIG_HOME/fbneo-lemalta.toml`
    is "the single answer to 'where is checkout X', for lemalta AND FOR THE
    SIBLING REPOS THAT READ IT ... Readers in the other repos resolve that path
    with nothing but `tomllib`". `[MEASURED 2026-08-08]` there were no such
    readers: `grep -rl fbneo-lemalta` across phobos, fbneo-rr and vsav-knowledge
    returned nothing, while the file on this machine carries all five keys
    correctly filled in. The claim described an intention.

    This is phobos's half of making it true. The three resolvers below each
    walked the filesystem for something the manifest already answers, and the
    walk is also how the env-var disagreement stayed invisible: it worked
    anyway, on this machine, by finding the checkout next door.

    PRECEDENCE, matching what lemalta documents: env > manifest > content scan.
    The manifest supplies a CANDIDATE, never an answer -- every caller still
    checks the content it expects to find there (roms/vsavj.zip,
    support/analyzeHeadless, *.gpr), which is this module's own rule and the
    reason a stale entry degrades to a scan instead of to a wrong path.

    Stdlib only (`tomllib`, 3.11+), so `tools/deps.py --check` stays green and
    this still runs on a bare clone.
    """
    try:
        import tomllib
    except ImportError:      # a 3.10 or older interpreter: fall through to the scan
        return {}
    xdg = os.environ.get("XDG_CONFIG_HOME")
    candidates = []
    if xdg:
        candidates.append(Path(xdg) / "fbneo-lemalta.toml")
    candidates.append(Path.home() / ".config" / "fbneo-lemalta.toml")
    for path in candidates:
        try:
            with open(path, "rb") as fh:
                data = tomllib.load(fh)
        except (OSError, ValueError):
            continue
        paths = data.get("paths")
        if isinstance(paths, dict):
            return paths
    return {}


def _manifest_path(key: str) -> Path | None:
    v = _manifest().get(key)
    return Path(v) if isinstance(v, str) and v else None

# The program image this repo's addresses refer to. vsavj is the Japanese
# VSAV set the annotations and the RE wiki are written against.
PREFERRED_PROJECTS = ("vsavj",)


class GhidraNotFound(RuntimeError):
    """Raised with the exact fix, rather than a bare 'not found'."""


def find_ghidra_home() -> Path:
    env = os.environ.get("GHIDRA_HOME")
    if env:
        p = Path(env)
        if (p / "support" / "analyzeHeadless").exists():
            return p
        raise GhidraNotFound(
            f"GHIDRA_HOME={env} has no support/analyzeHeadless")
    # The manifest before the walk, and validated the same way the env var is:
    # a `ghidra_home` that no longer has support/analyzeHeadless degrades to the
    # search rather than raising about a path the user did not type.
    m = _manifest_path("ghidra_home")
    if m and (m / "support" / "analyzeHeadless").exists():
        return m
    # Depth-limited rather than a full walk: a source build nests the
    # install several levels down (e.g. ~/dev/ghidra/build/dist/ghidra_X),
    # while a release tarball sits right at the root. Search increasing
    # depth and stop at the first hit; sorted() picks the highest version
    # when several are present.
    for root in SEARCH_ROOTS:
        if not root.is_dir():
            continue
        for depth in range(0, 5):
            pat = "*/" * depth + "support/analyzeHeadless"
            try:
                hits = sorted(root.glob(pat))
            except OSError:
                continue
            if hits:
                return hits[-1].parent.parent
    raise GhidraNotFound(
        "no Ghidra install found. Set GHIDRA_HOME to the directory "
        "containing support/analyzeHeadless.")


def find_project() -> tuple[Path, str]:
    """(project_location, project_name) -- the two analyzeHeadless wants."""
    loc = os.environ.get("GHIDRA_PROJLOC")
    name = os.environ.get("GHIDRA_PROJECT")
    if loc and name:
        return Path(loc), name
    # `ghidra_projloc` is a manifest key too, and it is the one most worth
    # having: the projects live outside every SEARCH_ROOT on this machine
    # (/home/nbee/dev/vsav_knowledge), so without it the glob below is three
    # passes that find nothing.
    if not loc:
        m = _manifest_path("ghidra_projloc")
        if m and m.is_dir():
            loc = str(m)
            if name:
                return m, name
    roots = [Path(loc)] if loc else SEARCH_ROOTS
    for root in roots:
        if not root.is_dir():
            continue
        for pat in ("*.gpr", "*/*.gpr", "*/*/*.gpr"):
            hits = sorted(root.glob(pat))
            if not hits:
                continue
            # Prefer a project named for the game this repo is about; a
            # sibling project (revsav) would otherwise win on sort order
            # and be read without complaint.
            for want in PREFERRED_PROJECTS:
                for h in hits:
                    if h.stem == want:
                        return h.parent, h.stem
            if len(hits) > 1:
                names = ", ".join(sorted(h.stem for h in hits))
                raise GhidraNotFound(
                    f"several Ghidra projects found ({names}) and none match "
                    f"{PREFERRED_PROJECTS}. Set GHIDRA_PROJECT to choose -- "
                    "reading the wrong image yields plausible, wrong bytes.")
            return hits[0].parent, hits[0].stem
    raise GhidraNotFound(
        "no Ghidra project (*.gpr) found. Set GHIDRA_PROJLOC to its "
        "directory and GHIDRA_PROJECT to its name.")


def _cache_path(start: int, end: int) -> Path:
    return CACHE / f"{start:06X}-{end:06X}.json"


# The whole decrypted program image, dumped once and then seeked into.
IMAGE = CACHE / "program-image.bin"
IMAGE_LO, IMAGE_HI = 0x000000, 0x400000

#[[ THE GHIDRA IMAGE IS SHIFTED, AND THE HARDWARE IS THE ARBITER.
#
# The Ghidra program image is a hand-assembled artifact whose addresses drift
# from the real ROM in three regions. Measured by locating Ghidra byte
# signatures inside an mbdcps2 decryption of vsavj, and confirmed against LIVE
# reads through the emulator:
#
#     0x000000..0x15C000   +0
#     0x15C000..0x1CBE00   +0x1C   (28)
#     0x1CBE00..0x400000   +0xF4   (244)
#
# The second boundary was first put at 0x1E0000 from a 16KB scan, which was
# too coarse: Aulbath's table at 0x1D8D8E sits below it and needs +0xF4, and
# with the wrong boundary his character decoded to ZERO animations. Re-scanned
# at 0x200 resolution.
#
# So an annotation that says AN_anim_table is at 0x18AF7A means 0x18AF96 on
# the hardware. Demitri sits in the +0 region, which is why everything built
# on him worked and Anakaris did not -- his animation walk was reading 28
# bytes off, producing data that decoded as garbage.
#
# The +0xF4 figure was independently reported by a radare2 investigation
# comparing mbdcps2 against Ghidra; this measured it a second way and agrees.
TRUE_IMAGE = CACHE / "program-image-true.bin"
SHIFTS = ((0x000000, 0x15C000, 0x00), (0x15C000, 0x1CBE00, 0x1C),
          (0x1CBE00, 0x400000, 0xF4))

# ---------------------------------------------------------------------------
# The DATA view, for reads below 0x100000.
#
# docs/game-loop.md's own open-questions list (#2) named this: dump() above
# only ever returns TRUE_IMAGE, the decrypted/opcode view. Below 0x100000
# that is the WRONG image for a data table -- CPS2 decryption applies to
# instruction fetches only, so a data read there sees the raw ROM, and
# 1,044,428 of the first 1,048,576 bytes differ between the two views. The
# per-character pointer tables at 0xBCE7A and its siblings live in exactly
# this region.
#
# This was fixed once already, but only as a private copy inside
# tools/anim_names_from_rom.py -- the fix other tools most needed to find
# lived somewhere they had no reason to look. Promoted here so any consumer
# of this module (not just that one script) gets it via dump_data()/
# data_image(), the same way TRUE_IMAGE-backed dump() is already shared.
# ---------------------------------------------------------------------------
DATA_IMAGE = CACHE / "program-image-data.bin"
ROM_PARTS = ["vm3j.03d", "vm3j.04d", "vm3j.05a", "vm3j.06b",
             "vm3j.07b", "vm3j.08a", "vm3j.09b", "vm3j.10b"]


def _find_fbneo_rr() -> Path | None:
    """Locate the fbneo-rr checkout BY CONTENT (roms/vsavj.zip), not a
    hardcoded path -- same rule as find_ghidra_home()/find_project() in this
    module and repos.py in vsav-knowledge: these checkouts have been renamed
    and regrouped before, and every hardcoded path broke."""
    # BOTH NAMES, because there were two and they disagreed. `[MEASURED
    # 2026-08-08]` lemalta resolves this checkout from `$FBNEO_REPO` and this
    # module read `$FBNEO_RR_REPO`, so setting either one moved half the
    # workspace and left the other half scanning -- and the scan finding the
    # right answer anyway is why nobody noticed. `$FBNEO_RR_REPO` still wins
    # when both are set: it names this checkout specifically, and lemalta's own
    # `$FBNEO_REPO` is subject to a containment rule (see lemalta/CLAUDE.md)
    # that has no meaning here.
    for name in ("FBNEO_RR_REPO", "FBNEO_REPO"):
        env = os.environ.get(name)
        if env and (Path(env) / "roms" / "vsavj.zip").is_file():
            return Path(env)
    # Then the manifest, which is the authority and which nothing here read.
    m = _manifest_path("fbneo_rr")
    if m and (m / "roms" / "vsavj.zip").is_file():
        return m
    for root in (Path.home() / "dev" / "anita", Path.home() / "dev", Path.home()):
        if not root.is_dir():
            continue
        for cand in root.glob("*/roms/vsavj.zip"):
            return cand.parent.parent
    return None


def data_image() -> bytes:
    """The ROM as DATA reads see it -- byte-swapped per 16-bit word, and (for
    a caller who cares) the correct view below 0x100000 where TRUE_IMAGE is
    the decrypted/opcode view instead. See the module note above.

    Cached the same way TRUE_IMAGE is: derived, 4MB, deleted to force a
    re-fetch rather than checked in.
    """
    if DATA_IMAGE.exists():
        return DATA_IMAGE.read_bytes()
    fbneo_rr = _find_fbneo_rr()
    if not fbneo_rr:
        raise GhidraNotFound(
            "data_image: fbneo-rr checkout not found (need roms/vsavj.zip). "
            "Set $FBNEO_RR_REPO.")
    import zipfile, array
    with zipfile.ZipFile(fbneo_rr / "roms" / "vsavj.zip") as z:
        raw = b"".join(z.read(n) for n in ROM_PARTS)
    a = array.array("H")
    a.frombytes(raw)
    a.byteswap()
    DATA_IMAGE.parent.mkdir(parents=True, exist_ok=True)
    DATA_IMAGE.write_bytes(a.tobytes())
    return a.tobytes()


def dump_data(start: int, end: int) -> list[int]:
    """dump()'s counterpart for the data view: bytes in [start, end) as a
    DATA read sees them, not an instruction fetch. Use this, never dump(),
    for any table below 0x100000 -- see the module note above."""
    if end <= start:
        raise ValueError(f"empty range 0x{start:X}..0x{end:X}")
    return list(data_image()[start:end])


def ghidra_addr(true: int) -> int:
    """Inverse of true_addr: a hardware address back to its Ghidra one.

    Needed because the ANNOTATIONS are keyed by Ghidra address. Looking a
    label up by a corrected address finds nothing, which silently emptied the
    cross-character name agreement.
    """
    for lo, hi, s in SHIFTS:
        if lo + s <= true < hi + s:
            return true - s
    return true


def true_addr(ghidra_addr: int) -> int:
    """Where a Ghidra/annotation address actually lives on the hardware."""
    for lo, hi, s in SHIFTS:
        if lo <= ghidra_addr < hi:
            return ghidra_addr + s
    return ghidra_addr


def has_true_image() -> bool:
    return TRUE_IMAGE.exists() and TRUE_IMAGE.stat().st_size >= IMAGE_HI


def _ensure_image(quiet: bool = True) -> bool:
    """Materialise the flat image, once. True if it is usable.

    Every dump() call was a separate analyzeHeadless invocation -- measured at
    6.2s each on this machine, dominated by JVM startup rather than by the
    read. But bulk byte reads are ALL this module does, and a dump is a pure
    function of the image, so the image can be fetched once and every later
    read becomes a file seek.

    Kept as a cache rather than a checked-in artifact: it is 4MB and derived,
    and a stale copy would be far worse than a slow one. Delete it to force a
    re-fetch.
    """
    if IMAGE.exists() and IMAGE.stat().st_size >= IMAGE_HI - IMAGE_LO:
        return True
    try:
        data = _dump_via_ghidra(IMAGE_LO, IMAGE_HI, quiet=quiet)
    except GhidraNotFound:
        return False        # caller falls back to per-range dumps
    CACHE.mkdir(parents=True, exist_ok=True)
    IMAGE.write_bytes(bytes(data))
    return True


# CPS2 encrypts only the first megabyte, and it encrypts INSTRUCTION FETCHES.
# So below this line the 68000 sees two different images: code and PC-relative
# reads get the decrypted bytes, reads through an address register get the raw
# ROM. 1,044,428 of the first 1,048,576 bytes differ between them. Above it the
# two agree except for the single word AT the boundary.
CPS2_OPCODE_ONLY_BELOW = 0x100000


class AmbiguousView(ValueError):
    """A read below 0x100000 that did not say whether it wants code or data."""


def dump(start: int, end: int, refresh: bool = False,
         quiet: bool = True, view: str | None = None) -> list[int]:
    """Bytes in [start, end). Cached; a dump is a pure function of the image.

    `view` is REQUIRED below 0x100000 and ignored above it:

        view="code"  the decrypted/opcode image - disassembly, instruction
                     fetches, and PC-relative tables (the operand travels
                     with the instruction, so it decrypts with it).
        view="data"  the raw ROM as byte-swapped words - any table the running
                     game reaches through an address register.

    Refusing to guess is the whole point. Both views return plausible-looking
    bytes, so picking the wrong one does not fail - it returns garbage that
    reads as data and gets published. That cost this project a full
    investigation once (the per-character tables at 0xBCE7A came back as
    noise), and docs/game-loop.md carried it as an open hazard the tool "has
    no way to warn you" about. Now it does.
    """
    if end <= start:
        raise ValueError(f"empty range 0x{start:X}..0x{end:X}")

    if start < CPS2_OPCODE_ONLY_BELOW:
        if view is None:
            raise AmbiguousView(
                f"0x{start:X}..0x{end:X} lies below 0x{CPS2_OPCODE_ONLY_BELOW:X}, "
                "where the opcode and data views of this ROM are different "
                "images (1,044,428 of the first 1,048,576 bytes differ).\n"
                "  Say which you want:\n"
                '    dump(start, end, view="code")   disassembly, instruction '
                "fetches, PC-relative tables\n"
                '    dump(start, end, view="data")   a table the game reaches '
                "through an address register\n"
                "  (or call dump_data() directly for the data view).\n"
                "  Guessing is not safe here: both views return plausible bytes, "
                "so the wrong one is silently wrong rather than an error."
            )
        if view not in ("code", "data"):
            raise ValueError(f'view must be "code" or "data", got {view!r}')
        if view == "data":
            if end > CPS2_OPCODE_ONLY_BELOW:
                raise ValueError(
                    f"0x{start:X}..0x{end:X} straddles 0x{CPS2_OPCODE_ONLY_BELOW:X}; "
                    "split it, the two halves need different views")
            return dump_data(start, end)
    cached = _cache_path(start, end)
    if cached.exists() and not refresh:
        return json.loads(cached.read_text())["bytes"]

    # Seek into the flat image when we have one. Falls through to a per-range
    # Ghidra call if it cannot be built, so a machine without a working
    # project degrades to the old behaviour rather than failing outright.
    # Prefer the TRUE image when present: it matches the hardware everywhere,
    # including the regions where Ghidra's drifts. Addresses passed here are
    # hardware addresses; run annotation addresses through true_addr() first.
    if not refresh and IMAGE_LO <= start and end <= IMAGE_HI and has_true_image():
        with TRUE_IMAGE.open("rb") as fh:
            fh.seek(start - IMAGE_LO)
            b = fh.read(end - start)
        if len(b) == end - start:
            return list(b)

    if not refresh and IMAGE_LO <= start and end <= IMAGE_HI and _ensure_image(quiet):
        with IMAGE.open("rb") as fh:
            fh.seek(start - IMAGE_LO)
            b = fh.read(end - start)
        if len(b) == end - start:
            return list(b)

    return _dump_via_ghidra(start, end, quiet=quiet, cache_to=cached)


def _dump_via_ghidra(start: int, end: int, quiet: bool = True,
                     cache_to: Path | None = None) -> list[int]:
    home = find_ghidra_home()
    loc, name = find_project()
    CACHE.mkdir(parents=True, exist_ok=True)
    out = CACHE / f"{start:06X}-{end:06X}.raw.json"

    cmd = [
        str(home / "support" / "analyzeHeadless"), str(loc), name,
        "-process", "-readOnly", "-noanalysis",
        "-scriptPath", str(HERE / "ghidra"),
        "-postScript", DUMP_SCRIPT, f"{start:x}", f"{end:x}", str(out),
    ]
    if not quiet:
        print("  " + " ".join(cmd), file=sys.stderr)
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if not out.exists():
        raise GhidraNotFound(
            "analyzeHeadless produced no dump.\n"
            f"  ghidra : {home}\n  project: {loc} / {name}\n"
            f"  stderr : {proc.stderr[-600:]}")
    data = json.loads(out.read_text())
    if cache_to is not None:
        cache_to.write_text(json.dumps(data))
    out.unlink(missing_ok=True)
    return data["bytes"]


def u8(b: list[int], base: int, addr: int) -> int:
    return b[addr - base]


def u16(b: list[int], base: int, addr: int) -> int:
    o = addr - base
    return (b[o] << 8) | b[o + 1]


def u32(b: list[int], base: int, addr: int) -> int:
    """Big-endian longword -- the m68k's native order, and the ROM's."""
    o = addr - base
    return (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]


def hexdump(b: list[int], base: int, width: int = 16) -> str:
    lines = []
    for off in range(0, len(b), width):
        row = " ".join(f"{v:02X}" for v in b[off:off + width])
        lines.append(f"0x{base + off:06X}: {row}")
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("start", nargs="?", help="start address, hex")
    ap.add_argument("end", nargs="?", help="end address (exclusive), hex")
    ap.add_argument("--json", help="also write the raw dump here")
    ap.add_argument("--refresh", action="store_true", help="ignore the cache")
    ap.add_argument("--code", action="store_true",
                    help="read the OPCODE view -- disassembly, instruction "
                         "fetches, PC-relative tables. Required below "
                         "0x100000, where the two views are different images.")
    ap.add_argument("--data", action="store_true",
                    help="read the DATA view -- any table the running game "
                         "reaches through an address register. Required below "
                         "0x100000. Above it the views agree and neither flag "
                         "is needed.")
    ap.add_argument("--where", action="store_true",
                    help="just report which Ghidra install/project resolved")
    ap.add_argument("--record", action="store_true",
                    help="treat `start` as a DATA read (dump_data(), not "
                         "dump()) and print it as a labeled offset table -- "
                         "for structs below 0x100000 like the per-move "
                         "properties table (attacker_base+0x8C, 32-byte "
                         "records). `end` is optional, default start+0x20. "
                         "Pass multiple --record addresses via repeated "
                         "invocations and diff by eye; this only prints one.")
    a = ap.parse_args()

    if a.where:
        print(f"ghidra  : {find_ghidra_home()}")
        loc, name = find_project()
        print(f"project : {loc} / {name}")
        print(f"cache   : {CACHE}")
        return 0

    if not a.start:
        ap.error("start is required (or use --where)")

    if a.record:
        start = int(a.start, 16)
        end = int(a.end, 16) if a.end else start + 0x20
        b = dump_data(start, end)

        # PROVENANCE, and the out-of-bounds guard.
        #
        # A dump past a table's end returns plausible-looking bytes rather than
        # an error, and that is not hypothetical: a survey of "936 records" was
        # used to claim +0x0C/+0x0D/+0x19 are separable fields and then half
        # retracted, because divergence climbed with box id in exactly the way
        # reading past each table's end would produce. Saying which character,
        # which box id, and whether it is IN BOUNDS is what stops that
        # happening silently again.
        #
        # Imported lazily: box_tables_from_rom imports this module, and this
        # only runs long after import.
        prov = None
        try:
            sys.path.insert(0, str(Path(__file__).resolve().parent))
            import box_tables_from_rom as bt
            prov = bt.locate(start)
        except Exception as e:                    # noqa: BLE001
            print(f"# provenance unavailable ({type(e).__name__}: {e})")

        if prov:
            src = ("ROM (table address live-confirmed)" if prov["live_confirmed"]
                   else "ROM (table address derived, not live-confirmed)")
            print(f"# character : {prov['character']} (id 0x{prov['char_id']:02X})")
            print(f"# table     : 0x{prov['table']:06X}  attack / per-move properties")
            print(f"# box id    : 0x{prov['box_id']:02X}"
                  + ("" if prov["aligned"]
                     else f"  (+{prov['byte_in_record']} bytes -- NOT record-aligned)"))
            print(f"# extent    : 0x{prov['extent'] - 1:02X} max ({prov['extent']} "
                  f"records, bound by {prov['method']})")
            print(f"# source    : {src}")
            # Warnings go to STDERR, not stdout. Every other line here is either
            # a "#" comment or a byte row, so a consumer that strips comments
            # and reads the rest would have taken an unprefixed WARNING line as
            # data -- a guard that becomes a corrupt row is worse than no guard.
            # The non-zero exit below is the machine-readable half; this is the
            # human-readable one, and neither can be mistaken for a byte.
            if not prov["in_bounds"]:
                print(f"WARNING: 0x{start:06X} is {prov['character']} box id "
                      f"0x{prov['box_id']:02X}, PAST the verified extent "
                      f"(0x{prov['extent'] - 1:02X}). The bytes below are not a "
                      f"move record -- do not survey them as one.", file=sys.stderr)
            if not prov["aligned"]:
                print(f"WARNING: 0x{start:06X} is {prov['byte_in_record']} bytes "
                      f"into a record, so the +0xNN offsets below do not line up "
                      f"with the struct fields.", file=sys.stderr)

        for off, v in enumerate(b):
            print(f"+0x{off:02X}  0x{start+off:06X}  {v:02X}")
        if a.json:
            out = {"start": start, "end": end, "bytes": b}
            if prov:
                out["provenance"] = prov
            Path(a.json).write_text(json.dumps(out))
        # Exit non-zero on an out-of-bounds read so a shell chain notices.
        return 3 if (prov and not prov["in_bounds"]) else 0

    if not a.end:
        ap.error("end is required (or use --where/--record)")
    start, end = int(a.start, 16), int(a.end, 16)
    try:
        if a.code and a.data:
            ap.error('--code and --data are mutually exclusive')
        view = 'code' if a.code else 'data' if a.data else None
        try:
            b = dump(start, end, refresh=a.refresh, quiet=False, view=view)
        except AmbiguousView as e:
            # A refusal is the tool working, not crashing: print the guidance
            # rather than a traceback that buries it.
            print(f"ghidra_rom: {e}", file=sys.stderr)
            return 2
    except GhidraNotFound as e:
        print(f"error: {e}", file=sys.stderr)
        return 2
    print(hexdump(b, start))
    if a.json:
        Path(a.json).write_text(json.dumps({"start": start, "end": end, "bytes": b}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
