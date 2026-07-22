--[[
  Pushblock attempt/success and hit-or-block recovery timing, split out
  of playerObject.lua's read_player_vars.

  "Tech hit"/pushblock is a defensive maneuver the DUMMY performs in
  response to being hit/blocking (same category as GC, not throw-teching)
  -- so all three derived stats here (attempt count, success count,
  recovery/frames-between-attacks timing) track the dummy, consistently.

  Before PlayerRoles, this was hardcoded backwards for two of the three:
  total_pb_attempt_counter/successful_pb_counter read p1_* (the dummy's
  own signal only by coincidence when P1 happened to be the dummy),
  while frames_between_attacks already read p2_* ("tracks frame the
  dummy recovers", per the original comment) -- i.e. the two halves
  disagreed on which physical player was the dummy even under default
  play. Unified onto PlayerRoles.dummy_num() for all three, since that's
  the one that's actually correct regardless of which physical player
  ends up being the dummy.
]]

local RingBuffer = require './scripts/core/ringbuffer'
local StateEvents = require './scripts/core/state-events'
local PlayerRoles = require './scripts/state/player-roles'

local PushblockTracker = {}

local function handle_attempt_delta(delta)
	if delta.current == true and delta.previous == false then
		RingBuffer.push(globals.stats.total_pb_attempt_counter, 1000, 1)
	end
end

local function handle_success_delta(delta)
	if delta.current == true and delta.previous == false then
		RingBuffer.push(globals.stats.successful_pb_counter, 1000, 1)
	end
end

local function handle_recovery_delta(delta)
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
end

function PushblockTracker.registerStart()
	StateEvents.deltas["p1_is_blocking_or_hit"]:subscribe(function(delta)
		if PlayerRoles.dummy_num() == 1 then
			handle_attempt_delta(delta)
			handle_recovery_delta(delta)
		end
	end)
	StateEvents.deltas["p2_is_blocking_or_hit"]:subscribe(function(delta)
		if PlayerRoles.dummy_num() == 2 then
			handle_attempt_delta(delta)
			handle_recovery_delta(delta)
		end
	end)

	StateEvents.deltas["p1_tech_hit"]:subscribe(function(delta)
		if PlayerRoles.dummy_num() == 1 then handle_success_delta(delta) end
	end)
	StateEvents.deltas["p2_tech_hit"]:subscribe(function(delta)
		if PlayerRoles.dummy_num() == 2 then handle_success_delta(delta) end
	end)
end

return PushblockTracker
