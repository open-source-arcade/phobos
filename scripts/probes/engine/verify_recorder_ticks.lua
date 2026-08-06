--[[
  The per-tick recorder: does it capture every tick, at BOTH speeds?

  THE CLAIM UNDER TEST, and the reason the whole recorder exists. The shipped
  C++ timeline recorder samples once per RunFrame and therefore stored 64
  samples for 85 game ticks at turbo -- 21 ticks never captured, silently and
  proportionally. This recorder samples the TICK stream instead, so its sample
  count must equal the distance the game's own counter (0xFF8081) travelled.

  SPEED 0 CANNOT FAIL THIS CHECK. At speed 0 one frame is one tick, so a
  frame-clock recorder and a tick-clock recorder produce identical numbers --
  and speed 0 is the regime Dev.begin pins by default, i.e. the one regime that
  hides the bug. The turbo leg is the actual test; the speed 0 leg is there to
  show the instrument works before the number that matters.

  ALSO TESTED: that the capture is atomic. It runs inside
  spec.rollout{hooks = true} (fbneo-rr 550c0ac4), so the machine is saved,
  stepped and restored -- and two identical rollouts from one anchor must
  produce identical recordings. That is the cheapest available control for
  frameskip phase noise, which has already been mistaken for a real difference
  in this project.

    lemalta test --alongside --lua scripts/probes/engine/verify_recorder_ticks.lua \
      --log recorder_ticks.log --marker RECORDER_DONE --timeout 300

  EXPECT: `SUMMARY: 9 passed, 0 failed`, from two regimes plus a control:

    # speed 0: 60 ticks recorded over 60 steps; counter span 60
    # turbo (speed 8): 80 ticks recorded over 60 steps; counter span 80
    # turbo: 80 ticks over 60 steps = 1.333 ticks/frame
    # control: two identical 30-step rollouts, 30 vs 30 rows

  THE TURBO ROW IS THE CLAIM. 80 ticks over 60 frames is the difference a
  frame-clock recorder loses: it would have scored 60 and reported a shorter
  exchange than happened. `1.333 ticks/frame` is that stated as a rate.

  THE CONTROL HAS A CONTROL, and this is the best-built part of the file.
  Two identical rollouts must record identical state -- but a recorder writing
  constant rows would pass that perfectly, so the probe then drives P2 and
  asserts the recording CHANGES: `driving P2 DOES change the recording -- so
  'identical' above is a real result`. If that line ever fails it retroactively
  voids the identity pass above it.

  [MEASURED 2026-08-04] `recorder_ticks.log` beside this file (Demitri): 9
  passed, 0 failed; speed 0 gave 60/60, turbo gave 80 ticks over 60 steps for a
  counter span of 80.

  FAIL LOOKS LIKE: `the rollout was observable: 0 ticks recorded` -- exec hooks
  were silent inside the rollout, which without this line surfaces as a
  bewildering coverage failure instead of a plain one. `TURBO: 60 ticks
  recorded over 60 frames` -- the recorder is on the frame clock after all, or
  speed 8 did not take. `TURBO: 60 samples for a counter span of 80` -- the
  original coverage bug. `two identical rollouts recorded identical state --
  first difference: row 14, x: 148 vs 151` -- capture is not atomic.

]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Observers = require 'scripts.state.observers'
local Recorder  = require 'scripts.dev.recorder'

local run = Dev.begin{
  title = "the per-tick recorder: full coverage at speed 0 and at turbo",
  log = "recorder_ticks.log", marker = "RECORDER_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log

if type(spec) ~= "table" or type(spec.rollout) ~= "function" then
  Dev.check(run, false, "spec.rollout is present"); Dev.finish(run); return
end
if not (type(emu) == "table" and emu.in_rollout) then
  -- Without the observable-rollout support the exec hook is silent inside a
  -- rollout and this probe would record zero ticks and report a confusing
  -- coverage failure. Name the real reason instead.
  Dev.check(run, false,
    "emu.in_rollout() exists -- this needs fbneo-rr's observable-rollout support")
  Dev.finish(run); return
end

local SPEED = MemoryMap.SYSTEM_BASE + 0x116
local function set_speed(v) memory.writebyte(SPEED, v) end

local STEPS = 60

local function capture(label, speed)
  set_speed(speed)
  -- Let the new speed take effect before anchoring, so the rollout's frames
  -- are all in the regime being measured.
  for _ = 1, 4 do emu.frameadvance() end

  local rec = Recorder.open{
    run = run, base = MemoryMap.P2_BASE,
    observers = Observers.WAKEUP, name = "rec_" .. label,
  }
  rec:start()
  local r, ticks = rec:rollout{ steps = STEPS }
  rec:stop()

  local n, expected = rec:coverage()
  log(("# %s (speed %d): %d ticks recorded over %d steps; counter span %s")
    :format(label, speed, ticks, STEPS, tostring(expected)))
  log(("#   first tick %s, last tick %s, in-rollout rows %d")
    :format(tostring(rec.first_tick), tostring(rec.last_tick), rec:summary().rollout_rows))
  return rec, r, n, expected, ticks
end

-- ---------------------------------------------------------------- speed 0
local rec0, r0, n0, exp0, ticks0 = capture("speed0", 0)
Dev.check(run, ticks0 > 0,
  ("the rollout was observable: %d ticks recorded (0 means hooks were silent)"):format(ticks0))
Dev.check(run, r0 and r0.restored, "the speed-0 rollout restored the machine")
Dev.check(run, exp0 ~= nil and n0 == exp0,
  ("speed 0: %d samples for a counter span of %s -- every tick captured")
    :format(n0, tostring(exp0)))
Dev.check(run, math.abs(ticks0 - STEPS) <= 2,
  ("speed 0: ticks ~= steps (%d vs %d), as expected when one frame is one tick")
    :format(ticks0, STEPS))

-- ---------------------------------------------------------------- turbo
-- Game speed 8 is "turbo 3": the frameskip pattern computes ~4 logic ticks per
-- 3 emulated frames, so a 60-step rollout should carry meaningfully more than
-- 60 ticks. This is the leg that can fail.
local rec8, r8, n8, exp8, ticks8 = capture("turbo", 8)
Dev.check(run, r8 and r8.restored, "the turbo rollout restored the machine")
Dev.check(run, exp8 ~= nil and n8 == exp8,
  ("TURBO: %d samples for a counter span of %s -- every tick captured")
    :format(n8, tostring(exp8)))

-- The headline. A frame-clock recorder scores exactly STEPS here; this one
-- must score more, and the excess is the ticks the old recorder lost.
log(("# turbo: %d ticks over %d steps = %.3f ticks/frame")
  :format(ticks8, STEPS, ticks8 / STEPS))
Dev.check(run, ticks8 > STEPS,
  ("TURBO: %d ticks recorded over %d frames -- a frame-clock recorder would "
   .. "have scored %d and lost the difference"):format(ticks8, STEPS, STEPS))

-- ---------------------------------------------------------------- control
-- Two identical rollouts from the same anchor must record the same thing.
-- Without this, a difference between two runs cannot be told from phase noise.
set_speed(0)
for _ = 1, 4 do emu.frameadvance() end
local a = Recorder.open{ run = run, base = MemoryMap.P2_BASE,
                         observers = Observers.WAKEUP, name = "ctrl_a" }
a:start(); a:rollout{ steps = 30 }; a:stop()
local b = Recorder.open{ run = run, base = MemoryMap.P2_BASE,
                         observers = Observers.WAKEUP, name = "ctrl_b" }
b:start(); b:rollout{ steps = 30 }; b:stop()

local same, differing = true, nil
if #a.rows ~= #b.rows then
  same, differing = false, ("row counts differ: %d vs %d"):format(#a.rows, #b.rows)
else
  for i = 1, #a.rows do
    for _, f in ipairs(a.plan) do
      if a.rows[i][f.key] ~= b.rows[i][f.key] then
        same = false
        differing = ("row %d, %s: %s vs %s")
          :format(i, f.key, tostring(a.rows[i][f.key]), tostring(b.rows[i][f.key]))
        break
      end
    end
    if not same then break end
  end
end
log(("# control: two identical 30-step rollouts, %d vs %d rows"):format(#a.rows, #b.rows))
Dev.check(run, same,
  "two identical rollouts recorded identical state" ..
  (differing and (" -- first difference: " .. differing) or ""))

-- The negative control for THAT check: the recorder must be capable of seeing
-- a difference at all, or "identical" proves nothing. Drive P2 and compare.
local plan = {}
for i = 1, 30 do
  plan[i] = { p2 = { dir = 6, buttons = { false, false, false, false, false, i % 2 == 0 } } }
end
local c = Recorder.open{ run = run, base = MemoryMap.P2_BASE,
                         observers = Observers.WAKEUP, name = "ctrl_c" }
c:start(); c:rollout{ steps = 30, inputs = plan }; c:stop()
local moved = false
for i = 1, math.min(#a.rows, #c.rows) do
  if a.rows[i].anim ~= c.rows[i].anim or a.rows[i].x ~= c.rows[i].x then moved = true break end
end
Dev.check(run, moved,
  "driving P2 DOES change the recording -- so 'identical' above is a real result")

set_speed(0)
Dev.finish(run)
