--[[
  Real-data (here: synthetic seed) fixture replayed through state-events.

  Demonstrates the capture->replay regression pattern the vendored serpent
  enables: a captured frame sequence drives the delta bus off-emulator,
  asserting the transitions the trackers key off. Swap dash_sequence for a
  real capture.lua (from state-capture.lua / hotkey 2) to test against real
  match data.

  Note: state-events is a module singleton shared across specs, so this
  subscribes fresh and asserts only on ITS OWN pushed subsequence (edge
  detection is robust to any prior buffer contents).
]]

local H = require("harness")
local eq = H.assert.eq

local SE = require("./scripts/core/state-events")
local frames = require("fixtures.dash_sequence")

H.test("replay: captured dash sequence drives the state-events delta bus", function()
  SE.registerStart()

  local dash_starts = {}
  SE.deltas["p1_is_dashing"]:subscribe(function(d)
    if d.previous == false and d.current == true then
      dash_starts[#dash_starts + 1] = d.frame
    end
  end)

  for _, f in ipairs(frames) do SE.push(f) end

  eq(#dash_starts, 1) -- exactly one dash start in the sequence...
  eq(dash_starts[1], 2) -- ...on frame 2
  eq(SE.latest().frame, 6) -- last replayed frame
  eq(SE.deltas["p1_is_attacking"]:getValue().current, false) -- frame 6 state
end)
