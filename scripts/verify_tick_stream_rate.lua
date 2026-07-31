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

  RESULT 2026-07-30: 1.937, and the cause was NOT the hook address. See
  scripts/investigate_exec_hook_rate.lua -- run-ahead (`nVidRunahead 1`) makes
  fbneo-rr step every displayed frame twice and discard the second, so every
  exec hook everywhere fires 2.000x. Fixed here by emitting only when
  LOGICAL_FRAME_COUNTER moves forward, which also absorbs the rollback's
  backwards steps. Now 1.003 at game speed 0 AND 3.

  IT MUST BE ABLE TO FAIL IN BOTH DIRECTIONS. Over-firing is the bug we found;
  the dedupe that fixes it could just as easily hide the opposite one, where a
  tick produces NO emission and every duration comes out short. So this
  asserts the ratio AND that consecutive emissions are exactly one logical
  frame apart. Both regimes are measured, because the first version of this
  fix passed at speed 0 and failed at speed 3 -- pinning speed 0 (the harness
  default) tests the stream only where nothing is ever skipped, which is the
  one regime it is not needed for. A check that cannot fail reads as evidence
  and is worse than no check.

    lemalta test --lua scripts/verify_tick_stream_rate.lua \
      --log verify_tick_stream_rate.log --marker TICK_RATE_DONE --timeout 120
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
  Dev.check(run, ratio > 0.95 and ratio < 1.05,
    ("speed %d: stream fires ~once per logical frame (got %.3f)"):format(speed, ratio))
  -- Stated separately from the ratio: a stream that fires twice on one tick
  -- and not at all on the next averages 1.000 and is still wrong.
  Dev.check(run, repeats == 0,
    ("speed %d: no two emissions share a logical frame (got %d)"):format(speed, repeats))
  Dev.check(run, gaps == 0,
    ("speed %d: no logical frame passed without an emission (got %d, worst gap %d)")
      :format(speed, gaps, worst_gap))
  return ratio
end

run.log("# 1.00 = one emission per logical frame, the contract")
run.log("# ~2.00 = run-ahead is stepping each frame twice and the dedupe is not")
run.log("#         suppressing the speculative step (investigate_exec_hook_rate.lua)")
measure(0, 400)   -- every tick drawn
measure(3, 400)   -- one tick in four computed and never drawn

memory.writebyte(SPEED_ADDR, prior_speed)
Dev.finish(run)
