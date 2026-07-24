--[[
  Combo hit-count + combo-damage tracker, ported from peon2's
  fbneo-training-mode (code/gamelogic.lua's comboHandler -- see
  https://github.com/peon2/fbneo-training-mode). Not previously covered:
  healthAndMeter.lua's existing dmg_calc tracks a single completed hit's
  red/white damage split (P2 side only, refreshed once per hit-end
  transition) -- there was no running hit-count or accumulated
  in-progress combo total anywhere in this codebase before this file.

  Symmetric (P1 side and P2 side both tracked, like pushblock-tracker.lua)
  rather than hardcoded to "the dummy" -- callers pick whichever side they
  want (globals.state.dummy.p1_is_blocking_or_hit's own consumer,
  PlayerRoles.dummy_num(), decides that; this module doesn't assume it).

  Per-frame polling (registerBefore-style, not a StateEvents delta
  subscription) is deliberate, not an oversight: peon2's own comboHandler
  is likewise called every frame, and a hit landing mid-combo does not
  reliably produce a fresh state-events transition on
  p1_is_blocking_or_hit/p2_is_blocking_or_hit (the flag can stay
  continuously true across multiple hits in a combo -- only its OWN
  false->true/true->false edges fire a delta, not the individual hits
  inside). Health deltas need to be sampled every frame regardless, so
  this follows healthAndMeter.lua's own last_red/last_white polling
  pattern instead of forcing an edge-triggered shape that would just
  reimplement the same per-frame state machine inside a subscribe
  callback.

  ComboTracker.update() is the pure core (explicit inputs, explicit state
  table, no globals/memory touched) so it's fully unit-testable off
  -emulator; ComboTracker.registerBefore() is the thin per-frame wrapper
  that supplies real reads via MemoryMap.

  Known limitation (see memory-map.lua's peon2 cross-check note,
  KNOWN_ISSUES #5): "is_hurt" here is BLOCKING_OR_HIT_FLAG == 2, which is
  true for both hitstun AND blockstun -- unlike peon2's own hitstun-only
  flag (unconfirmed on this codebase's own addresses, see
  MemoryMap.Unconfirmed.PEON2_HITSTUN_FLAG_LOW/HIGH), so a blocked string
  that chips white life will currently count as combo hits here too. Not
  resolved -- flagged, not silently trusted either way.
]]

local ComboTracker = {}

-- state: { [1] = {...}, [2] = {...} } one slot per physical player,
-- tracking the combo currently being INFLICTED ON that player (i.e.
-- combo[1] is "P1 is getting comboed").
function ComboTracker.new_state()
	return {
		[1] = { active = false, hits = 0, damage = 0, last_hits = 0, last_damage = 0 },
		[2] = { active = false, hits = 0, damage = 0, last_hits = 0, last_damage = 0 },
		last_red = { [1] = nil, [2] = nil },
		last_white = { [1] = nil, [2] = nil },
	}
end

-- Pure update for one player's slot. red/white are this frame's current
-- RED_LIFE/WHITE_LIFE reads for that player; is_hurt is this frame's
-- BLOCKING_OR_HIT_FLAG-derived boolean (see limitation above).
function ComboTracker.update(state, player, red, white, is_hurt)
	local slot = state[player]
	local last_red = state.last_red[player]
	local last_white = state.last_white[player]

	if is_hurt then
		if not slot.active then
			slot.active = true
			slot.hits = 0
			slot.damage = 0
		end
		local red_delta = (last_red or red) - red
		local white_delta = (last_white or white) - white
		if red_delta > 0 or white_delta > 0 then
			slot.hits = slot.hits + 1
			slot.damage = slot.damage + red_delta + white_delta
		end
	elseif slot.active then
		slot.active = false
		slot.last_hits = slot.hits
		slot.last_damage = slot.damage
	end

	state.last_red[player] = red
	state.last_white[player] = white
	return slot
end

local MemoryMap = require './scripts/state/memory-map'

local live_state = ComboTracker.new_state()

-- dummy_state is a snapshot in the shape state-events.lua/dummyState.lua
-- produce (globals.state.dummy or StateEvents.latest()) -- reused rather
-- than re-reading BLOCKING_OR_HIT_FLAG a second time per frame, same
-- rationale as healthAndMeter.lua's own registerBefore() comment.
function ComboTracker.registerBefore(dummy_state)
	for _, player in ipairs({ 1, 2 }) do
		local red = memory.readword(MemoryMap.addr(player, MemoryMap.Player.RED_LIFE))
		local white = memory.readword(MemoryMap.addr(player, MemoryMap.Player.WHITE_LIFE))
		local is_hurt = dummy_state and dummy_state["p" .. player .. "_is_blocking_or_hit"] or false
		ComboTracker.update(live_state, player, red, white, is_hurt)
	end
	return live_state
end

function ComboTracker.get_state()
	return live_state
end

-- Test/reset hook -- not called from the live pipeline.
function ComboTracker.reset()
	live_state = ComboTracker.new_state()
	return live_state
end

return ComboTracker
