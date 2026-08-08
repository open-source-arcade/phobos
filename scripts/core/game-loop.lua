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

-- THE FIRST REAL CALLER SINCE macro.lua's, and it is worth naming because this
-- function sat with none for long enough to be reported as dead: a rewind
-- scrub asks for a pause so the frame it landed on can be looked at, and so
-- the machine accepts no input until the user deliberately resumes.
-- scripts/state/scrub-live.lua's `pause_after_seek` is the caller.
function GameLoop.requestPause()
	pause_requested = true
end

-- Whether a pause is armed and not yet consumed. FOR AN ASSERTION, not for
-- control flow: `tick()` is the only consumer and a second reader deciding
-- things off this flag would be a second owner of it.
--
-- A probe needs this because it drives frames itself rather than through
-- `tick()`, so it can never observe the pause actually happening -- and
-- "requested a pause" and "the emulator stopped" are different claims that
-- must not be able to stand in for one another.
function GameLoop.pausePending()
	return pause_requested
end

-- Consume the request: true exactly once per requestPause(), false after.
--
-- SPLIT OUT OF tick() SO IT CAN BE TESTED, and split rather than duplicated so
-- there is still ONE consumer. A spec cannot call tick() -- that would need
-- `emu` -- so before this existed the flag was sticky across cases, and the
-- first spec to arm it left every later one reading a pause it did not
-- request. That is state leaking between specs, which CLAUDE.md is explicit is
-- a real defect on both sides: the flag had no way to be drained except
-- through the emulator.
function GameLoop.takePause()
	if not pause_requested then return false end
	pause_requested = false
	return true
end

function GameLoop.tick()
	if GameLoop.takePause() then
		emu.pause()
	end
	emu.frameadvance()
end

return GameLoop
