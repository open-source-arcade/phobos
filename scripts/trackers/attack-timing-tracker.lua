--[[
  Dash-to-attack and attack-to-dash gap timing, split out of
  playerObject.lua's read_player_vars. Subscribes to both p1_is_attacking
  and p1_is_dashing -- the attack-to-dash-gap case reacts to the same
  dash-started transition dash-tracker.lua does; both independently set
  globals.stats.last_dash_started = emu.framecount() to the same value,
  same as the original single-function version did.
]]

local RingBuffer = require './scripts/core/ringbuffer'
local StateEvents = require './scripts/core/state-events'

local AttackTimingTracker = {}

function AttackTimingTracker.registerStart()
	StateEvents.deltas["p1_is_attacking"]:subscribe(function(delta)
		-- tracks the time between dash start and attack start
		if delta.current == true and delta.previous == false then
			globals.stats.last_attack_started = emu.framecount()
			if globals.stats.last_dash_started ~= nil then
				local diff = globals.stats.last_attack_started - globals.stats.last_dash_started
				if diff < 75 then
					RingBuffer.push(globals.stats.time_between_dash_start_attack_start, 8, diff)
				end
			end
		end
		-- tracks the frame the last attack ended on
		if delta.previous == true and delta.current == false then
			globals.stats.last_attack_ended = emu.framecount()
		end
	end)

	StateEvents.deltas["p1_is_dashing"]:subscribe(function(delta)
		-- tracks the time between attack end and dash start
		if delta.current == true and delta.previous == false then
			globals.stats.last_dash_started = emu.framecount()
			if globals.stats.last_attack_ended == nil then
				globals.stats.last_attack_ended = emu.framecount()
			end
			local diff = globals.stats.last_dash_started - globals.stats.last_attack_ended
			if diff < 75 then
				RingBuffer.push(globals.stats.time_between_attack_end_dash_start, 8, diff)
			end
		end
	end)
end

return AttackTimingTracker
