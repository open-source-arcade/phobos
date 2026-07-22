--[[
  Owns advancing the emulator one frame at a time, including honoring a
  pending pause request. Pulled out of macro.lua's gameLoop(), where this
  lived as a private `pausenow` flag only macro playback could set --
  that made "pause before the next frame" a macro-specific concept when
  it's really a general capability. Any system can call requestPause();
  macro.lua is just the first caller (used for its own
  "pause after playback ends" setting).

  Kept as a single, explicit tick() entry point so it stays easy to wrap
  with timing/instrumentation later without touching callers.
]]

local GameLoop = {}

local pause_requested = false

function GameLoop.requestPause()
	pause_requested = true
end

function GameLoop.tick()
	if pause_requested then
		emu.pause()
		pause_requested = false
	end
	emu.frameadvance()
end

return GameLoop
