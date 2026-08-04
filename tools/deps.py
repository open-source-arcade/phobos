#!/usr/bin/env python3
"""What this checkout needs, and whether this machine has it.

    python3 tools/deps.py                # report
    python3 tools/deps.py --check        # exit 1 if a REQUIRED dep is missing
    python3 tools/deps.py --check --strict   # ...or if an OPTIONAL one is

EXPECTATIONS. A pass prints `deps ok` and exits 0. A failure names the missing
dependency, what breaks without it, and the install line -- so the output is
actionable without opening this file. `--check` on a working rig today exits 0
with ffmpeg/ffprobe/PyAV reported ABSENT, because those are optional and this
box does not have them; that is the expected state, not a failure.

WHY THIS EXISTS. Nothing recorded what the analysis tools need. Not the Python
packages, and not the SYSTEM binaries they shell out to -- Ghidra's
analyzeHeadless, ImageMagick's `import`, lua and luac, jq. A missing one of
those does not fail cleanly: it fails as an odd result several steps later, and
this repo's most expensive failures are all of that shape.

TWO CHECKS, AND THE SECOND IS THE ONE THAT EARNS ITS KEEP.

  1. DECLARED -> PRESENT.  Everything pyproject.toml names, looked for on this
     machine. Ordinary, and it goes stale the moment someone adds a dependency
     without touching the manifest.

  2. PRESENT -> DECLARED.  Every import in tools/ audited against the manifest,
     and a third-party one that is not declared FAILS. That is the direction
     that catches drift, and it is the shape CLAUDE.md says keeps paying off:
     read the authoritative source (the code), audit the committed copy (the
     manifest), report what disagrees.

Check 2 also protects a real property: tools/ is STDLIB-ONLY -- 25 files, zero
third-party imports -- which is why any of them runs on a bare clone with no
venv and no install step. Losing that quietly would cost more than any single
dependency is worth.

MADE TO FAIL, 2026-08-03, all five paths:
  PATH=/nonexistent          -> exit 1, names jq/lua/luac MISSING with installs
  a tools/ file importing numpy/requests/scipy -> exit 1, UNDECLARED, names it
  a tools/ file with a syntax error            -> exit 1, UNREADABLE, keeps going
  a tools/ file importing av and PIL           -> exit 0, both are declared
  --check --strict with ffmpeg absent          -> exit 1 (plain --check: 0)
"""

import argparse
import ast
import importlib.util
import shutil
import sys
from pathlib import Path

try:
    import tomllib
except ModuleNotFoundError:                     # pragma: no cover - 3.10 and older
    tomllib = None

ROOT = Path(__file__).resolve().parent.parent
TOOLS = ROOT / "tools"
MANIFEST = ROOT / "pyproject.toml"


def load_manifest():
    if tomllib is None:
        print("python 3.11+ needed to read pyproject.toml (tomllib)", file=sys.stderr)
        sys.exit(2)
    if not MANIFEST.is_file():
        print("no pyproject.toml at %s" % MANIFEST, file=sys.stderr)
        sys.exit(2)
    return tomllib.loads(MANIFEST.read_text())


def declared_python(man):
    """{distribution name: extra it belongs to}, from the optional groups."""
    out = {}
    extras = man.get("project", {}).get("optional-dependencies", {})
    for extra, reqs in extras.items():
        for r in reqs:
            # "av>=12" -> "av". Enough for a manifest this size; a full PEP 508
            # parse would be more machinery than the thing it checks.
            name = r.split(";")[0]
            for sep in (">=", "==", "<=", "~=", ">", "<", "["):
                name = name.split(sep)[0]
            out[name.strip().lower()] = extra
    return out


def declared_system(man):
    return man.get("tool", {}).get("phobos", {}).get("system", {})


# Distribution name -> the module you actually import. They differ often enough
# that guessing is wrong: `pillow` imports as `PIL`, `av` happens to match.
IMPORT_NAME = {"pillow": "PIL", "av": "av"}


def module_present(mod):
    try:
        return importlib.util.find_spec(mod) is not None
    except (ImportError, ValueError):
        return False


def stdlib_names():
    """Module names that ship with this interpreter."""
    names = set(sys.stdlib_module_names)          # 3.10+
    names.add("__future__")
    return names


def imports_in(path):
    """Top-level module names imported by a file. Empty on a syntax error --
    reported by the caller rather than raising, so one broken file does not
    hide every other file's dependencies."""
    try:
        tree = ast.parse(path.read_text(), filename=str(path))
    except SyntaxError as e:
        return None, e
    found = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for a in node.names:
                found.add(a.name.split(".")[0])
        elif isinstance(node, ast.ImportFrom):
            # `from . import x` has no module; a relative import is local.
            if node.level == 0 and node.module:
                found.add(node.module.split(".")[0])
    return found, None


def local_modules():
    """Sibling tools importable by name -- these are neither stdlib nor
    third-party, and counting them as undeclared would be noise."""
    return {p.stem for p in TOOLS.glob("*.py")}


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true",
                    help="exit 1 when a required dependency is missing, or when "
                         "tools/ imports something the manifest does not declare")
    ap.add_argument("--strict", action="store_true",
                    help="with --check, also fail on a missing OPTIONAL dependency")
    a = ap.parse_args()

    man = load_manifest()
    problems, notes = [], []

    # --- 1. system binaries --------------------------------------------------
    print("system binaries")
    for name, spec in sorted(declared_system(man).items()):
        path = shutil.which(name)
        req = bool(spec.get("required"))
        if path:
            print("  ok        %-12s %s" % (name, path))
        else:
            tag = "MISSING  " if req else "absent   "
            print("  %s %-12s %s" % (tag, name, spec.get("why", "")))
            print("               install: %s" % spec.get("install", "?"))
            (problems if req else notes).append(name)

    # --- 2. declared python packages ----------------------------------------
    print("\npython packages (all optional -- see pyproject.toml)")
    py = declared_python(man)
    if not py:
        print("  (none declared)")
    for dist, extra in sorted(py.items()):
        mod = IMPORT_NAME.get(dist, dist)
        if module_present(mod):
            print("  ok        %-12s (extra: %s)" % (dist, extra))
        else:
            print("  absent    %-12s (extra: %s)   pip install '.[%s]'"
                  % (dist, extra, extra))
            notes.append(dist)

    # --- 3. THE AUDIT: what tools/ actually imports -------------------------
    #
    # The direction that catches drift. A dependency added to code and not to
    # the manifest is how a clone-and-run repo becomes clone-and-debug.
    print("\ntools/ imports, audited against the manifest")
    std, local, declared = stdlib_names(), local_modules(), set(py)
    undeclared, broken = {}, []
    for f in sorted(TOOLS.glob("*.py")):
        found, err = imports_in(f)
        if found is None:
            broken.append((f.name, err))
            continue
        for mod in found:
            if mod in std or mod in local:
                continue
            dist = next((d for d, m in IMPORT_NAME.items() if m == mod), mod)
            if dist.lower() in declared:
                continue
            undeclared.setdefault(mod, []).append(f.name)

    for name, err in broken:
        print("  UNREADABLE %s: %s" % (name, err))
        problems.append(name)

    if undeclared:
        for mod, files in sorted(undeclared.items()):
            print("  UNDECLARED %-12s imported by %s" % (mod, ", ".join(files)))
            print("               add it to pyproject.toml, or drop the import")
        problems.extend(undeclared)
    else:
        print("  ok        every import is stdlib, a sibling tool, or declared")
        print("            (%d files scanned)" % len(list(TOOLS.glob("*.py"))))

    # --- verdict -------------------------------------------------------------
    print("")
    if problems:
        print("deps FAILED: %s" % ", ".join(sorted(set(map(str, problems)))),
              file=sys.stderr)
        return 1 if a.check else 0
    if notes and a.check and a.strict:
        print("deps FAILED (--strict): optional missing: %s"
              % ", ".join(sorted(set(notes))), file=sys.stderr)
        return 1
    if notes:
        print("deps ok  (%d optional absent: %s)"
              % (len(set(notes)), ", ".join(sorted(set(notes)))))
    else:
        print("deps ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
