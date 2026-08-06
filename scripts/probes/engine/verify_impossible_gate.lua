--[[
  Feature 1's deliberate failure: a gate that CANNOT fire.

  docs/re-harness-tooling-todo.md asks for this by name -- "An impossible gate
  fails with phase name + gate value. Make it fail on purpose once." The
  message is the deliverable, not the failure: on a timeout the harness must
  say WHICH PHASE stalled and WHAT ITS GATE SAW, because

      phase 'close_distance' timed out after 300 ticks; |dx| was 84, needed <= 36

  is the line that saves the next session, and

      TIMEOUT

  is the line that costs it.

  THIS SCRIPT IS SUPPOSED TO FAIL. lemalta reports it red. That is the pass
  condition, which is why it cannot live in verify_guards_fire.lua -- a run that
  must fail and a run that must succeed cannot share a summary line. What is
  asserted is the CONTENT of the failure, and that assertion lives in the shell:

    lemalta test vsavj --alongside --lua scripts/probes/engine/verify_impossible_gate.lua \
      --log verify_impossible_gate.log --marker IMPOSSIBLE_GATE_DONE --timeout 120
    grep -q "phase 'impossible' timed out after 20 ticks" \
      scripts/probes/engine/verify_impossible_gate.log
    grep -q "no distance is ever negative" \
      scripts/probes/engine/verify_impossible_gate.log

  EXPECT: `SUMMARY: 2 passed, 1 failed`, and BOTH greps exiting 0.

  Two passes and one failure, not "0 passed, 1 failed" as this header claimed
  until 2026-08-06. Timeline's own three end-of-run checks are what the SUMMARY
  counts, and with the default single rep they are: "every rep was attempted"
  (1 == 1, passes), "every rep completed (no timeouts or aborts)" (0 == 1, and
  this is the deliberate failure), "every rep started from a freshly loaded
  savestate" (1 == 1, passes). Read the FAILING LINE, not the count -- a run
  that fails for any other reason also lands on 2/1.

  THE PASS CONDITION USED TO BE UNMEETABLE, so no old result from this probe
  can be judged. [MEASURED 2026-08-06, by reading the format strings; no run]

  Two separate defects, both in the assertion rather than in the measurement:

    * Until 2026-08-06 the header named `scripts/verify_impossible_gate.log` in
      BOTH places. lemalta resolves a BARE `--log` beside the SCRIPT
      (lemalta.py:4887-4892) because FBNeo chdir()s there, while the `grep` runs
      in your shell from the checkout root and needs the full path. So lemalta
      polled a file nothing writes and would have reported a hang, and both
      greps ran against that same absent file. That half was fixed by the header
      pass; `python3 tools/probe_headers.py --check` now covers Timeline.run
      harnesses, which is how it was found.

    * The second grep searched for "no distance is negative". The gate emits
      "no distance is ever negative". ONE WORD, and it never matched -- so even
      with the path right, the documented pass condition could not be satisfied
      by a correct run or an incorrect one. A check that cannot pass is as
      uninformative as one that cannot fail: both give the same answer whatever
      the run did. The giveaway was sitting three lines below it the whole time,
      in this header's own quoted "expected failure" block, which spells the
      phrase correctly.

  SO THE GREP STRINGS ARE NOW PINNED OFFLINE, AND NOTHING IS RESTATED. The line
  is built by Timeline.timeout_line -- extracted from the tick driver for this,
  since a comment cannot be tested -- and timeline_spec's "the impossible-gate
  line contains what its header greps for" READS THIS FILE: it pulls the two
  `grep -q` strings out of the header above and the phase's
  name/desc/timeout/gate_value out of the Lua below, builds the line those would
  actually produce, and asserts each grep matches it. Edit either side and the
  spec fails.

  Run it with `lua scripts/tests/run.lua` from the checkout root.

  DEMONSTRATED FAILING 2026-08-06, all four drift directions, one at a time:

    change the header grep back to "no distance is negative"
      -> grep 2 ... does not match the line the probe emits: "no distance is negative"
    change the gate_value below to "...can be below zero"
      -> grep 2 ... does not match ...: "no distance is ever negative"
    change this phase's `timeout = 20` to 25
      -> grep 1 ... does not match ...: "phase 'impossible' timed out after 20 ticks"
    change Timeline's format string to "gave up after %d ticks"
      -> grep 1 ..., plus the two format tests beside it

  The one thing it cannot catch is a wholesale reformatting of this file that
  defeats the pattern match -- that fails loudly naming the field it could not
  read, which is the cue to re-check the greps by hand rather than a false pass.

  Expected failure line, in full:

    # phase 'impossible' timed out after 20 ticks; gate was `a distance below
    #   zero, which no two positions can be`, |dx| was 174, and no distance
    #   is ever negative

  `|dx|` is whatever the savestate happens to hold; 174 is illustrative. The
  two greps deliberately avoid it -- the assertion is about the MESSAGE SHAPE,
  not about a distance.
]]

local Dev       = require 'scripts.dev.harness'
local Timeline  = require 'scripts.dev.timeline'
local MemoryMap = require 'scripts.state.memory-map'

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local X = MemoryMap.Player.X_POS

Timeline.run{
  name = "impossible_gate",
  title = "a gate that cannot fire -- THIS RUN IS EXPECTED TO FAIL",
  log = "verify_impossible_gate.log",
  marker = "IMPOSSIBLE_GATE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  -- The tape would be noise here; the artifact under test is one log line.
  tape = false,
  phases = {
    { name = "impossible",
      desc = "a distance below zero, which no two positions can be",
      observe = function()
        local a, b = memory.readword(P1 + X), memory.readword(P2 + X)
        local d = a - b
        return { dx = d < 0 and -d or d }
      end,
      -- The whole point of the feature: not just "it timed out", but what the
      -- gate was looking at when it gave up.
      gate_value = function(ctx)
        return ("|dx| was %s, and no distance is ever negative")
                 :format(tostring(ctx.cur.dx))
      end,
      until_ = function() return false end,
      timeout = 20 },
  },
  on_finish = function(_, log)
    log("# ^ THAT FAILURE IS THE PASS CONDITION. See this script's header.")
  end,
}
