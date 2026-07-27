--[[
  Spec for scripts/dev/pipeline-probe.lua.

  This instrument answers "can a RAM value be drawn on the frame it was
  discovered?" -- and a wrong answer here invalidates every other sync
  figure rather than just being one bad number, so the failure modes are
  worth pinning:

    * byte counters wrap at 256; a raw subtraction reads as -254 and
      would look like a huge negative offset once every few seconds;
    * "in-frame" must require the offset to be CONSISTENTLY zero, not
      merely zero on average -- an offset that alternates 0/1 is not
      in-frame, and averaging would hide it;
    * with no end-of-frame reading yet, it must say so rather than
      report a zero, since zero is the answer that means "all good".
]]

local H = require("harness")
local PipelineProbe = require("scripts.dev.pipeline-probe")

local function clocks(emu, anim, logic)
  return { emu = emu, anim = anim, logic = logic }
end

H.test("pipeline probe: zero offset means the overlay draws in-frame", function()
  local p = PipelineProbe.new()
  for i = 1, 50 do
    p:mark_before(clocks(i, i, i))
    p:mark_after(clocks(i, i + 1, i + 1))
    p:mark_draw(clocks(i, i + 1, i + 1))     -- same clocks as end-of-frame
  end
  H.assert.eq(p:draws_in_frame(), true, "no offset at all")
  H.assert.ok(p:verdict():find("IN%-FRAME"), "and the verdict says so")
end)

H.test("pipeline probe: a consistent offset is reported, not averaged away", function()
  local p = PipelineProbe.new()
  for i = 1, 50 do
    p:mark_before(clocks(i, i, i))
    p:mark_after(clocks(i, i + 1, i + 1))
    p:mark_draw(clocks(i + 1, i + 2, i + 2))   -- one frame ahead
  end
  H.assert.eq(p:draws_in_frame(), false, "one frame ahead is not in-frame")
  local r = p:report()
  H.assert.eq(r.emu.mode, 1, "emu offset reported")
  H.assert.eq(r.anim.mode, 1, "anim offset reported")
  H.assert.ok(p:verdict():find("AHEAD"), "verdict names the direction")
  H.assert.ok(p:verdict():find("subtract"),
    "and says the other figures need correcting by it")
end)

H.test("pipeline probe: an alternating offset is NOT in-frame", function()
  -- The subtle one. Mean offset here is 0.5; a mode-or-mean test alone
  -- could round it to 0 and wrongly declare the pipeline clean.
  local p = PipelineProbe.new()
  for i = 1, 50 do
    local ahead = (i % 2 == 0) and 1 or 0
    p:mark_before(clocks(i, i, i))
    p:mark_after(clocks(i, i + 1, i + 1))
    p:mark_draw(clocks(i + ahead, i + 1 + ahead, i + 1 + ahead))
  end
  H.assert.eq(p:draws_in_frame(), false,
    "an offset that varies is not a pipeline you can draw in-frame on")
  H.assert.eq(p:report().emu.constant, false, "and it is reported as inconsistent")
end)

H.test("pipeline probe: byte counters wrapping do not fake a huge offset", function()
  local p = PipelineProbe.new()
  p:mark_before(clocks(1, 254, 254))
  p:mark_after(clocks(1, 255, 255))
  local s = p:mark_draw(clocks(1, 1, 1))     -- wrapped past 255
  H.assert.eq(s.anim, 2, "two ticks past 255 is 2, not -254")
  H.assert.eq(s.logic, 2, "same for the logic counter")
end)

H.test("pipeline probe: says so when there is no end-of-frame sample", function()
  local p = PipelineProbe.new()
  local s, why = p:mark_draw(clocks(1, 1, 1))
  H.assert.eq(s, nil, "no sample without an end-of-frame reading")
  H.assert.ok(why ~= nil, "and it explains why rather than reporting 0")
  H.assert.eq(p:draws_in_frame(), nil, "verdict is unknown, not 'in-frame'")
end)

H.test("pipeline probe: tracks how far the game advanced within a frame", function()
  -- after-minus-before on the game's own clock: 0 on a skipped tick, 1
  -- on a drawn one. Distinguishes a frameskip artefact from a render
  -- pipeline offset.
  local p = PipelineProbe.new()
  for i = 1, 30 do
    local advance = (i % 3 == 0) and 0 or 1
    p:mark_before(clocks(i, i, i))
    p:mark_after(clocks(i, i + advance, i + advance))
    p:mark_draw(clocks(i, i + advance, i + advance))
  end
  local r = p:report()
  H.assert.eq(r.emulated_per_frame.constant, false,
    "the game does not advance on every emulator frame (frameskip)")
  H.assert.eq(r.emulated_per_frame.min, 0, "skipped ticks advance it by 0")
  H.assert.eq(r.emulated_per_frame.max, 1, "drawn ticks advance it by 1")
end)
