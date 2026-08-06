--[[
  verify_input_lanes -- are the two input lanes actually two different things?

  WHAT A LANE IS. A named point in the frame at which the emulator read the
  driver input bytes. `human` is read after GetInput and before any writer;
  `engine` is read after `joypad.set`, the macro layer and movie replay. During
  a scripted drive or macro playback they genuinely differ, and THAT DIVERGENCE
  IS THE SIGNAL -- it is why the emulator captures both rather than moving one
  capture point, which is what an earlier pass of this work wrongly did.

  WHY THIS PROBE EXISTS, and it is the whole point: TWO LANES THAT ARE SILENTLY
  IDENTICAL PASS EVERY OTHER CHECK BY SAYING NOTHING. A build that captured the
  same bytes twice, or published one lane's ring under both names, would satisfy
  every geometry assertion in the suite and every row check in
  verify_pk_pair_row. The only thing that catches it is asserting the lanes
  DISAGREE when they must.

  A LUA-DRIVEN PROBE IS EXACTLY THAT CASE, which is what makes this checkable at
  all. `joypad.set` writes the driver bytes AFTER the human lane has been read,
  and no physical key is down on a headless rig -- so on every frame this probe
  holds a button, `human` says neutral and `engine` says pressed. A non-zero
  disagreement count is therefore REQUIRED, not merely expected.

  Macro playback is the other writer of the same class (it writes at a later
  stage still). It is NOT exercised here -- driving the Macro Editor from a
  probe is a separate rig -- so this measures the `joypad.set` writer only, and
  says so rather than implying coverage it does not have.

  THE CONTROL IS THE NEUTRAL STRETCH, and it is what stops this being a check
  that cannot fail. If the counter merely incremented per frame, or per pressed
  frame regardless of the lanes, a drive-only run could not tell. So: press for
  a while, then press NOTHING for a while, and require that the count GROWS in
  the first and does NOT grow in the second.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, see
  phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_input_lanes.lua \
      --log verify_input_lanes.log \
      --marker VERIFY_INPUT_LANES_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it. A --log carrying any other
  directory points the poller at a file nothing writes and reports a HANG on a
  run that succeeded.

  A PASS looks like:

    publication: input_lane = 2 (engine), input_pad = false
    non-vacuity: the DRIVE produced N > 0 disagreements on P1
    non-vacuity: the DRIVE produced N > 0 disagreements on P2
    control: the NEUTRAL stretch produced 0 further disagreements
    monotonic: the counter never went backwards
    VERIFY_INPUT_LANES_DONE ok=true

  A WRONG result is recognisable as one:
    - "the DRIVE produced 0 disagreements" is the headline FAILURE. Either the
      two lanes are being captured at the same point, or one of them is not
      being captured at all, or joypad.set stopped reaching the driver. All
      three make the whole two-lane feature a lie, and every other check in this
      repo would still pass.
    - a NEUTRAL stretch that keeps adding disagreements means the counter is not
      measuring the lanes -- it is counting frames, or comparing against a stale
      sample. That is the failure the "missing sample is not a disagreement"
      guard in InputHistoryCaptureLane exists to prevent.
    - `input_lane` absent means the build predates lane publication; nothing
      below it is measured and the probe says so rather than passing.
]]

local Dev        = require('scripts.dev.harness')
local MarginLayout = require('scripts.ui.margin-layout')
local JoypadKeys = require('scripts.utilities.joypad-keys')

local run = Dev.begin{
  title = "the two input lanes are two different things",
  log = 'verify_input_lanes.log',
  marker = 'VERIFY_INPUT_LANES_DONE',
  savestate = 'morrigan',
  require = { in_match = true, inputs = true, input_player = 1 },
}
if not run then return end
local log = run.log

if type(margin) ~= 'table' or not margin.layout then
  Dev.check(run, false, "this build exposes margin.layout()")
  Dev.finish(run); return
end

local K1 = run.keys or {}
local K2 = JoypadKeys.discover(log, 2)
if not (K1.hp and K2.hp) then
  Dev.check(run, false, "P1 and P2 hp keys resolved (P1=" .. tostring(K1.hp)
    .. " P2=" .. tostring(K2.hp) .. ")")
  Dev.finish(run); return
end

-- The published counter, per player. nil when the build does not publish it.
local function disagreements()
  local g = margin.layout()
  if type(g) ~= 'table' or type(g.lane_disagreements) ~= 'table' then return nil end
  return g.lane_disagreements[1], g.lane_disagreements[2]
end

local g0 = margin.layout()
if type(g0) ~= 'table' or g0.input_lane == nil then
  Dev.check(run, false, "this build publishes margin.layout().input_lane -- "
    .. "without it nothing below is measured")
  Dev.finish(run); return
end
local lane = MarginLayout.lane_choice(g0.input_lane)
local pad  = MarginLayout.pad_enabled(g0.input_pad, g0.viewer_mode)
log(("# publication: input_lane = %s (%s), input_pad = %s")
    :format(tostring(g0.input_lane), lane.key, tostring(pad)))
Dev.check(run, lane.key == "engine",
  ("publication: the margins are on the DEFAULT lane (%s) -- the default is "
   .. "what shipped, so a run that finds otherwise is measuring a rig somebody "
   .. "left switched over"):format(lane.key))

local backwards = 0
local prev1, prev2 = disagreements()
if prev1 == nil then
  Dev.check(run, false, "this build publishes margin.layout().lane_disagreements")
  Dev.finish(run); return
end

local function step(set)
  pcall(joypad.set, set or {})
  emu.frameadvance()
  local d1, d2 = disagreements()
  if d1 and prev1 and (d1 < prev1 or d2 < prev2) then backwards = backwards + 1 end
  prev1, prev2 = d1 or prev1, d2 or prev2
end

-- THE DRIVE. Held in bursts rather than continuously so the ring appends real
-- entries; the counter is per FRAME, so either would do, but this keeps the
-- run comparable with verify_pk_pair_row's.
local start1, start2 = prev1, prev2
log("# driving 120 frames of held HP on both pads")
for f = 1, 120 do
  local set = {}
  if (f % 22) < 14 then set[K1.hp] = true; set[K2.hp] = true end
  step(set)
  if f % 40 == 0 then log(("# frame %d/120, P1 disagreements %d"):format(f, prev1)) end
end
local drove1, drove2 = prev1 - start1, prev2 - start2

-- SETTLE FIRST, and this is a measured correction rather than a precaution.
-- `[MEASURED 2026-08-06]` without it the control reported 1/1 instead of 0/0:
-- the counter is read through margin.layout(), which republishes during the
-- shell's LAYOUT pass, and that runs on the render cadence rather than the
-- emulation one. So the final driven frame's disagreement can arrive one sample
-- after the frame that produced it and land inside the control window. It is
-- the layer/tick race phobos/CLAUDE.md describes, one level out.
--
-- Two neutral frames are enough for the publication to catch up, and taking
-- them BEFORE latching the baseline is better than widening the assertion to
-- "<= 1": a tolerance would also swallow a genuine off-by-one in the counter,
-- which is the thing this control exists to find.
for _ = 1, 2 do step{} end

-- THE CONTROL. Nothing pressed at all: no writer runs, so the two lanes read
-- the same bytes and the counter must stand still.
local base1, base2 = prev1, prev2
log("# control: 90 frames pressing NOTHING")
for _ = 1, 90 do step{} end
local idle1, idle2 = prev1 - base1, prev2 - base2

log(("# result: drove P1 %d P2 %d | idle P1 %d P2 %d | backwards %d")
    :format(drove1, drove2, idle1, idle2, backwards))

Dev.check(run, drove1 > 0,
  ("non-vacuity: the DRIVE produced %d > 0 disagreements on P1"):format(drove1))
Dev.check(run, drove2 > 0,
  ("non-vacuity: the DRIVE produced %d > 0 disagreements on P2"):format(drove2))
Dev.check(run, idle1 == 0 and idle2 == 0,
  ("control: the NEUTRAL stretch produced %d/%d further disagreements, expected 0/0")
    :format(idle1, idle2))
Dev.check(run, backwards == 0,
  ("monotonic: the counter went backwards on %d frames"):format(backwards))

Dev.finish(run)
