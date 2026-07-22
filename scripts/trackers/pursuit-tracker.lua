--[[
  Pursuit window tracking (P1 and P2), split out of playerObject.lua's
  read_player_vars. Window start/end are tracker-local upvalues, not
  player_objects properties -- confirmed via grep that nothing outside
  read_player_vars read player_objects[2].p1_pursuit_window_started/
  ended (or the p2_ equivalents); only the resulting
  globals.stats.p*_last_pursuit_length was ever consumed elsewhere
  (timers.lua).
]]

local StateEvents = require './scripts/core/state-events'

local PursuitTracker = {}

function PursuitTracker.registerStart()
	local p1_window_started, p1_window_ended
	local p2_window_started, p2_window_ended

	StateEvents.deltas["p1_pursuit_ok"]:subscribe(function(delta)
		if delta.previous == false and delta.current == true then
			p1_window_started = emu.framecount()
		end
		if delta.previous == true and delta.current == false then
			p1_window_ended = emu.framecount()
		end
		if p1_window_ended and p1_window_started then
			globals.stats.p1_last_pursuit_length = p1_window_ended - p1_window_started
		end
	end)

	StateEvents.deltas["p2_pursuit_ok"]:subscribe(function(delta)
		if delta.previous == false and delta.current == true then
			p2_window_started = emu.framecount()
		end
		if delta.previous == true and delta.current == false then
			p2_window_ended = emu.framecount()
		end
		if p2_window_ended and p2_window_started then
			globals.stats.p2_last_pursuit_length = p2_window_ended - p2_window_started
		end
	end)
end

return PursuitTracker
