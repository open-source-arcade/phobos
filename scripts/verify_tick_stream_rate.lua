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

    lemalta test --lua scripts/verify_tick_stream_rate.lua \
      --log verify_tick_stream_rate.log --marker TICK_RATE_DONE --timeout 120
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "frameskip stream emissions per logical frame",
  log = "verify_tick_stream_rate.log", marker = "TICK_RATE_DONE",
  require = { in_match = true },
}
if not run then return end

local COUNTER = MemoryMap.SYSTEM_BASE + 0x081
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local emissions, first, last, prev = 0, nil, nil, nil
frameskip.get_current_frame_frameskip_data():subscribe(function()
  local c = memory.readbyte(COUNTER)
  emissions = emissions + 1
  if not first then first, prev, last = c, c, c
  else
    local d = (c - prev) % 256          -- byte counter wraps
    last = last + d
    prev = c
  end
end)

local waited = 0
while emissions < 400 and waited < 2000 do emu.frameadvance(); waited = waited + 1 end

local ticks = (last or 0) - (first or 0)
local ratio = ticks > 0 and (emissions / ticks) or -1
run.log(("# %d stream emissions over %d logical frames -> %.3f per tick")
  :format(emissions, ticks, ratio))
run.log("# 1.00 = the stream is fine, the 2x is elsewhere (durations in 2-tick units?)")
run.log("# 2.00 = the stream double-fires and measured durations are doubled")
Dev.check(run, ticks > 0, "the logical frame counter advanced at all")
Dev.check(run, ratio > 0.95 and ratio < 1.05,
  ("stream fires ~once per logical frame (got %.3f)"):format(ratio))
Dev.finish(run)
