#!/usr/bin/env python3
"""Audit every probe's header command against the probe's own Dev.begin call.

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
  --marker   must equal Dev.begin{marker=}. A mismatch never terminates.
  --alongside  its absence tears down every instance of this checkout on any
             display, including a live session's game. 47 of 80 probe headers
             lacked it when this was written.
  --lua      must name the file it is written in.

Run:
    python3 tools/probe_headers.py            # report
    python3 tools/probe_headers.py --check    # exit 1 on any disagreement

A probe with no header command at all is reported separately: that is a
different defect (a test nobody can run), not a disagreement.
"""

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROBE_DIR = os.path.join(ROOT, "scripts", "probes")

# Dev.begin{ ... log = "x.log" ... marker = "Y" ... } -- fields in any order,
# so each is matched on its own rather than positionally.
RE_BEGIN = re.compile(r"Dev\.begin\s*\{(.*?)\}", re.S)
RE_LOG_FIELD = re.compile(r"""\blog\s*=\s*["']([^"']+)["']""")
RE_MARKER_FIELD = re.compile(r"""\bmarker\s*=\s*["']([^"']+)["']""")

# The header command. Backslash continuations are joined BEFORE matching --
# trying to express "and any number of continuation lines" inside the same
# regex silently matched only the first line, and the checker then reported
# "command has no --log" for a command whose --log was on line two. A checker
# that misreads is worse than none, so the text is normalised first.
RE_CONTINUATION = re.compile(r"\\\s*\n\s*")
RE_LEMALTA = re.compile(r"lemalta[^\n]*")
RE_OPT_LOG = re.compile(r"--log\s+(\S+)")
RE_OPT_MARKER = re.compile(r"--marker\s+(\S+)")
RE_OPT_LUA = re.compile(r"--lua\s+(\S+)")


def probe_files():
    for dirpath, _dirnames, filenames in os.walk(PROBE_DIR):
        for name in sorted(filenames):
            if name.endswith(".lua"):
                yield os.path.join(dirpath, name)


def audit(path):
    """Return (problems, has_command) for one probe."""
    rel = os.path.relpath(path, ROOT)
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        text = handle.read()

    begin = RE_BEGIN.search(text)
    if not begin:
        return [], None  # not a Dev.begin harness; nothing to compare
    body = begin.group(1)

    want_log_m = RE_LOG_FIELD.search(body)
    want_marker_m = RE_MARKER_FIELD.search(body)
    want_log = want_log_m.group(1) if want_log_m else None
    want_marker = want_marker_m.group(1) if want_marker_m else None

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

        got_log = RE_OPT_LOG.search(flat)
        if want_log and got_log:
            given = got_log.group(1)
            if os.path.basename(given) != want_log:
                problems.append(
                    "--log %s does not match Dev.begin{log=%r}; lemalta would "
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
        elif want_log and not got_log:
            problems.append("command has no --log, but Dev.begin writes %r" % want_log)

        got_marker = RE_OPT_MARKER.search(flat)
        if want_marker and got_marker:
            if got_marker.group(1) != want_marker:
                problems.append(
                    "--marker %s does not match Dev.begin{marker=%r}; the run "
                    "never terminates and times out"
                    % (got_marker.group(1), want_marker)
                )
        elif want_marker and not got_marker:
            problems.append(
                "command has no --marker, but Dev.begin emits %r" % want_marker
            )

        got_lua = RE_OPT_LUA.search(flat)
        if got_lua and os.path.basename(got_lua.group(1)) != os.path.basename(rel):
            problems.append(
                "--lua %s does not name this file (%s)"
                % (got_lua.group(1), os.path.basename(rel))
            )

    return sorted(set(problems)), True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--check", action="store_true", help="exit 1 on any disagreement"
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

    if args.check and (bad or missing):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
