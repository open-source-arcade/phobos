--[[
  Is run-ahead ACTUALLY ENGAGED, or merely absent?

  investigate_exec_hook_rate.lua now measures 1.000 hook firings per logical
  tick at every game speed, where it measured ~1.98 on 2026-07-30. Two
  explanations fit that number equally well and they have OPPOSITE consequences:

    (a) fbneo-rr 74377fd75 gates Lua hooks on !SpecIsResim(), so run-ahead
        still steps every frame twice and the second step no longer reaches
        Lua. The fix worked.
    (b) Run-ahead is simply not running in this configuration (headless, or
        the ini is not being read), so there is no second step to gate.
        Nothing is fixed and the doubling returns on the desktop target.

  The rate CANNOT tell these apart -- both give 1.000. That is exactly the
  failure mode CLAUDE.md warns about: a measurement that reads as a clean
  result while being blind to the thing it is for.

  emu.resim_steps() exists for precisely this question. LUA_API.md:745 --
  "Mainly for tests: an A/B of run-ahead on vs off is vacuous unless this
  moved." If it moves, run-ahead is engaged and (a) holds. If it stays at
  zero, (b) holds and the hook-rate result does not generalise.

  THE CONTROL. Asserting "resim_steps moved" alone cannot fail informatively
  -- if it reads 0 we learn only that this run saw none. So this also asserts
  emu.is_resim() is FALSE at every point a script can observe: that is the
  positive statement that the gate is doing its job rather than that
  speculation never happened. Together: speculation DID occur, and no script
  callback ever ran inside it.

    lemalta test --alongside --lua scripts/probes/engine/investigate_runahead_engaged.lua \
      --log runahead_engaged.log --marker RUNAHEAD_DONE --timeout 120

  Log lands at scripts/probes/engine/runahead_engaged.log.

  EXPECT: `SUMMARY: 7 passed, 0 failed` -- two API-presence checks, the
  question (resim_steps moved), the non-vacuity check, two gate assertions
  and the confirmed-frame check. Committed run:
  scripts/runahead_engaged.log, 2026-08-01 (the pre-move location; a fresh
  run writes beside this file). `[MEASURED]`

      # over 240 frameadvances:
      #   emu.resim_steps      +458  (1.908 per frame)
      #   emu.frame_confirmed  +240
      #   emu.framecount       +240
      #   exec hook 0x8E10     240 calls
      #   is_resim seen TRUE   0 in hook, 0 in frame loop
      # NOTE framecount-vs-confirmed drift: 0
      SUMMARY: 7 passed, 0 failed

  and the INTERPRETATION block ending "Run-ahead IS running and Lua never
  sees it." The same +458 / 0-in-hook pair is cited in docs/harness.md §5
  and docs/handoff-scenario-pipeline.md §2. `[MEASURED]`

  THE NON-VACUITY CHECK is "the exec hook fired at all" (hook_calls > 0),
  and it is load-bearing rather than decorative: if the registerexec on
  0x008E10 never armed, hook_saw_resim stays 0 and the gate assertion passes
  by observing nothing at all. 0 firings would satisfy every downstream
  check by saying nothing -- which is precisely the shape this repo keeps
  paying for.

  DENOMINATOR: FRAMES. The loop calls emu.frameadvance() exactly 240 times,
  so 1.908 is resim steps per FRAME, not per logic tick. The two coincide
  here because the harness pins game_speed to 0 -- and the exec hook on
  0x008E10, the instruction that increments the logic tick counter, reading
  exactly 240 is what proves it rather than assumes it. At any other speed
  they diverge and 1.908 stops being comparable to anything.

  FAIL LOOKS LIKE:
    * "emu.resim_steps +0" and `6 passed, 1 failed`. Run-ahead did NOT
      engage in this configuration, so the 1.000/tick hook rate measured
      elsewhere proves nothing about the gate and must not be generalised to
      the desktop target. The check's own message says this.
    * "is_resim seen TRUE N in hook" with N > 0. The !SpecIsResim gate is
      leaking, speculation reaches Lua again, and every exec-hook-denominated
      count in this repo is inflated -- historically by 2.000x.
    * "exec hook 0x8E10 0 calls" while resim_steps still moves. The hook did
      not arm; the two gate checks are vacuous passes. Check 4 is what turns
      that into a visible failure.
    * a nonzero "framecount-vs-confirmed drift". framecount is counting
      speculative steps the confirmed clock did not, so any dedupe keyed on
      emu.framecount() is dropping real ticks -- the 2026-07-31 regression
      in verify_tick_stream_rate.lua.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "is run-ahead engaged, and is the observer gate holding",
  log = "runahead_engaged.log", marker = "RUNAHEAD_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end

local COUNTER = MemoryMap.SYSTEM_BASE + 0x081

-- Does the API even exist in this build? Report rather than crash -- an
-- absent function and a zero reading mean very different things.
local has_resim_steps = type(emu.resim_steps) == "function"
local has_is_resim    = type(emu.is_resim) == "function"
run.log(("# emu.resim_steps present: %s"):format(tostring(has_resim_steps)))
run.log(("# emu.is_resim    present: %s"):format(tostring(has_is_resim)))
Dev.check(run, has_resim_steps, "emu.resim_steps() exists in this build")
Dev.check(run, has_is_resim, "emu.is_resim() exists in this build")
if not (has_resim_steps and has_is_resim) then Dev.finish(run) return end

local FRAMES = 240
local start_resim = emu.resim_steps()
local start_conf  = emu.frame_confirmed()
local start_fc    = emu.framecount()
local start_tick  = memory.readbyte(COUNTER)

-- Sample is_resim from a per-frame vantage AND from inside an exec hook --
-- the hook is the one that matters, since that is where every probe in this
-- repo does its work.
local hook_calls, hook_saw_resim = 0, 0
memory.registerexec(0x008E10, function()
  hook_calls = hook_calls + 1
  if emu.is_resim() then hook_saw_resim = hook_saw_resim + 1 end
end)

local loop_calls, loop_saw_resim = 0, 0
for _ = 1, FRAMES do
  emu.frameadvance()
  loop_calls = loop_calls + 1
  if emu.is_resim() then loop_saw_resim = loop_saw_resim + 1 end
end

local d_resim = emu.resim_steps() - start_resim
local d_conf  = emu.frame_confirmed() - start_conf
local d_fc    = emu.framecount() - start_fc
local d_tick  = 0
do -- byte counter, wraps at 256
  local prev = start_tick
  local now = memory.readbyte(COUNTER)
  d_tick = (now - prev) % 256
end

run.log(("# over %d frameadvances:"):format(FRAMES))
run.log(("#   emu.resim_steps      +%d  (%.3f per frame)"):format(d_resim, d_resim / FRAMES))
run.log(("#   emu.frame_confirmed  +%d"):format(d_conf))
run.log(("#   emu.framecount       +%d"):format(d_fc))
run.log(("#   exec hook 0x8E10     %d calls"):format(hook_calls))
run.log(("#   is_resim seen TRUE   %d in hook, %d in frame loop"):format(hook_saw_resim, loop_saw_resim))

-- THE QUESTION.
Dev.check(run, d_resim > 0,
  ("run-ahead is ENGAGED -- resim_steps moved (+%d). If this fails the "
   .. "1.000/tick hook rate proves nothing about the gate."):format(d_resim))

-- THE CONTROL: speculation happened AND no script callback ran inside it.
Dev.check(run, hook_calls > 0, "the exec hook fired at all")
Dev.check(run, hook_saw_resim == 0,
  ("the observer gate holds: no exec-hook callback ran during re-simulation "
   .. "(saw %d)"):format(hook_saw_resim))
Dev.check(run, loop_saw_resim == 0,
  ("no frame-loop observation landed during re-simulation (saw %d)"):format(loop_saw_resim))

-- frame_confirmed must NOT count the speculative steps; framecount may.
Dev.check(run, d_conf > 0, "the confirmed-frame counter advanced")
run.log(("# NOTE framecount-vs-confirmed drift: %d (nonzero means framecount "
  .. "counted steps the confirmed clock did not)"):format(d_fc - d_conf))

run.log("# INTERPRETATION")
if d_resim > 0 and hook_saw_resim == 0 then
  run.log("#   Run-ahead IS running and Lua never sees it. The 1.000/tick rate")
  run.log("#   is the GATE working, not run-ahead being absent. Dedupes that")
  run.log("#   exist to suppress speculative firings are now dead weight, and")
  run.log("#   any framecount-based dedupe is DROPPING real ticks at turbo.")
elseif d_resim == 0 then
  run.log("#   Run-ahead did NOT engage here. The hook-rate result is scoped to")
  run.log("#   this configuration only and must NOT be generalised to desktop.")
end

Dev.finish(run)
