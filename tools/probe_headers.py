#!/usr/bin/env python3
"""Audit every probe's header command against the probe's own harness call.

A probe header carries the command that runs it. When that command and the
script disagree, the run still happens -- and lemalta polls a file nobody
writes, waits out the timeout, collects evidence and reports a HANG. The run
succeeded. The report says it hung. That is the most expensive shape of wrong
this repo produces, because the failure looks like a different failure.

The four things that can disagree, all mechanical:

  --log      lemalta resolves a BARE filename beside the script, which is where
             FBNeo's chdir() puts it. A --log carrying a directory that is not
             the probe's own directory points the poller somewhere nothing
             writes. Measured 2026-08-05: verify_macro_playback.lua said
             `--log scripts/verify_macro_playback.log` while the probe wrote
             scripts/probes/macro/verify_macro_playback.log, and a stale file
             sat at the polled path for six days looking like a live failure.
  --marker   must equal the harness's marker. A mismatch never terminates.
  --alongside  its absence tears down every instance of this checkout on any
             display, including a live session's game. 47 of 80 probe headers
             lacked it when this was written.
  --lua      must name the file it is written in.

BOTH HARNESS ENTRY POINTS COUNT: `Dev.begin{}` and `Timeline.run{}`. Only the
first was matched originally, which left three Timeline probes unaudited -- and
`--log`/`--marker` are checked only on `test` commands, since `launch` has
neither flag. `--alongside` is checked on every form.

Run:
    python3 tools/probe_headers.py            # report
    python3 tools/probe_headers.py --check    # exit 1 on any disagreement
    python3 tools/probe_headers.py --stale-logs          # orphaned evidence
    python3 tools/probe_headers.py --stale-logs --check  # and exit 1 on any

A probe with no header command at all is reported separately: that is a
different defect (a test nobody can run), not a disagreement.

STALE LOGS ARE THE SAME HAZARD POINTED THE OTHER WAY, and they are what cost
the six days above. The header trap makes lemalta poll a path nothing writes;
a stale log makes something already BE at that path -- an old result, read as
this run's. `--stale-logs` walks every .log and .ndjson beside the probes and
reports the ones no probe's `Dev.begin{log=}` can produce, because the probe
was renamed, deleted, or its log name gained a slug.

It is deliberately NOT part of `--check`'s default exit code. Logs are
gitignored evidence, orphans accumulate honestly, and failing the repo's gate
on leftover files would train people to delete evidence to get green. Ask for
it explicitly. Each orphan is printed with its SUMMARY line and age, because
"stale" is not the point -- "stale AND reads as a failure" is. Measured
2026-08-06: four `actionable_total-*` logs whose slug was malformed
(`morriganroll-` rather than `morrigan-roll`) read `0 passed, 2 failed` beside
a well-formed sibling reading 11/0. They are records of an ABORT at frame 0,
not of a result, and they sort adjacent to the real ones.

What this does NOT check: whether a header states an EXPECTATION. CLAUDE.md
requires both halves ("a test you can run but cannot judge is worse, because it
will be run and its output believed"). That backlog was swept on 2026-08-06 --
20 probes gained one, and every probe outside scripts/probes/engine/ and
scripts/probes/video/ now carries a pass condition. It is still not MACHINE
checkable, because a real expectation is prose ("`0 -> 4x1 -> 6x24 -> 2x21`")
and any keyword this file could grep for would be trivially satisfiable by
writing the keyword. Judge it by reading. See docs/probe-inventory.md.
"""

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROBE_DIR = os.path.join(ROOT, "scripts", "probes")

# Dev.begin{ ... log = "x.log" ... marker = "Y" ... } -- fields in any order,
# so each is matched on its own rather than positionally.
#
# TWO harness entry points, not one. `Timeline.run{}` (scripts/dev/timeline.lua)
# passes its log/marker straight through to Dev.begin, so a Timeline probe polls
# and terminates exactly like a Dev.begin one -- but matching only Dev.begin made
# three of them INVISIBLE to this checker, and two were defective:
# verify_impossible_gate.lua carried the wrong-directory --log (in a probe whose
# entire pass condition is two `grep -q` against that path, so the assertion
# could never fire), and investigate_move_advantage_sweep.lua had no runnable
# command at all. A checker that silently skips is the shape it exists to catch.
RE_BEGIN = re.compile(r"(?:Dev\.begin|Timeline\.run)\s*\{(.*?)\}", re.S)
RE_BEGIN_OPEN = re.compile(r"(Dev\.begin|Timeline\.run)\s*\{")
RE_NAME_FIELD = re.compile(r"""\bname\s*=\s*["']([^"']+)["']""")


# THE CALL, NOT THE FIRST MENTION OF ONE, AND NOT THE FIRST `}` AFTER IT.
#
# `[MEASURED 2026-08-08]` RE_BEGIN above is `\{(.*?)\}` fed to `.search()`, and
# both halves of that are wrong in the same direction -- they under-read, and an
# under-read body means `want_log` comes back None and the --log comparison is
# SKIPPED ENTIRELY. A checker that silently skips is the shape this file exists
# to catch, and it is now the third time that lesson has been paid for here
# (Timeline.run, then string.format, now this).
#
#   FIRST MENTION. `.search()` returns the FIRST match in the file, and a probe
#   header is prose that TALKS ABOUT its own harness call. Four probes matched a
#   sentence rather than their code:
#
#     investigate_savestate_stall.lua:17   "through Dev.begin{savestate=...}."
#     record_animation_roll.lua:58         "`--log` names ... and `Dev.begin{log=}`"
#     verify_button_oracle.lua:195         "own Dev.begin{log=} exactly"
#     verify_strength_allocation.lua:274   the real call, truncated (below)
#
#   The captured "body" was then `savestate=...` or `log=` -- which parses to no
#   log at all, so all four had their --log and --marker unchecked while the
#   report said `0 with a disagreeing header`.
#
#   FIRST BRACE. `.*?` is non-greedy, so a body containing ANY nested table or
#   braced construct ends at the inner `}`. Everything after it -- typically
#   `log =` and `marker =`, which conventionally come last -- is unread.
#
# THE SECOND-ORDER COST IS WORSE THAN THE FIRST. `log_matchers()` uses the same
# extraction, so a probe whose body was under-read contributes NO matcher, and
# `--stale-logs` then reports that probe's LIVE logs as orphans "no probe can
# produce any more" -- about a file the probe wrote yesterday. That is the same
# "a stale log reads as a live failure" defect the tool was written to prevent,
# manufactured by the tool.
#
# So: strip Lua comments first (a mention in prose is not a call), then balance
# the braces.
def strip_lua_comments(text):
    """Blank out Lua comments, preserving length and newlines.

    Length is preserved so any offset computed here still indexes the original
    text -- a stripped copy with different offsets is how a fix like this
    introduces an off-by-a-lot in the error messages.

    Long-bracket forms (`--[[ ]]`, `--[==[ ]==]`) and line comments both go.
    String literals are walked rather than skipped, so a `--` inside a quoted
    command line -- which EVERY probe header contains, as `--alongside` -- is
    not mistaken for the start of a comment.
    """
    out = list(text)
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c in "\"'":
            quote = c
            i += 1
            while i < n and text[i] != quote:
                if text[i] == "\\":
                    i += 1
                if i < n and text[i] == "\n":
                    break          # unterminated; Lua would not allow it either
                i += 1
            i += 1
            continue
        if c == "-" and text.startswith("--", i):
            long_open = re.compile(r"--\[(=*)\[").match(text, i)
            if long_open:
                close = "]" + long_open.group(1) + "]"
                end = text.find(close, long_open.end())
                end = n if end < 0 else end + len(close)
            else:
                end = text.find("\n", i)
                end = n if end < 0 else end
            for j in range(i, end):
                if out[j] != "\n":
                    out[j] = " "
            i = end
            continue
        if c == "[":
            long_str = re.compile(r"\[(=*)\[").match(text, i)
            if long_str:
                close = "]" + long_str.group(1) + "]"
                end = text.find(close, long_str.end())
                i = n if end < 0 else end + len(close)
                continue
        i += 1
    return "".join(out)


def find_begin(text):
    """Return (matched_call_text, body) for the probe's real harness call.

    (None, None) when the file makes no such call. `matched_call_text` is only
    used to tell Dev.begin from Timeline.run, exactly as `begin.group(0)` was.
    """
    code = strip_lua_comments(text)
    open_m = RE_BEGIN_OPEN.search(code)
    if not open_m:
        return None, None
    start = code.index("{", open_m.start())
    depth, i, n = 0, start, len(code)
    while i < n:
        ch = code[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return open_m.group(1), code[start + 1:i]
        i += 1
    # Unbalanced. Say so by falling back to the old behaviour rather than
    # silently returning nothing -- an unparseable file is a finding, not an
    # exemption, and the caller reports "no harness call" either way.
    return open_m.group(1), code[start + 1:]
RE_MARKER_FIELD = re.compile(r"""\bmarker\s*=\s*["']([^"']+)["']""")

# `log =` is NOT always a bare literal. Seven probes name their log after the
# character under test -- `log = "rollout_oracle-" .. slug .. ".log"` -- and a
# regex that grabbed only the first string literal read that as the whole
# filename, then flagged the CORRECT header `--log rollout_oracle-felicia.log`
# as a mismatch. Seven false accusations of the repo's most expensive defect is
# worse than none, because the fix they invite (writing `--log rollout_oracle-`)
# would create the very hang the checker exists to prevent.
#
# So the expression is parsed instead: literals are matched exactly and each
# interpolated name becomes a wildcard, giving `rollout_oracle-.+\.log`. A bare
# literal yields a pattern with no wildcard, i.e. the old exact comparison, so
# `--log oracle-felicia.log` or `--log rollout_oracle-felicia.txt` still fails.
RE_LOG_EXPR = re.compile(
    r"""\blog\s*=\s*((?:["'][^"']*["']|[A-Za-z_][\w.]*)(?:\s*\.\.\s*"""
    r"""(?:["'][^"']*["']|[A-Za-z_][\w.]*))*)"""
)
RE_LOG_TERM = re.compile(r"""["']([^"']*)["']|([A-Za-z_][\w.]*)""")

# THE THIRD FORM, AND IT WAS INVISIBLE UNTIL 2026-08-06. Four probes build the
# log name with string.format instead of `..`:
#
#     log = ("flag23-%s-%s.log"):format(slug, mode)
#
# RE_LOG_EXPR cannot match that -- after `log =` it wants a quote or an
# identifier and finds `(` -- so `want_log` came back None and the --log
# comparison was SKIPPED ENTIRELY for those files. Two of the four were wrong:
# investigate_flag_23's header said `--log flag23-victor.log` while the probe
# writes `flag23-victor-getup.log`, and record_wakeup_detail's said
# `--log wakeup_detail-morrigan.log` against `wakeup_detail-morrigan-roll-p1.log`.
# Both are the hang-on-a-successful-run defect this checker exists to catch, and
# both sat inside a green `0 disagreeing` report. A checker that silently skips
# is the shape it exists to catch -- the same lesson Timeline.run taught it.
#
# Each conversion becomes a wildcard, exactly as an interpolated name does, so
# `--log flag23-victor-getup.log` passes and `--log flag23-victor.log` does not.
RE_LOG_FORMAT = re.compile(
    r"""\blog\s*=\s*\(\s*["']([^"']*)["']\s*\)\s*:\s*format\b"""
)
RE_FMT_SPEC = re.compile(r"%[-+ #0-9.]*[diouxXeEfgGqsc]")


def parse_log_expr(body):
    """Return (display, matcher) for Dev.begin's `log =`, or (None, None).

    display  what to print, with interpolated parts shown as <...>
    matcher  a compiled regex the header's --log basename must fullmatch
    """
    formatted = RE_LOG_FORMAT.search(body)
    if formatted:
        spec = formatted.group(1)
        pattern, cursor = [], 0
        for conv in RE_FMT_SPEC.finditer(spec):
            pattern.append(re.escape(spec[cursor:conv.start()]))
            pattern.append(".+")
            cursor = conv.end()
        pattern.append(re.escape(spec[cursor:]))
        return spec, re.compile("".join(pattern))

    found = RE_LOG_EXPR.search(body)
    if not found:
        return None, None
    display, pattern = [], []
    for literal, name in RE_LOG_TERM.findall(found.group(1)):
        if name:
            display.append("<%s>" % name)
            pattern.append(".+")
        else:
            display.append(literal)
            pattern.append(re.escape(literal))
    if not display:
        return None, None
    return "".join(display), re.compile("".join(pattern))

# The header command. Backslash continuations are joined BEFORE matching --
# trying to express "and any number of continuation lines" inside the same
# regex silently matched only the first line, and the checker then reported
# "command has no --log" for a command whose --log was on line two. A checker
# that misreads is worse than none, so the text is normalised first.
RE_CONTINUATION = re.compile(r"\\\s*\n\s*")

# A COMMAND, not every mention of the word. `lemalta` also appears mid-sentence
# in probe prose -- drive_knockdown_for_panel explains a wrong guess "under
# `lemalta launch --lua`" -- and matching that flagged an English sentence for
# missing --alongside, which invites someone to edit prose to appease a checker.
# A command starts its line, allowing a `--` comment prefix and any number of
# leading ENV=value assignments (VSAV_ROLL_CHAR=morrigan lemalta test ...).
RE_LEMALTA = re.compile(
    r"""^[ \t]*(?:--[ \t]*)?"""
    r"""(?:[A-Za-z_]\w*=(?:"[^"]*"|'[^']*'|\S*)[ \t]+)*"""
    r"""lemalta[^\n]*""",
    re.M,
)
RE_OPT_LOG = re.compile(r"--log\s+(\S+)")
RE_OPT_MARKER = re.compile(r"--marker\s+(\S+)")
RE_OPT_LUA = re.compile(r"--lua\s+(\S+)")

# `--log` and `--marker` exist ONLY on the `test` subparser (lemalta.py:7431-2).
# `launch`/`play`/`training` take --lua and --alongside and nothing else, so a
# hold rig whose header says `lemalta launch --alongside --lua ...` is correct
# and demanding a --log of it would send someone to add a flag argparse rejects.
# --alongside, by contrast, is checked on EVERY form: launch is where its
# absence does the most damage.
RE_TEST_CMD = re.compile(r"\btest\b")


# THE HARNESSES THAT ARE NOT UNDER scripts/probes/, AND THEY ARE THE DANGEROUS
# ONES.
#
# `[MEASURED 2026-08-08]` This walk was `scripts/probes/` alone. CLAUDE.md's
# layout section deliberately keeps a handful of harnesses at `scripts/` root
# -- "these STAY at scripts/ root: they load the stack, which reads images/
# relative to cwd, and FBNeo chdir()s to the script's dir" -- so the one
# directory the checker did not look in is the one the repo's own conventions
# guarantee will hold harnesses.
#
# Three were there, and all three carried the defect with the widest blast
# radius this checker knows about:
#
#     scripts/hitbox_fingerprint.lua:37    lemalta test --lua ...   no --alongside
#     scripts/alloc_profile_run.lua:45     lemalta test --lua ...   no --alongside
#     scripts/hitbox_sync_run.lua:12,17    lemalta test ...         no --alongside
#
# Pasting any of them tears down every instance of this checkout on any display,
# including the game a live session has open -- the failure the docstring says
# is "checked on EVERY form". It was checked on every command form, in a subset
# of files. A checker's scope is part of its claim.
#
# Matched by CONTENT rather than by a filename list: a file at scripts/ root
# that calls Dev.begin/Timeline.run is a harness whatever it is called, and a
# list would go stale the first time one was added.
def probe_files():
    for dirpath, _dirnames, filenames in os.walk(PROBE_DIR):
        for name in sorted(filenames):
            if name.endswith(".lua"):
                yield os.path.join(dirpath, name)
    scripts_dir = os.path.join(ROOT, "scripts")
    for name in sorted(os.listdir(scripts_dir)):
        if not name.endswith(".lua"):
            continue
        path = os.path.join(scripts_dir, name)
        if not os.path.isfile(path):
            continue
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            if RE_BEGIN_OPEN.search(strip_lua_comments(handle.read())):
                yield path


def audit(path):
    """Return (problems, has_command) for one probe."""
    rel = os.path.relpath(path, ROOT)
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        text = handle.read()

    kind, body = find_begin(text)
    if kind is None:
        return [], None  # not a harness; nothing to compare

    want_log, want_log_re = parse_log_expr(body)
    want_marker_m = RE_MARKER_FIELD.search(body)
    want_marker = want_marker_m.group(1) if want_marker_m else None

    # Timeline.run DERIVES both from `name` when they are not given
    # (scripts/dev/timeline.lua:263-264), so an omitted field is not an absent
    # requirement -- the probe still writes a log and still emits a marker, and
    # a header that names neither is exactly as unrunnable.
    name_m = RE_NAME_FIELD.search(body)
    if name_m and kind == "Timeline.run":
        if not want_log:
            want_log = name_m.group(1) + ".log"
            want_log_re = re.compile(re.escape(want_log))
        if not want_marker:
            want_marker = re.sub(r"[^0-9A-Za-z]", "_", name_m.group(1).upper()) + "_DONE"

    joined = RE_CONTINUATION.sub(" ", text)
    commands = [m.group(0) for m in RE_LEMALTA.finditer(joined)]
    commands = [c for c in commands if "--lua" in c]
    if not commands:
        return [], False

    problems = []
    probe_dir = os.path.dirname(rel)

    for flat in commands:

        if "--alongside" not in flat:
            problems.append(
                "no --alongside: this tears down every instance of the "
                "checkout on any display, including a live session's game"
            )

        is_test = RE_TEST_CMD.search(flat) is not None

        got_log = RE_OPT_LOG.search(flat)
        if want_log and got_log:
            given = got_log.group(1)
            if not want_log_re.fullmatch(os.path.basename(given)):
                problems.append(
                    "--log %s does not match the harness's log %r; lemalta would "
                    "poll a file the probe never writes and report a hang"
                    % (given, want_log)
                )
            elif os.path.dirname(given) and os.path.normpath(
                os.path.dirname(given)
            ) != os.path.normpath(probe_dir):
                problems.append(
                    "--log %s names a directory that is not the probe's (%s). "
                    "FBNeo chdir()s to the script's own directory, so the log "
                    "lands at %s/%s and the poller watches an empty file"
                    % (given, probe_dir, probe_dir, want_log)
                )
        elif want_log and not got_log and is_test:
            problems.append("command has no --log, but the harness writes %r" % want_log)

        got_marker = RE_OPT_MARKER.search(flat)
        if want_marker and got_marker:
            if got_marker.group(1) != want_marker:
                problems.append(
                    "--marker %s does not match the harness's marker %r; the run "
                    "never terminates and times out"
                    % (got_marker.group(1), want_marker)
                )
        elif want_marker and not got_marker and is_test:
            problems.append(
                "command has no --marker, but the harness emits %r" % want_marker
            )

        got_lua = RE_OPT_LUA.search(flat)
        if got_lua and os.path.basename(got_lua.group(1)) != os.path.basename(rel):
            problems.append(
                "--lua %s does not name this file (%s)"
                % (got_lua.group(1), os.path.basename(rel))
            )

    return sorted(set(problems)), True


# Every log name any probe can WRITE, as matchers. Reuses parse_log_expr, so a
# format-string name (`("total-%s-%s.log"):format(...)`) becomes the same
# wildcard the header comparison uses -- which is what makes a MALFORMED slug
# detectable: `total-%s-%s.log` compiles to `total\-.+\-.+\.log`, and
# `total-morriganroll-.log` fails it because `.+` needs a character where the
# empty second slug is. That is not a nicety; those are the four logs that read
# "0 passed, 2 failed" next to a correct run.
def log_matchers():
    matchers = []
    for path in probe_files():
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            text = handle.read()
        kind, body = find_begin(text)
        if kind is None:
            continue
        _display, matcher = parse_log_expr(body)
        # Timeline.run DERIVES its log from `name`, exactly as audit() allows
        # for. Missing that here would report every Timeline probe's live log
        # as an orphan -- a checker that misreads, which is the thing this file
        # exists to stop.
        if matcher is None:
            name_m = RE_NAME_FIELD.search(body)
            if name_m and kind == "Timeline.run":
                matcher = re.compile(re.escape(name_m.group(1) + ".log"))
        if matcher is not None:
            matchers.append(matcher)
    return matchers


def summary_of(path):
    """The probe's own verdict line, so an orphan can be judged not just dated."""
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            tail = handle.read()[-4000:]
    except OSError:
        return None
    for line in reversed(tail.split("\n")):
        if line.startswith("SUMMARY:") or "PRECONDITIONS FAILED" in line:
            return line.strip()
    return None


def stale_logs():
    """Evidence files beside the probes that no probe can produce any more."""
    import time

    matchers = log_matchers()
    orphans = []
    for dirpath, _dirnames, filenames in os.walk(PROBE_DIR):
        for name in sorted(filenames):
            if not (name.endswith(".log") or name.endswith(".ndjson")):
                continue
            # A stream is named for its log, so judge both by the .log form.
            as_log = re.sub(r"\.ndjson$", ".log", name)
            if any(m.fullmatch(as_log) for m in matchers):
                continue
            full = os.path.join(dirpath, name)
            try:
                age_days = (time.time() - os.path.getmtime(full)) / 86400.0
            except OSError:
                age_days = float("nan")
            orphans.append(
                (os.path.relpath(full, ROOT), age_days, summary_of(full))
            )
    return orphans


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--check", action="store_true", help="exit 1 on any disagreement"
    )
    parser.add_argument(
        "--stale-logs",
        action="store_true",
        help="also report .log/.ndjson files no probe can write any more",
    )
    args = parser.parse_args()

    bad = {}
    missing = []
    checked = 0

    for path in probe_files():
        problems, has_cmd = audit(path)
        if has_cmd is None:
            continue
        checked += 1
        if not has_cmd:
            missing.append(os.path.relpath(path, ROOT))
            continue
        if problems:
            bad[os.path.relpath(path, ROOT)] = problems

    for rel in sorted(bad):
        print(rel)
        for problem in bad[rel]:
            print("    %s" % problem)

    if missing:
        print()
        print("no runnable command in the header (%d) -- a test nobody can run "
              "is a claim:" % len(missing))
        for rel in missing:
            print("    %s" % rel)

    print()
    print(
        "%d harnesses checked | %d with a disagreeing header | %d with no command"
        % (checked, len(bad), len(missing))
    )

    orphans = []
    if args.stale_logs:
        orphans = stale_logs()
        print()
        if not orphans:
            print("no stale logs: every .log/.ndjson beside a probe can still be "
                  "written by one")
        else:
            print("stale evidence (%d) -- no probe's Dev.begin{log=} produces "
                  "these names any more, so a run that polls one is reading an "
                  "old result:" % len(orphans))
            # Worst first: the ones that READ AS A FAILURE mislead hardest.
            def rank(row):
                verdict = row[2] or ""
                looks_failed = ("failed" in verdict and "0 failed" not in verdict) \
                    or "PRECONDITIONS FAILED" in verdict
                return (not looks_failed, -(row[1] if row[1] == row[1] else 0))
            for rel, age_days, verdict in sorted(orphans, key=rank):
                age = "%.0fd" % age_days if age_days == age_days else "?"
                print("    %-64s %5s  %s"
                      % (rel, age, verdict or "(no SUMMARY line)"))

    if args.check and (bad or missing or orphans):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
