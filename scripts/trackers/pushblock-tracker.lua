--[[
  Pushblock attempt/success and hit-or-block recovery timing, split out
  of playerObject.lua's read_player_vars.
]]

local RingBuffer = require './scripts/core/ringbuffer'
local StateEvents = require './scripts/core/state-events'

local PushblockTracker = {}

function PushblockTracker.registerStart()
	StateEvents.deltas["p1_is_blocking_or_hit"]:subscribe(function(delta)
		if delta.current == true and delta.previous == false then
			RingBuffer.push(globals.stats.total_pb_attempt_counter, 1000, 1)
		end
	end)

	StateEvents.deltas["p1_tech_hit"]:subscribe(function(delta)
		if delta.current == true and delta.previous == false then
			RingBuffer.push(globals.stats.successful_pb_counter, 1000, 1)
		end
	end)

	StateEvents.deltas["p2_is_blocking_or_hit"]:subscribe(function(delta)
		-- tracks frame the dummy recovers from hit or block stun
		if delta.previous == true and delta.current == false then
			globals.stats.p2_hit_or_block_end = emu.framecount()
		end
		-- tracks the frames between recovering from hit or block and next attack
		if delta.current == true and delta.previous == false then
			globals.stats.p2_hit_or_block_begin = emu.framecount()
			if globals.stats.p2_hit_or_block_end == nil then
				globals.stats.p2_hit_or_block_end = emu.framecount()
			end
			local diff = globals.stats.p2_hit_or_block_begin - globals.stats.p2_hit_or_block_end
			if diff < 20 then
				RingBuffer.push(globals.stats.frames_between_attacks, 10, diff)
			end
		end
	end)
end

return PushblockTracker
