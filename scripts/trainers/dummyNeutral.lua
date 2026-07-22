local PlayerRoles = require './scripts/state/player-roles'

-- Each state's `input` depends on the dummy's CURRENT facing (towards/away
-- are runtime values, not literals), so this is a dispatch table of small
-- factory functions rather than a plain value table.
--
-- Hardcoded to "P2 is the dummy" throughout (key names, p2_toward_btn/
-- p2_away_btn reads below) -- only the top-level controlling_p1 check
-- routes through PlayerRoles for now; making this apply when P1 is the
-- dummy is a separate, larger follow-up (needs a mirrored P1 branch, not
-- just flipping this condition -- see the P1/P2 role-simplification plan).
local DUMMY_NEUTRAL_STATES = {
	[1] = function(towards, away) return {name = "stand", input = {} } end,
	[2] = function(towards, away) return {name = "down-back", input = {"P2 Down", away} } end,
	[3] = function(towards, away) return {name = "down", input = {"P2 Down"} } end,
	[4] = function(towards, away) return {name = "down-forward", input = {"P2 Down", towards} } end,
	[5] = function(towards, away) return {name = "back", input = { away} } end,
	[6] = function(towards, away) return {name = "forward", input = { towards} } end,
	[7] = function(towards, away) return {name = "up-back", input = { "P2 Up", away} } end,
	[8] = function(towards, away) return {name = "up", input = {"P2 Up"}} end,
	[9] = function(towards, away) return {name = "up-forward", input = {"P2 Up", towards} } end,
}

local function get_dummy_neutral()
	local dummy_neutral_config = globals.config.options.dummy_neutral
	local p2_towards           = globals.state.dummy.p2_toward_btn
	local p2_away              = globals.state.dummy.p2_away_btn

	local make_state = DUMMY_NEUTRAL_STATES[dummy_neutral_config]
	return make_state and make_state(p2_towards, p2_away)
end


local function set_dummy_action(keys)
	local dummy_state = get_dummy_neutral()
	local inputs = dummy_state['input']

	for _, input in pairs(inputs) do
		keys[input] = true
	end
	return keys
end

local dummyNeutralModule = {
	["registerBefore"] = function(cur_keys)
		if PlayerRoles.player_num() == 1 then
			local keys = set_dummy_action(cur_keys)
			return keys
		else
			return {}
		end
    end
}

return dummyNeutralModule