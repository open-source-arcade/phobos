#!/usr/bin/env python3
"""Gate the shell's in-process self-tests, which otherwise report to nobody.

WHY THIS EXISTS, and it is a defect report as much as a tool.

`src/intf/video/win32/input_provenance_panel.cpp` checks its own rules against
the cases in `scripts/tests/provenance_row_spec.lua` at process start and writes
the result to `input_history_debug.log` beside the exe:

    [InputProv] selftest 31/31 pass

That result reached exactly two places: that log file, and a line at the top of
the panel. **No gate read either.** So when `INPUT_LANE_COUNT` went from 2 to 3
(the applied lane), every fixture silently grew an unsampled third lane, nine
assertions broke at once, and the self-test sat at

    [InputProv] selftest 16/25 pass - FIRST FAILURE: identical lanes are OK

for days. It took someone photographing the panel to notice. That is the same
shape as a check that quietly declines to run -- the failure is not that the
check was wrong, it is that nothing was listening.

This is what listens. Run it after any live run:

    python3 tools/selftest_check.py --check      # exit 1 on a non-perfect score

WHAT IT CAN AND CANNOT PROMISE, stated plainly because a gate that overclaims is
worse than none:

  * It reads the LAST line for each tag. The log is append-only across runs, so
    older failing lines are history, not the verdict.
  * It reports the log's AGE. A perfect score from six days ago is not evidence
    about the binary you just built, and this prints the age so you can see that
    rather than inferring it. `--max-age-min` turns that into a failure.
  * It cannot make the self-test RUN. The self-test fires at static init, so any
    launch of the emulator refreshes it -- including a probe run that goes on to
    time out, which is a useful property: a hung frame loop does not stop this
    gate from reporting.
  * **A missing log is a FAILURE, not a pass.** A tool that says "nothing to
    check" when its input is absent is the exact failure mode it was written to
    close.

The path is resolved through `lemalta paths`, never hardcoded: the repos here
have been renamed and regrouped more than once, and lemalta resolves them by
content. Stdlib only, like every other tool in this directory.
"""

import argparse
import os
import re
import subprocess
import sys
import time

# tag -> what a healthy line looks like. Add a row when a new in-process
# self-test starts logging; the format is deliberately the same one HudDebugLog
# already emits, so nothing on the C++ side has to change to be gated.
SELFTEST_TAGS = {
    "InputProv": "the Input Provenance panel's mirror of provenance-row.lua",
    # Shell > Tabs (vid_secondwindow.cpp): the hidden-set <-> szShellHiddenPanels
    # round trip that config/fbneo-active.ini stores. RED until the binary built
    # on 2026-08-07 has launched once -- that is the correct verdict, not a
    # defect, and the first launch turns it green.
    "ShellTabs": "the Shell > Tabs hidden-set <-> ini-line round trip",
    # Video > Game size (vid_imguioverlay.cpp): the integer game-view zoom's
    # mirror of scripts/ui/game-scale.lua -- what a scale multiplies, the clamp
    # when it will not fit, and the sweep asserting the drawn rect never exceeds
    # the allowance the margins left (which is what keeps a margin from being
    # overlapped). RED until the binary built on 2026-08-08 has launched once;
    # that is the correct verdict, not a defect, and the first launch turns it
    # green.
    "GameScale": "the Video > Game size mirror of game-scale.lua",
    # The margin layout (margin_panels.cpp): the C++ mirror of
    # scripts/ui/margin-layout.lua's compute(), including the committed game
    # size the zoom decides and which sides may absorb the leftover. It was
    # checkable ONLY by a live probe until now, and a probe needs a cleared
    # rig - so on a machine with the game open, the mirror had no witness at
    # all. Its non-vacuity control is "the commitment is what makes the
    # difference": a mirror ignoring that input passes every other case.
    # RED until the binary built on 2026-08-08 has launched once; that is the
    # correct verdict, not a defect, and the first launch turns it green.
    "MarginFit": "the margin layout's mirror of margin-layout.lua",
    # The Input Viewer's six settings (margin_publish.cpp): the ini round trip
    # ConfigAppSave/Load gained on 2026-08-08, plus the clamp that puts a
    # stored value back in range. Until then NONE of the six was persisted --
    # set them, restart, gone -- and the only way to check the fix is to
    # launch, change a setting, quit and launch again, which needs a cleared
    # rig. The two cases that can actually lose data are a lane name
    # containing a space ("roll slide") and the empty/non-empty control.
    # RED until the binary built on 2026-08-08 has launched once; that is the
    # correct verdict, not a defect, and the first launch turns it green.
    "ViewerCfg": "the Input Viewer's settings <-> ini round trip and clamp",
    # The body ribbon's bounds guard (margin_panels.cpp): MarginBodyColourOf's
    # test that an unrecognised body code cannot index past body_col[]. Until
    # 2026-08-09 the draw site indexed that array with NO test of its own and
    # the only thing keeping the read in range was a clamp in the Lua ingest, in
    # another translation unit -- so growing MarginBodyState by two states (the
    # airborne pair) was one loosened clamp away from an out-of-bounds read with
    # no crash and no error. Its non-vacuity control is the CANARY: the buffer
    # is longer than MARGIN_BODY_COUNT and the entries past the end hold known
    # values, so the assertion is "an out-of-range code does not return the
    # value at that index", which is unsatisfiable without a guard. RED until
    # the binary built on 2026-08-09 has launched once; that is the correct
    # verdict, not a defect, and the first launch turns it green.
    "BodyRibbon": "the body ribbon's out-of-range colour-index guard",
}

LINE_RE = re.compile(r"^\[(?P<tag>[A-Za-z0-9_]+)\]\s+selftest\s+"
                     r"(?P<passed>\d+)/(?P<total>\d+)\s+pass(?P<rest>.*)$")

LOG_NAME = "input_history_debug.log"

# `lemalta paths` COLOURS ITS OUTPUT, and it colours the path itself in two
# pieces -- directory in one SGR sequence, basename in another. So a naive
# split() hands back
#
#     '\x1b[35m/home/nbee/dev/anita/\x1b[0m\x1b[95mfbneo-rr\x1b[0m'
#
# which os.path.exists() answers False for, whatever is actually on disk.
#
# `[MEASURED 2026-08-07]` That is exactly what happened: this tool reported
#     FAIL  no input_history_debug.log under <path>
#           the emulator has not run, so no self-test has reported.
# while the log sat beside the exe at 2.5 MB, six minutes old, with a passing
# score in it. **A false FAIL that names the wrong cause is worse than no gate**
# -- the instructed fix is "go run a probe", which cannot help, and the real
# verdict never gets read. Strip the escapes before parsing anything.
ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")


def resolve_fbneo_rr():
    """The fbneo-rr checkout, per lemalta's own manifest.

    NEVER a hardcoded path. Returns None with a reason when lemalta cannot say,
    which the caller reports as a failure rather than skipping.
    """
    try:
        out = subprocess.run(["lemalta", "paths"], capture_output=True,
                             text=True, timeout=30).stdout
    except (OSError, subprocess.SubprocessError) as exc:
        return None, "could not run `lemalta paths` (%s)" % exc

    for line in ANSI_RE.sub("", out).splitlines():
        parts = line.split()
        # "✓ fbneo_rr        /home/.../fbneo-rr   (manifest)"
        if len(parts) >= 3 and parts[1] == "fbneo_rr":
            return parts[2], None
    return None, "`lemalta paths` listed no fbneo_rr entry"


def read_last_lines(path):
    """Last self-test line per tag, plus the file's age in minutes."""
    latest = {}
    with open(path, "r", errors="replace") as fh:
        for line in fh:
            m = LINE_RE.match(line.strip())
            if m:
                latest[m.group("tag")] = m
    age_min = (time.time() - os.path.getmtime(path)) / 60.0
    return latest, age_min


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true",
                    help="exit 1 on a non-perfect score, a missing tag, or a "
                         "missing log (the default is to report and exit 0)")
    ap.add_argument("--max-age-min", type=float, default=None,
                    help="also fail when the log is older than this many "
                         "minutes -- use it to refuse a stale verdict")
    args = ap.parse_args()

    root, why = resolve_fbneo_rr()
    if root is None:
        print("FAIL  %s" % why)
        return 1 if args.check else 0

    path = os.path.join(root, LOG_NAME)
    if not os.path.exists(path):
        # A MISSING LOG IS A FAILURE. It means the emulator has not run since
        # the file was last cleared, so there is no verdict -- and "no verdict"
        # must never read as "passing".
        print("FAIL  no %s under %s" % (LOG_NAME, root))
        print("      the emulator has not run, so no self-test has reported.")
        print("      run any probe (`lemalta test <rom> --alongside ...`) first;")
        print("      the self-tests fire at process start, so even a run that")
        print("      times out refreshes them.")
        return 1 if args.check else 0

    latest, age_min = read_last_lines(path)
    failures = 0

    print("%s  (last written %.0f min ago)" % (path, age_min))
    for tag, what in sorted(SELFTEST_TAGS.items()):
        m = latest.get(tag)
        if m is None:
            print("FAIL  [%s] never reported -- %s" % (tag, what))
            failures += 1
            continue
        passed, total = int(m.group("passed")), int(m.group("total"))
        rest = m.group("rest").strip()
        if total == 0:
            print("FAIL  [%s] reported 0 assertions -- a self-test that checks "
                  "nothing passes by saying nothing" % tag)
            failures += 1
        elif passed == total:
            print("ok    [%s] %d/%d -- %s" % (tag, passed, total, what))
        else:
            print("FAIL  [%s] %d/%d %s" % (tag, passed, total, rest))
            print("      %s" % what)
            failures += 1

    if args.max_age_min is not None and age_min > args.max_age_min:
        print("FAIL  the verdict is %.0f min old (limit %.0f) -- it is not "
              "evidence about the binary you just built"
              % (age_min, args.max_age_min))
        failures += 1

    if failures:
        print("\n%d self-test check(s) FAILED" % failures)
        return 1 if args.check else 0

    print("\nall in-process self-tests report a perfect score")
    return 0


if __name__ == "__main__":
    sys.exit(main())
