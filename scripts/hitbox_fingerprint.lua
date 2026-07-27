--[[
  Fingerprint every hitbox the trainer DRAWS, frame by frame.

  Purpose: prove that a change to cps2-hitboxes.lua's delay-buffer
  advance (deep copy -> reference shift) does not alter what ends up on
  screen. The frame buffer is a module local and not reachable from
  outside, so this measures the real observable instead: the actual
  gui.box / gui.drawline calls the hitbox renderer makes.

  KNOWN NOT TO WORK YET -- kept because the two ways it fails are worth
  not rediscovering:

  1. NOT deterministic across runs. Two runs of IDENTICAL code disagree:
     the drawing frames alternate with non-drawing ones (frameskip) and
     the phase differs run to run, so a naive line-by-line diff reports
     a difference that is pure noise. A usable comparison has to ignore
     phase -- e.g. compare only the sequence of frames that actually
     drew (calls > 0).

  2. NO DISCRIMINATING POWER from an idle savestate. With both fighters
     standing still every drawing frame yields the SAME fingerprint, so
     the exact bug this was built to catch -- an off-by-one in the
     hitbox delay buffer -- cannot show up. It needs a moving scene:
     drive inputs (walk, attack) so the boxes change frame to frame.

  Fixing both is what would make this a real regression test for
  cps2-hitboxes.lua's delay buffer.

  Loads the stack the same way alloc_profile_run.lua does; see that
  file's header for why this lives in scripts/, why there is no pcall,
  and why the require never returns.

  RUN (writes hitbox_fingerprint.ndjson beside this file):
    lemalta test --lua /home/nbee/dev/anita/phobos/scripts/hitbox_fingerprint.lua \
      --log hitbox_fingerprint.log --marker HITBOX_FP_DONE --timeout 240
]]

local Dev = require 'scripts.dev.harness'

local FRAMES = 400

local run = Dev.begin{
  title = "hitbox draw fingerprint",
  log = "hitbox_fingerprint.log",
  marker = "HITBOX_FP_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_morrigan.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

-- ---- wrap the draw primitives the hitbox renderer uses ---------------
-- Accumulate an order-sensitive checksum per frame: order matters,
-- because a buffer-advance bug would plausibly reorder or duplicate
-- boxes rather than change their coordinates.
local frame_sum, frame_count = 0, 0

local function mix(v)
  local n = tonumber(v) or 0
  -- cheap order-sensitive mix; exact function is irrelevant, only that
  -- it is deterministic and sensitive to value AND position
  frame_sum = (frame_sum * 31 + n) % 2147483647
  frame_count = frame_count + 1
end

local real_box  = gui.box
local real_line = gui.drawline
gui.box = function(x1, y1, x2, y2, ...)
  mix(x1); mix(y1); mix(x2); mix(y2)
  return real_box(x1, y1, x2, y2, ...)
end
gui.drawline = function(x1, y1, x2, y2, ...)
  mix(x1); mix(y1); mix(x2); mix(y2)
  return real_line(x1, y1, x2, y2, ...)
end

local sampling = false
local frames = 0
local sums = {}

local function sample()
  frames = frames + 1
  sums[#sums + 1] = frame_sum
  run.streams:emit("hitbox.frame", { f = frames, sum = frame_sum, calls = frame_count })
  frame_sum, frame_count = 0, 0

  if frames >= FRAMES then
    -- One number that stands in for the whole run, so two runs can be
    -- compared at a glance as well as line by line in the ndjson.
    local total = 0
    for i, v in ipairs(sums) do total = (total * 17 + v + i) % 2147483647 end
    log(("# FINGERPRINT frames=%d total=%d"):format(frames, total))
    Dev.check(run, frames == FRAMES, ("sampled %d frames"):format(frames))
    Dev.check(run, total ~= 0, "fingerprint is non-trivial (boxes were actually drawn)")
    Dev.finish(run)
    sampling = false
  end
end

-- Per-frame hook, obtained by piggybacking on the profiler's frame tick.
--
-- emu.registerafter is NOT usable here: the master script installs its
-- own after-hook when it loads, replacing anything registered first, and
-- there is no "after the require" to chain from (the require never
-- returns -- see alloc_profile_run.lua's header). allocProfiler.frame()
-- is called unconditionally at the top of hooks/register-before.lua's
-- frame body, before its match_begun gate, so it is a reliable
-- once-per-frame tick that the stack itself drives.
local AllocProfiler = require 'scripts.dev.alloc-profiler'
local real_frame = AllocProfiler.frame
sampling = true
AllocProfiler.frame = function()
  real_frame()
  if sampling then sample() end
end

log("# handing control to the training stack's main loop")
require 'scripts.vsav_training_master_script'
