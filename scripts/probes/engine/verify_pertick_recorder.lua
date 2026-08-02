--[[
  Does the C++ timeline recorder capture EVERY logic tick, or only every frame?

  WHAT CHANGED. VsavTimelineRecordUpdate was called once per emulated frame from
  run.cpp. Above game_speed 0 the game computes one to two logic ticks inside a
  single emulated frame, so a per-frame sampler silently drops the extra ones --
  measured previously at turbo 3, 64 emulated frames carried 85 ticks. The
  recording then reads as if the exchange were shorter than it was. fbneo-rr now
  also samples from an exec hook on MainGameLoop's post-dispatch point
  (0x008E26) and dedupes on the game's own tick counter.

  THE CONTROL IS THE WHOLE TEST. At game_speed 0 every frame is exactly one
  tick, so per-frame and per-tick sampling produce identical counts and this
  check cannot fail. It must therefore run at a speed where the two clocks
  DIVERGE, and it must prove they diverged rather than assume it:

    1. ticks > frames             -- turbo is genuinely engaged
    2. samples == ticks           -- every tick was captured
    3. samples > frames           -- and that is strictly more than a
                                     per-frame sampler could have produced

  Without (1) and (3), (2) passes on a build with no per-tick path at all.

  `normal_speed = false` keeps the harness from pinning 0xFF8116 to 0, which it
  otherwise does so that every tick is drawn.

    lemalta test --alongside --lua scripts/probes/engine/verify_pertick_recorder.lua \
      --log pertick_recorder.log --marker PERTICK_DONE --timeout 200
]]
local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "the C++ recorder samples every tick, not every frame",
  log = "pertick_recorder.log", marker = "PERTICK_DONE",
  savestate = "zabel",
  require = { in_match = true },
  normal_speed = false,     -- the divergence IS the experiment
}
if not run then return end
local log = run.log

if type(vsav) ~= "table" or not vsav.recordcount then
  Dev.check(run, false, "this build exposes the vsav.record* bridge")
  Dev.finish(run); return
end

local SPEED_BYTE   = 0xFF8116   -- frameskip/turbo selector, see harness.lua
local TICK_COUNTER = 0xFF8081

local function ticks_over(frames)
  local t0 = memory.readbyte(TICK_COUNTER)
  local wraps, prev = 0, t0
  for _ = 1, frames do
    emu.frameadvance()
    local t = memory.readbyte(TICK_COUNTER)
    if t < prev then wraps = wraps + 1 end
    prev = t
  end
  return (prev - t0) + wraps * 256
end

local FRAMES = 180
local prior = memory.readbyte(SPEED_BYTE)

-- Turbo 3. The speed byte is re-written by the game on round start and menu
-- transitions, so it is set immediately before the window and re-read after,
-- rather than trusted for the duration.
memory.writebyte(SPEED_BYTE, 3)
emu.frameadvance()

vsav.recordreset()
Dev.check(run, vsav.recordcount() == 0, "the ring starts empty")

local ticks = ticks_over(FRAMES)
local samples = vsav.recordcount()
local after_speed = memory.readbyte(SPEED_BYTE)

memory.writebyte(SPEED_BYTE, prior)

log(("# speed %d (was %d, read back %d after the window)")
  :format(3, prior, after_speed))
log(("# %d frames carried %d logic ticks; the recorder stored %d samples")
  :format(FRAMES, ticks, samples))
log(("#   per-frame sampling could have stored at most %d"):format(FRAMES))

Dev.check(run, after_speed == 3,
  ("the speed byte held for the whole window (read back %d)"):format(after_speed))

-- (1) the control
Dev.check(run, ticks > FRAMES,
  ("the two clocks diverged: %d ticks over %d frames"):format(ticks, FRAMES))

-- (3) strictly better than per-frame -- stated before (2) because this is the
-- claim a passing (2) would otherwise be unable to support
Dev.check(run, samples > FRAMES,
  ("more samples than frames (%d > %d) -- a per-frame sampler could not")
    :format(samples, FRAMES))

-- (2) the measurement
Dev.check(run, samples == ticks,
  ("every tick captured (%d samples for %d ticks)"):format(samples, ticks))

Dev.finish(run)
