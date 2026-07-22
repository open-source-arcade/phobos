--[[
  Real-data fixture capture. When active, snapshots globals.state.dummy each
  frame; on stop, writes a loadable Lua fixture (via serpent) that the
  off-emulator harness (scripts/tests/) can replay through state-events --
  turning real match sequences into deterministic regression tests.

  Toggle from hotkey 2 (see hooks/hotkeys.lua). Zero cost when inactive:
  record() early-returns.
]]

local serpent = require './scripts/vendor/serpent'

local StateCapture = {}

local active = false
local frames = {}
local MAX_FRAMES = 600 -- ~10s at 60fps; guards against unbounded growth
local OUT_PATH = "scripts/tests/fixtures/capture.lua"

local function shallow(t)
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

function StateCapture.is_active() return active end

function StateCapture.start()
  frames = {}
  active = true
  print("[state-capture] recording globals.state.dummy...")
end

function StateCapture.stop()
  active = false
  local fh = io.open(OUT_PATH, "w")
  if not fh then
    print("[state-capture] could not open " .. OUT_PATH)
    return
  end
  fh:write("-- captured " .. #frames .. " frames of globals.state.dummy\n")
  fh:write("-- replay via scripts/tests/replay_fixture_spec.lua\n")
  fh:write("return " .. serpent.block(frames, { comment = false }) .. "\n")
  fh:close()
  print(string.format("[state-capture] wrote %d frames to %s", #frames, OUT_PATH))
end

function StateCapture.toggle()
  if active then StateCapture.stop() else StateCapture.start() end
end

-- Called every frame from hooks/register-before.lua; no-op unless recording.
function StateCapture.record(dummy_state)
  if not active or dummy_state == nil then return end
  if #frames >= MAX_FRAMES then
    StateCapture.stop()
    return
  end
  frames[#frames + 1] = shallow(dummy_state)
end

return StateCapture
