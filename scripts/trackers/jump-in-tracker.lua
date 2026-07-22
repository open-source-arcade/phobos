--[[
  Jump-in window tracking, split out of playerObject.lua's
  read_player_vars.
]]

local RingBuffer = require './scripts/core/ringbuffer'
local StateEvents = require './scripts/core/state-events'

local JumpInTracker = {}

function JumpInTracker.registerStart()
	StateEvents.deltas["p2_is_blocking_or_hit"]:subscribe(function(delta)
		if delta.previous == false and delta.current == true then
			local current = StateEvents.latest()
			if current and current.p1_in_air then
				globals.stats.jump_in_attack_start = emu.framecount()
			end
		end
	end)

	StateEvents.deltas["p1_in_air"]:subscribe(function(delta)
		if delta.previous == true and delta.current == false then
			globals.stats.jump_in_attack_end = emu.framecount()
			if globals.stats.jump_in_attack_end ~= nil and globals.stats.jump_in_attack_start ~= nil then
				local diff = globals.stats.jump_in_attack_end - globals.stats.jump_in_attack_start
				if diff < 30 then
					RingBuffer.push(globals.stats.jump_in_frames, 8, diff)
				end
			end
		end
	end)
end

return JumpInTracker
