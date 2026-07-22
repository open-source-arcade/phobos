--[[
  Dash start/end/length tracking, split out of playerObject.lua's
  read_player_vars (was ~35 lines of hand-rolled diffing across 3
  separate copies of the same "if prev.p1_is_dashing and not
  current.p1_is_dashing" condition). Reacts to the p1_is_dashing
  transition from scripts/state-events.lua.
]]

local RingBuffer = require './scripts/core/ringbuffer'
local StateEvents = require './scripts/core/state-events'

local DashTracker = {}

function DashTracker.registerStart()
	StateEvents.deltas["p1_is_dashing"]:subscribe(function(delta)
		if delta.previous == true and delta.current == false then
			-- dash ended
			globals.stats.last_dash_ended = emu.framecount()
			if globals.stats.last_dash_started ~= nil then
				local diff = globals.stats.last_dash_ended - globals.stats.last_dash_started
				-- short_hop_counter and dash_length_frames both track the
				-- same dash-ended diff, into differently-sized buffers --
				-- kept as two pushes (not consolidated into one buffer)
				-- to preserve exact original behavior.
				RingBuffer.push(globals.stats.short_hop_counter, 1000, diff)
				RingBuffer.push(globals.stats.dash_length_frames, 8, diff)
			end
		end

		if delta.previous == false and delta.current == true then
			-- dash started
			globals.stats.last_dash_started = emu.framecount()
			if globals.stats.last_dash_ended == nil then
				globals.stats.last_dash_ended = emu.framecount()
			end
			local diff = globals.stats.last_dash_started - globals.stats.last_dash_ended
			if diff < 75 then
				RingBuffer.push(globals.stats.time_between_dashes, 8, diff)
			end

			local current = StateEvents.latest()
			if current and current.p1_in_air then
				RingBuffer.push(globals.stats.airdash_heights, 8, current.p1_y)
			end
		end
	end)
end

return DashTracker
