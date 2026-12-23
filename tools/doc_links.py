#!/usr/bin/env python3
"""Check that every repo path a doc names actually exists.

    tools/doc_links.py                 # check CLAUDE.md + docs/**.md
    tools/doc_links.py CLAUDE.md       # just these
    tools/doc_links.py --list          # show what was checked, not just failures

WHY. CLAUDE.md and docs/ are now mostly POINTERS -- "see docs/harness.md",
"use tools/re_search.py", "scripts/probes/wakeup/verify_roll_timeline.lua".
A pointer that has gone stale is worse than no pointer: it reads as a fact,
sends the next reader somewhere empty, and there is no test that would ever
catch it. 87 probe files moved in one commit; three docs referenced their old
paths in prose that no interpreter will ever execute.

Exit 1 if anything named does not exist, so it can gate a commit.

WHAT IT DELIBERATELY DOES NOT DO. It does not check URLs, and it does not check
paths inside fenced code blocks that are illustrative rather than real (a `foo.lua`
placeholder in a usage example). Both would produce noise, and a check that cries
wolf gets ignored, which is the failure mode this whole file exists to avoid.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# A repo-relative path: a known top-level dir, then any number of segments,
# ending in a real extension. Anchored on the directory so prose like
# "the state/ machine" does not match.
#
# .ndjson, .log and .fs are DELIBERATELY absent. They are gitignored evidence
# (streams, run logs) and binaries (savestates); a doc naming where a stream
# lands is documenting a location, not linking to a committed file, and their
# absence from a fresh checkout is expected rather than broken.
PATH_RE = re.compile(
    r"\b((?:scripts|tools|docs|dev-scripts|assets|support)"
    r"(?:/[A-Za-z0-9_.<>*-]+)+"
    r"\.(?:lua|py|md|json|asm|html))\b"
)

# A reference that says of itself that it is not in the tree yet. Two handoffs
# legitimately cite a doc from an unmerged draft PR, and they say so on the
# same line. Failing on those forever would train the reader to ignore this
# check, which is the exact failure it exists to prevent.
UNMERGED_RE = re.compile(r"not (?:yet )?merged|unmerged|draft", re.I)

# A PLAN NAMES FILES THAT DO NOT EXIST YET, and that is the point of a plan.
#
# Failing on those forever would train the reader to ignore this check, which is
# the exact failure it exists to prevent -- the same argument UNMERGED_RE is
# here for.
#
# THE RULE IS PER-DOCUMENT AND EARNED, not a directory exemption. A path is
# exempt only in a document that explicitly DECLARES it will create it, and then
# it is exempt everywhere in that document -- because a plan also names its new
# files in the launch command that runs them, which is prose no marker sits on.
# Every other path in the same plan is still checked, including the ones it says
# it will MODIFY. A plan is where a stale pointer does the most damage, not the
# least: it sends an implementer to a file that was moved out from under it.
#
# Two declaration forms, because plans write it both ways.
DECLARES_RE = re.compile(
    r"^\s*[-*]?\s*(?:\*\*)?Create(?:\*\*)?:\s*`?([^`\s]+)"   # - Create: `path`
    r"|^\|\s*`([^`]+)`\s*\|\s*create\b",                      # | `path` | create -- |
    re.I | re.M)


def declared_new(text: str) -> set:
    """Paths this document says it will CREATE. Exempt within it, nowhere else."""
    out = set()
    for m in DECLARES_RE.finditer(text):
        rel = m.group(1) or m.group(2)
        if rel:
            out.add(rel.strip().strip("`"))
    return out

# Placeholders and globs that are meant to stand for a class of file, plus
# paths belonging to a SIBLING repo (named with their own prefix elsewhere in
# the sentence). Neither is a broken link.
SKIP = re.compile(
    r"<[a-z]+>"          # docs/dasm/<topic>.asm
    r"|\*"               # scripts/probes/*/foo.lua
    r"|/foo\.|/x\.|placeholder"
)


def sibling_repo_path(text: str, start: int) -> bool:
    """True if the match is prefixed by ANOTHER repo's name in the source text.

    "phobos" is deliberately NOT in this list, and it used to be. CLAUDE.md now
    requires every .md/.html reference to carry its whole path from the repo
    root, repo name included -- and while `phobos` was skipped here, a doc
    obeying that rule from inside this repo was one this checker verified
    NOTHING in. Proven 2026-08-08: a deliberately broken
    `phobos/docs/NO-SUCH-FILE.md` passed with exit 0. The convention and the
    checker were in direct conflict and the checker lost silently, which is the
    exact failure mode this file exists to prevent.

    Dropping it costs nothing, because the match itself never includes the
    prefix: `phobos/docs/x.md` matches as `docs/x.md`, which resolves against
    ROOT correctly. Only genuinely foreign repos need skipping -- their paths
    cannot be resolved from here at all.
    """
    # Wide enough for the longest sibling name plus its slash -- at 12 it
    # truncated "vsav-knowledge/" and reported a correctly-qualified path broken.
    prefix = text[max(0, start - 20):start]
    return bool(re.search(r"(fbneo-rr|gouki|lemalta|vsav-knowledge|vsav-rewiki)/$", prefix))


def blank_relocated_blocks(text: str) -> str:
    """Blank out fenced blocks that `cd` somewhere else.

    A path in `python3 tools/build_site.py` is only repo-relative if the block
    is running at the repo root. Once a block says `cd ~/dev/anita/vsav-knowledge`
    its paths belong to THAT tree, and checking them here reports a break that
    is really a correct instruction. Blocks without a `cd` are still checked --
    that is where most `--lua scripts/probes/...` pointers live, and they are
    worth checking.
    """
    out, in_fence, buf = [], False, []
    for line in text.split("\n"):
        if line.lstrip().startswith("```"):
            if in_fence:
                body = "\n".join(buf)
                out.append("\n".join("" for _ in buf) if re.search(r"^\s*cd\s", body, re.M) else body)
                buf, in_fence = [], False
            else:
                in_fence = True
            out.append(line)
        elif in_fence:
            buf.append(line)
        else:
            out.append(line)
    return "\n".join(out + buf)


def check(paths):
    missing, checked = [], 0
    for doc in paths:
        raw = doc.read_text(encoding="utf-8", errors="replace")
        text = blank_relocated_blocks(raw)
        # From the RAW text: blank_relocated_blocks empties `cd`-ing fences, and
        # a declaration could legitimately sit in one.
        planned = declared_new(raw)
        seen = set()
        for m in PATH_RE.finditer(text):
            rel = m.group(1)
            if rel in seen or SKIP.search(rel) or sibling_repo_path(text, m.start()):
                continue
            if rel in planned:
                continue
            line_start = text.rfind("\n", 0, m.start()) + 1
            line_end = text.find("\n", m.end())
            line_text = text[line_start: line_end if line_end > 0 else len(text)]
            if UNMERGED_RE.search(line_text):
                continue
            seen.add(rel)
            checked += 1
            if not (ROOT / rel).exists():
                line = text[: m.start()].count("\n") + 1
                missing.append((doc.relative_to(ROOT), line, rel))
    return checked, missing


def main(argv):
    show = "--list" in argv
    args = [a for a in argv if not a.startswith("--")]
    if args:
        docs = [Path(a) if Path(a).is_absolute() else ROOT / a for a in args]
    else:
        docs = [ROOT / "CLAUDE.md", *sorted((ROOT / "docs").rglob("*.md"))]
    docs = [d for d in docs if d.exists()]

    checked, missing = check(docs)
    if show:
        for d in docs:
            print(f"  {d.relative_to(ROOT)}")
    print(f"{len(docs)} docs, {checked} path references checked")
    if missing:
        print(f"\n{len(missing)} BROKEN:")
        for doc, line, rel in missing:
            print(f"  {doc}:{line}  ->  {rel}")
        return 1
    print("all referenced paths exist")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
