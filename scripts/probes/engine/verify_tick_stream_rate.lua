--[[
  Does the frameskip tick stream fire ONCE per logic tick?

  Every duration this project has measured through
  frameskip.get_current_frame_frameskip_data() is denominated in stream
  emissions. If the stream fires twice per tick, every one of those numbers is
  double -- which is exactly the ~2.4x by which measured actionable frames
  exceed the ROM animation sums (Phase 22).

  GROUND TRUTH: LOGICAL_FRAME_COUNTER (0xFF8081). MainGameLoop increments it
  exactly once per iteration at 0x008E10, before anything else in the frame.
  It is a byte, so it wraps at 256 -- handled.

  A ratio of 1.00 clears the stream and the 2x lies elsewhere (frame durations
  in 2-tick units is the other candidate). A ratio of 2.00 means the stream is
  the bug and a lot of measured numbers need halving.

  RESULT 2026-07-30: 1.937, over-firing. The cause was NOT the hook address --
  run-ahead stepped every displayed frame twice and both steps reached Lua, so
  every exec hook everywhere fired 2.000x (scripts/probes/engine/investigate_exec_hook_rate.lua).
  Worked around by emitting once per emu.framecount().

  RESULT 2026-07-31: that workaround became the opposite bug. fbneo-rr
  74377fd75 gates Lua hooks on !SpecIsResim(), so speculation no longer reaches
  a script and the framecount dedupe was left DROPPING one real tick every time
  a displayed frame advanced the logic clock twice -- 0.909/tick at speed 3.
  Fixed by emitting on every FORWARD move of LOGICAL_FRAME_COUNTER. Now 1.003
  at game speed 0 AND 3, with zero gaps at both.

  THIS CHECK HAS BEEN MADE TO FAIL ON PURPOSE, which is the only reason to
  trust it. Re-instating the framecount dedupe reproduces the historical
  failure exactly -- speed 3: 0.909/tick, 41 skipped ticks, worst gap 2 --
  while speed 0 still reads a clean 1.003 with zero gaps. That last part is
  why this bug survived so long: the regime harnesses pin by default is the
  one regime that cannot expose it.

  IT MUST BE ABLE TO FAIL IN BOTH DIRECTIONS. Over-firing is the bug we found;
  the dedupe that fixes it could just as easily hide the opposite one, where a
  tick produces NO emission and every duration comes out short. So this
  asserts the ratio AND that consecutive emissions are exactly one logical
  frame apart. Both regimes are measured, because the first version of this
  fix passed at speed 0 and failed at speed 3 -- pinning speed 0 (the harness
  default) tests the stream only where nothing is ever skipped, which is the
  one regime it is not needed for. A check that cannot fail reads as evidence
  and is worse than no check.

    lemalta test --alongside --lua scripts/probes/engine/verify_tick_stream_rate.lua \
      --log verify_tick_stream_rate.log --marker TICK_RATE_DONE --timeout 120

  Log lands at scripts/probes/engine/verify_tick_stream_rate.log.

  EXPECT: `SUMMARY: 11 passed, 0 failed` -- five checks per regime, both
  regimes, plus the a5 check. Committed run:
  scripts/verify_tick_stream_rate.log, 2026-07-31 (the pre-move location; a
  fresh run writes beside this file). `[MEASURED]`

      # speed: NOT pinned (currently 6) -- rates may reflect frameskip
      # speed 0: 400 emissions over 399 logical frames -> 1.003 per tick
      #   (0 same-frame repeats, 0 skipped ticks, worst gap 0)
      # speed 3: 400 emissions over 399 logical frames -> 1.003 per tick
      #   (0 same-frame repeats, 0 skipped ticks, worst gap 0)
      # a5 disagreed with SYSTEM_BASE 0 times at the sample point
      SUMMARY: 11 passed, 0 failed

  The "NOT pinned" line is `normal_speed = false` working as intended -- this
  file sets the speed per phase, so the harness must not.

  NOTE A DOC DISAGREEMENT: docs/move-record-notes.md and
  docs/handoff-scenario-pipeline.md both cite this file as "1.003/tick at
  game speed 0 and 3, 10/10". The log says 11. The a5 check was added after
  those lines were written; the LOG WINS -- expect 11, and 10 means the a5
  block did not run because frameskip.a5_mismatches is missing.

  DENOMINATOR, AND THIS FILE IS WHERE IT IS DEFINED FOR THE WHOLE REPO. The
  ratio is stream emissions per LOGIC TICK -- 400 emissions over 399
  advances of LOGICAL_FRAME_COUNTER -- never per displayed frame. Every
  duration elsewhere that is counted in stream emissions is only trustworthy
  while this reads 1.00.

  NON-VACUITY: "enough emissions to be worth a ratio" (> 100) and "the
  logical frame counter advanced" (ticks > 0), asserted per regime. Without
  them a stream that emitted nothing would divide by a zero span and report
  -1 rather than fail, and a stalled game would score a perfect ratio over a
  span of one.

  FAIL LOOKS LIKE, and the first of these is the one this file exists for:
    * speed 0 clean at 1.003 with 0 gaps, speed 3 at 0.909 with ~41 skipped
      ticks and worst gap 2. The framecount dedupe is back and is dropping
      one real tick every time a displayed frame advances the logic clock
      twice. Speed 0 alone CANNOT show this -- it is the one regime where
      nothing is ever skipped. Reproducible on purpose by re-instating that
      dedupe, which is the only reason to trust the green result.
    * ~1.94 or 2.00 per tick with a large same-frame-repeats count.
      Speculative steps are reaching Lua again -- fbneo-rr's !SpecIsResim
      gate regressed. Confirm with investigate_runahead_engaged.lua before
      touching frameskip-service.lua.
    * a ratio inside 0.95..1.05 with BOTH repeats and gaps nonzero. Firing
      twice on one tick and not at all on the next averages correct and is
      still wrong; that is why repeats and gaps are asserted separately from
      the ratio, and why a passing ratio is not on its own a pass.
    * "# a5 disagreed with SYSTEM_BASE N times" for N > 0. The sample point
      at 0x8E26 is reading through a register that is no longer the
      global-settings base, so every figure above it is plausible garbage
      from a wrong base rather than a measurement.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "frameskip stream emissions per logical frame",
  log = "verify_tick_stream_rate.log", marker = "TICK_RATE_DONE",
  -- `in_match` is a precondition, not a way of getting there: on a cold boot
  -- the rig sits in attract mode and the run aborts naming that instead of
  -- timing out. The savestate is what puts it in a match.
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  -- Speed is pinned PER PHASE below, not once by the harness. Pinning 0 for
  -- the whole run would test the stream only where nothing is ever skipped --
  -- the one regime it is not needed for.
  normal_speed = false,
  require = { in_match = true },
}
if not run then return end

local COUNTER    = MemoryMap.SYSTEM_BASE + 0x081
local SPEED_ADDR = MemoryMap.SYSTEM_BASE + 0x116
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local emissions, first, last, prev = 0, nil, nil, nil
local repeats, gaps, worst_gap = 0, 0, 0
local function reset()
  emissions, first, last, prev = 0, nil, nil, nil
  repeats, gaps, worst_gap = 0, 0, 0
end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  local c = memory.readbyte(COUNTER)
  emissions = emissions + 1
  if not first then first, prev, last = c, c, c
  else
    local d = (c - prev) % 256          -- byte counter wraps
    -- d == 1 is the contract. d == 0 means a second emission inside one
    -- logical frame (over-firing, the 2026-07-30 bug). d > 1 means a tick
    -- produced no emission at all (under-firing) -- the failure a naive
    -- dedupe would introduce while making the ratio look perfect.
    if d == 0 then repeats = repeats + 1
    elseif d > 1 then gaps = gaps + 1; if d > worst_gap then worst_gap = d end end
    last = last + d
    prev = c
  end
end)

-- Measure one frameskip regime. `speed` is the byte at 0xFF8116 -- 0 draws
-- every tick, 3 is the "turbo 3" that skips one tick in four. The stream
-- exists precisely so those undrawn ticks are still observable, so a rate
-- verified only at speed 0 has not been verified where it matters.
local prior_speed = memory.readbyte(SPEED_ADDR)
-- BOTH regimes are now asserted. Speed 3 used to be measured-but-excused at
-- 0.909/tick with 41 gaps, because the stream emitted once per DISPLAYED
-- frame and under frameskip one displayed frame can advance the logic clock
-- twice -- so the second tick was silently dropped.
--
-- The excuse was that fixing it required deferring emission into the
-- speculative step, which would roll back any subscriber that ACTS
-- (joypad.set, a register clamp) -- the bug that silently broke the blockstun
-- sweep. That tension was real, and it is gone: fbneo-rr 74377fd75 gates
-- every Lua hook on !SpecIsResim(), so speculation never reaches a script and
-- "emit on every forward tick" is now complete AND act-safe at once.
-- Confirmed engaged rather than merely absent by
-- scripts/probes/engine/investigate_runahead_engaged.lua (resim_steps +458 over 240 frames,
-- is_resim observed TRUE zero times inside the hook).
--
-- Asserting speed 3 is the whole point of this file. Harnesses pin speed 0 by
-- default, which is the one regime where nothing is ever skipped -- i.e. the
-- regime this stream is NOT needed for. A check that only runs there cannot
-- fail for the reason it exists.
local function measure(speed, want)
  memory.writebyte(SPEED_ADDR, speed)
  for _ = 1, 8 do emu.frameadvance() end   -- let the new regime take effect
  reset()
  local waited = 0
  while emissions < want and waited < 2000 do emu.frameadvance(); waited = waited + 1 end
  local ticks = (last or 0) - (first or 0)
  local ratio = ticks > 0 and (emissions / ticks) or -1
  run.log(("# speed %d: %d emissions over %d logical frames -> %.3f per tick"
    .. "  (%d same-frame repeats, %d skipped ticks, worst gap %d)")
    :format(speed, emissions, ticks, ratio, repeats, gaps, worst_gap))
  Dev.check(run, ticks > 0, ("speed %d: the logical frame counter advanced"):format(speed))
  Dev.check(run, emissions > 100, ("speed %d: enough emissions to be worth a ratio"):format(speed))
  -- Asserted at every speed: an emission must never be a rollback artefact.
  -- Stated separately from the ratio, because a stream that fires twice on one
  -- tick and not at all on the next averages 1.000 and is still wrong.
  Dev.check(run, repeats == 0,
    ("speed %d: no two emissions share a logical frame (got %d)"):format(speed, repeats))
  Dev.check(run, ratio > 0.95 and ratio < 1.05,
    ("speed %d: stream fires ~once per logical frame (got %.3f)"):format(speed, ratio))
  Dev.check(run, gaps == 0,
    ("speed %d: no logical frame passed without an emission (got %d, worst gap %d)")
      :format(speed, gaps, worst_gap))
  return ratio
end

run.log("# 1.00 = one emission per logical frame, the contract")
run.log("# ~2.00 = a speculative step is reaching Lua (investigate_exec_hook_rate.lua)")
run.log("# <1.00 = ticks are being DROPPED -- the turbo failure this file exists for")
measure(0, 400)    -- every tick drawn -- the contract
measure(3, 400)    -- frameskip -- the regime the stream exists for

-- The sample point (0x8E26) is post-dispatch, where a5 is assumed to still be
-- the global-settings base. Assumed, so asserted: a wrong base would return
-- plausible garbage from every read above rather than fail.
if frameskip.a5_mismatches then
  local mismatches = frameskip.a5_mismatches()
  run.log(("# a5 disagreed with SYSTEM_BASE %d times at the sample point"):format(mismatches))
  Dev.check(run, mismatches == 0,
    ("a5 is the global-settings base at 0x8E26 (got %d mismatches)"):format(mismatches))
end

memory.writebyte(SPEED_ADDR, prior_speed)
Dev.finish(run)
