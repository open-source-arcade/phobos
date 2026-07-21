--[[
  Example (ARCHITECTURAL): capture real in-emulator state sequences with
  `serpent`, replay them through the off-emulator test harness.

  The reactive migration's regression net (scripts/tests/) currently feeds
  trackers HAND-WRITTEN state tables. With serpent you can instead capture a
  REAL frame sequence from a live match and replay it deterministically in
  `lua scripts/tests/run.lua` -- real-data regression tests, no emulator.

  Flow:

  1) CAPTURE (in FBNeo, e.g. from a hotkey): each frame, snapshot
     globals.state.dummy; on stop, write a loadable Lua fixture.

       local cap = require './scripts/examples/replay_fixture'
       local frames = {}
       -- per frame: frames[#frames+1] = cap.shallow(globals.state.dummy)
       cap.save_fixture("scripts/tests/fixtures/dash_cancel.lua", frames)

  2) REPLAY (in the harness): load the fixture and push it through
     state-events, asserting tracker output -- like state_events_spec, but
     with captured real data:

       local frames = cap.load_fixture("scripts/tests/fixtures/dash_cancel.lua")
       SE.registerStart()
       for _, f in ipairs(frames) do SE.push(f) end
       assert(SE.deltas["p1_is_dashing"]:getValue().current == true)
]]

local serpent = require './scripts/vendor/serpent'

local M = {}

-- Snapshot a flat state table (one frame) so later mutation of the live
-- table doesn't rewrite captured history.
function M.shallow(t)
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

-- Serialize a captured frame array to a loadable fixture file.
function M.save_fixture(path, frames)
  local fh = assert(io.open(path, "w"))
  fh:write("return " .. serpent.block(frames, { comment = false }) .. "\n")
  fh:close()
end

-- Load a fixture back (in tests or in-emulator).
function M.load_fixture(path)
  local text = assert(io.open(path, "r")):read("*a")
  local ok, frames = serpent.load(text)
  assert(ok, "failed to load fixture: " .. tostring(path))
  return frames
end

return M
