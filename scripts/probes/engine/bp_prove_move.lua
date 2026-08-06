--[[
  Does the driven input actually produce a special move -- independently of any
  breakpoint?

      lemalta test --alongside \
        --lua scripts/probes/engine/bp_prove_move.lua \
        --log bp_prove_move.log --marker BP_PROVE_DONE --timeout 200

  ------------------------------------------------------------------------
  THIS PROBE'S OWN COMMITTED RESULT WAS WRONG, AND THE CAUSE WAS IN THIS FILE
  ------------------------------------------------------------------------

  The run preserved at `dev-scripts/bp_prove_move.log` (2026-07-26) reported:

      # phase 1 (IDLE):  special_entries=0 ... anim_changes=165 hook_hits=2291
      # phase 2 (qcf+P): special_entries=0 ... anim_changes=164 hook_hits=2301
      # INPUT NOT CONFIRMED: no special ever activated, in either phase.

  and that negative was then read as a fact about the qcf program, and used to
  void phase 2 of `bp_isolate.lua`. IT WAS A FACT ABOUT THIS PROBE'S KEY
  DISCOVERY. [MEASURED 2026-08-06, from source and from the sibling logs]

  The version that produced it resolved its own joypad names:

      if n:sub(-#suffix) == suffix and n:find("p1") then KEYS[role] = n end

  and had NO fallback. FBNeo names the keys "P1 Weak Punch" -- capital P -- so
  `("P1 Weak Punch"):find("p1")` is nil, every role went unresolved, KEYS came
  out EMPTY, and `drive()` built `set = {}` and called `joypad.set({})` for all
  900 frames of phase 2. The probe pressed NOTHING. That is CLAUDE.md's
  named failure mode ("a probe that pressed `hp P2` ... `joypad.set` had pressed
  nothing for 180 frames"), and `scripts/utilities/joypad-keys.lua` documents
  the same case-sensitivity trap in its own header.

  THREE PIECES OF EVIDENCE, none of which needs a new run:

  1. `bp_isolate.lua` carries the SAME lowercase test but ALSO a fallback loop,
     and its log records what the fallback found:
     `# resolved input keys: P1 Down / P1 Right / P1 Weak Punch`. So the names
     really are capital-P and the primary match really does fail.
  2. `scripts/probes/engine/bp_variant.log` drives the SAME motion at the SAME
     4-frames-per-step timing -- `Dev.PROGRAMS.qcf_punch` -- but through keys
     from `Dev.begin`, and reports `# idle phase: specials=0 (0 frames)` against
     `# input phase: specials=9 (474 frames) meter=0..135`. Same program, keys
     resolved, nine specials.
  3. This file had no harness at all: bare `io.open`, no savestate, no
     character precondition. It ran against whatever savestate lemalta loads by
     default, so even the character was unknown.

  WHAT FOLLOWS FROM THAT. The qcf program is not broken. `bp_isolate.lua`'s
  phase 2 was NOT pressing nothing, so its idle-vs-driven comparison is not void
  for the reason recorded -- and its actual finding stands on its own: an
  `_Attempt` address fires at the same rate idle and driven because it is a
  RECOGNISER that the game polls every actionable tick, not an event. See
  `scripts/state/breakpoint-catalog.lua`'s header and
  `scripts/probes/moves/verify_move_breakpoints.lua`.

  ------------------------------------------------------------------------
  WHAT THIS VERSION DOES
  ------------------------------------------------------------------------

  The same comparison, on the harness: a savestate, a character precondition,
  `require.inputs = true` so an empty key table STOPS the run in `Dev.begin`
  instead of quietly producing this probe's original answer, keys from
  `run.keys`, the motion from `Dev.qcf_program`, and real `Dev.check`s ending in
  a `SUMMARY` line that `lemalta` and `tools/probe_headers.py` can both see.

  The witness is still game state, never the hook: `ACTION_SUB_STATE == 0x0E`
  plus the meter, via `Dev.new_move_watch` -- harness.lua's own note says why
  ("a breakpoint hit count cannot tell you that, because it counts the check,
  not the move").

  EXPECT, in scripts/probes/engine/bp_prove_move.log:

      # ok   the recogniser hook fired at all (idle hits > 0)
      # ok   the IDLE phase produced no special
      # ok   the DRIVEN phase produced at least one special
      # ok   driven produced strictly more specials than idle
      SUMMARY: 4 passed, 0 failed
      BP_PROVE_DONE

  `[OPEN]` -- no log sits beside this file yet at this path; the numbers quoted
  above from `bp_variant.log` and `dev-scripts/bp_prove_move.log` are what the
  expectation is derived from.

  A FAILURE ON "the DRIVEN phase produced at least one special" IS NOW THE
  INTERESTING RESULT, and it is no longer explainable as dead keys -- Dev.begin
  refuses to start without them. It would mean the motion timing itself does not
  latch, which nothing in this repo has decoded: the 4-frames-per-step figure in
  `Dev.qcf_program` is a guess, and VSAV's input buffer depth is undecoded.

  The hook count is reported but NOT asserted beyond "> 0": this probe is about
  the input, and `verify_move_breakpoints.lua` is where hook behaviour is scored.
]]

local Dev       = require 'scripts.dev.harness'
local BP        = require 'scripts.core.breakpoints'

local run = Dev.begin{
  title = "the driven qcf input really produces a special, watched via game state",
  log = "bp_prove_move.log",
  marker = "BP_PROVE_DONE",
  savestate = "morrigan",
  require = { in_match = true, inputs = true, character = {[1] = "MO"} },
}
if not run then return end
local log = run.log

-- Armed only so its hit count can be reported next to the move counts. This
-- address is EXPECTED to fire constantly whether or not a move comes out --
-- that is the finding, not a defect.
local TARGET = "MO_SoulFist_Attempt"
local phase = "idle"
local hits = {idle = 0, driven = 0}
local ok, err = BP.on(TARGET, function() hits[phase] = hits[phase] + 1 end)
if not ok then log("# WARNING could not arm " .. TARGET .. ": " .. tostring(err)) end

local PHASE_TICKS = 600

local function run_phase(name, program)
  phase = name
  local watch = Dev.new_move_watch(1)
  local driver = Dev.new_driver(run.keys, program)
  for _ = 1, PHASE_TICKS do
    Dev.drive(driver)
    Dev.hold(run)
    emu.frameadvance()
    Dev.move_watch_tick(watch)
  end
  Dev.release_all()
  log(("# %-6s phase: %s  hook_hits=%d")
      :format(name, Dev.move_watch_summary(watch), hits[name]))
  return watch
end

local idle   = run_phase("idle",   Dev.PROGRAMS.idle)
local driven = run_phase("driven", Dev.qcf_program("lp"))

BP.disarm_all()

-- NON-VACUITY. If the hook never fired, the rig is not hooking anything and the
-- phase comparison is between two silences.
Dev.check(run, hits.idle > 0,
  ("the recogniser hook fired at all (%d idle hits) -- 0 means memory.registerexec "
   .. "did nothing and neither phase measured anything"):format(hits.idle))

Dev.check(run, idle.entries == 0,
  ("the IDLE phase produced no special (%d entries) -- if it does, the savestate "
   .. "is not neutral and the comparison below is meaningless"):format(idle.entries))

Dev.check(run, driven.entries > 0,
  ("the DRIVEN phase produced at least one special (%d entries, meter %d..%d) -- "
   .. "this is the check the original version of this probe failed, by pressing "
   .. "nothing"):format(driven.entries, driven.meter_lo or -1, driven.meter_hi or -1))

Dev.check(run, driven.entries > idle.entries,
  ("driven produced strictly more specials than idle (%d vs %d)")
    :format(driven.entries, idle.entries))

log(("# hook hits idle=%d driven=%d -- expected to be SIMILAR, because %s is a "
     .. "per-tick recogniser rather than an event")
    :format(hits.idle, hits.driven, TARGET))

Dev.finish(run)
