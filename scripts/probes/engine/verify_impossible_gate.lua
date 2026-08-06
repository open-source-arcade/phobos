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

  THIS SCRIPT IS SUPPOSED TO FAIL. It ends in `SUMMARY: 0 passed, 1 failed`
  and lemalta reports it red. That is the pass condition, which is why it
  cannot live in verify_guards_fire.lua -- a run that must fail and a run that
  must succeed cannot share a summary line. What is asserted is the CONTENT of
  the failure, and that assertion lives in the shell:

    lemalta test vsavj --alongside --lua scripts/probes/engine/verify_impossible_gate.lua \
      --log verify_impossible_gate.log --marker IMPOSSIBLE_GATE_DONE --timeout 120
    grep -q "phase 'impossible' timed out after 20 ticks" \
      scripts/probes/engine/verify_impossible_gate.log
    grep -q "no distance is negative" scripts/probes/engine/verify_impossible_gate.log

  THE TWO PATHS ABOVE ARE DIFFERENT ON PURPOSE, and getting that wrong is what
  this header did until 2026-08-06. `--log` is passed to lemalta, which resolves
  a BARE name beside the SCRIPT (lemalta.py:4887-4892) because FBNeo chdir()s
  there. The `grep` runs in your shell, from the checkout root, so it needs the
  full path. This header previously said `scripts/verify_impossible_gate.log` in
  BOTH places -- so lemalta polled a file nothing writes and would have reported
  a hang, and both greps ran against that same absent file and could never
  match. A probe whose entire pass condition is two greps had a pass condition
  that could not fire. `python3 tools/probe_headers.py --check` now covers
  Timeline.run harnesses like this one, which is how it was found.

  Expected failure, in full:

    # phase 'impossible' timed out after 20 ticks; gate was `a distance below
    #   zero, which no two positions can be`, |dx| was 174, and no distance
    #   is ever negative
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
