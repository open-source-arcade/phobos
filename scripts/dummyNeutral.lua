local function get_dummy_neutral()

	local dummy_neutral_config = globals.config.options.dummy_neutral
	local p2_towards           = globals.state.dummy.p2_toward_btn
	local p2_away              = globals.state.dummy.p2_away_btn
	local state

	if dummy_neutral_config == 1  then
		state = {name = "stand", input = {} }
	elseif dummy_neutral_config == 2 then
		state = {name = "down-back", input = {"P2 Down", p2_away} }
	elseif dummy_neutral_config == 3 then
		state = {name = "down", input = {"P2 Down"} }
	elseif dummy_neutral_config == 4 then
		state = {name = "down-forward", input = {"P2 Down", p2_towards} }
	elseif dummy_neutral_config == 5 then
		state = {name = "back", input = { p2_away} }
	elseif dummy_neutral_config == 6 then
		state = {name = "forward", input = { p2_towards} }
	elseif dummy_neutral_config == 7 then
		state = {name = "up-back", input = { "P2 Up", p2_away} }
	elseif dummy_neutral_config == 8 then
		state = {name = "up", input = {"P2 Up"}}
	elseif dummy_neutral_config == 9 then
		state = {name = "up-forward", input = {"P2 Up", p2_towards} }
	end
	
	return state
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
		if globals.ui.controlling_p1 == true then
			local keys = set_dummy_action(cur_keys)
			return keys
		else
			return {}
		end
    end
}

return dummyNeutralModule