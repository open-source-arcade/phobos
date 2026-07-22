local PlayerRoles = require './scripts/state/player-roles'

-- Each state's `input` depends on the dummy's CURRENT facing (towards/away
-- are runtime values, not literals) and which physical player is
-- currently the dummy (key_prefix, "P1"/"P2"), so this is a dispatch
-- table of small factory functions rather than a plain value table.
local DUMMY_NEUTRAL_STATES = {
	[1] = function(key_prefix, towards, away) return {name = "stand", input = {} } end,
	[2] = function(key_prefix, towards, away) return {name = "down-back", input = {key_prefix.." Down", away} } end,
	[3] = function(key_prefix, towards, away) return {name = "down", input = {key_prefix.." Down"} } end,
	[4] = function(key_prefix, towards, away) return {name = "down-forward", input = {key_prefix.." Down", towards} } end,
	[5] = function(key_prefix, towards, away) return {name = "back", input = { away} } end,
	[6] = function(key_prefix, towards, away) return {name = "forward", input = { towards} } end,
	[7] = function(key_prefix, towards, away) return {name = "up-back", input = { key_prefix.." Up", away} } end,
	[8] = function(key_prefix, towards, away) return {name = "up", input = {key_prefix.." Up"}} end,
	[9] = function(key_prefix, towards, away) return {name = "up-forward", input = {key_prefix.." Up", towards} } end,
}

local function get_dummy_neutral()
	local dummy_neutral_config = globals.config.options.dummy_neutral
	local dummy_num            = PlayerRoles.dummy_num()
	local dummy_prefix         = "p"..dummy_num
	local key_prefix           = "P"..dummy_num
	local towards              = globals.state.dummy[dummy_prefix.."_toward_btn"]
	local away                 = globals.state.dummy[dummy_prefix.."_away_btn"]

	local make_state = DUMMY_NEUTRAL_STATES[dummy_neutral_config]
	return make_state and make_state(key_prefix, towards, away)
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
		return set_dummy_action(cur_keys)
    end
}

return dummyNeutralModule
