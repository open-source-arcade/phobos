--[[
  Jump-in window tracking, split out of playerObject.lua's
  read_player_vars.

  Genuinely mixed-role: "did the jump-in attack land" is a DUMMY-side
  signal (whoever's getting hit), "how long was the player airborne" is a
  PLAYER-side signal (whoever's jumping in) -- both need to follow
  PlayerRoles independently, not the same side. Four subscriptions (both
  players' is_blocking_or_hit and in_air) so each callback can check
  whether it's currently the dummy's or the player's signal respectively.
]]

local RingBuffer = require './scripts/core/ringbuffer'
local StateEvents = require './scripts/core/state-events'
local PlayerRoles = require './scripts/state/player-roles'

local JumpInTracker = {}

local function handle_dummy_hit_delta(delta, player_prefix)
	if delta.previous == false and delta.current == true then
		local current = StateEvents.latest()
		if current and current[player_prefix.."_in_air"] then
			globals.stats.jump_in_attack_start = emu.framecount()
		end
	end
end

local function handle_player_air_delta(delta)
	if delta.previous == true and delta.current == false then
		globals.stats.jump_in_attack_end = emu.framecount()
		if globals.stats.jump_in_attack_end ~= nil and globals.stats.jump_in_attack_start ~= nil then
			local diff = globals.stats.jump_in_attack_end - globals.stats.jump_in_attack_start
			if diff < 30 then
				RingBuffer.push(globals.stats.jump_in_frames, 8, diff)
			end
		end
	end
end

function JumpInTracker.registerStart()
	-- Dummy got hit -- check if the PLAYER (the other side) was airborne
	-- at that moment, using that side's own _in_air field.
	StateEvents.deltas["p1_is_blocking_or_hit"]:subscribe(function(delta)
		if PlayerRoles.dummy_num() == 1 then handle_dummy_hit_delta(delta, "p2") end
	end)
	StateEvents.deltas["p2_is_blocking_or_hit"]:subscribe(function(delta)
		if PlayerRoles.dummy_num() == 2 then handle_dummy_hit_delta(delta, "p1") end
	end)

	-- Player's own airborne-to-grounded transition closes the jump-in window.
	StateEvents.deltas["p1_in_air"]:subscribe(function(delta)
		if PlayerRoles.player_num() == 1 then handle_player_air_delta(delta) end
	end)
	StateEvents.deltas["p2_in_air"]:subscribe(function(delta)
		if PlayerRoles.player_num() == 2 then handle_player_air_delta(delta) end
	end)
end

return JumpInTracker
