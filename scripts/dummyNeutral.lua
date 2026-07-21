local MemoryMap = require './scripts/memory-map'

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

local jump_started_on_frame = nil
local function is_jumping()
	local p2_jump_addr   = MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)
	local p2_landed_addr = MemoryMap.addr(2, MemoryMap.Player.LANDED_STATE)
	local p2_hurt_addr   = MemoryMap.addr(2, MemoryMap.Player.BLOCKING_OR_HIT_FLAG)
	local p2_hurt_value  = memory.readbyte(p2_hurt_addr) == 0x02

	if p2_hurt_value == true then
		jump_started_on_frame = nil
		return
	end

	local p2_jump_value = memory.readbyte(p2_jump_addr) == 0x06
	local p2_landed_value = memory.readbyte(p2_landed_addr) == 0x04

	if p2_landed_value == true then
		jump_started_on_frame = nil
	end

	if p2_jump_value == true then
		if jump_started_on_frame == nil then
			jump_started_on_frame = emu.framecount()
		end
	end 

	return p2_jump_value	
end

local dummyNeutralModule = {
	["registerBefore"] = function(cur_keys)
		if globals.ui.controlling_p1 == true then
			local attacking =  memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_ATTACKING)) == 0x01
			local keys = set_dummy_action(cur_keys)
			return keys
		else
			return {}
		end
		-- jumping_state = is_jumping()

		-- if jumping_state == true and jump_started_on_frame ~= nil and curFrameCount - jump_started_on_frame > 0 then
		--     keys = joypad.get()
		--     away = globals.state.dummy.away_btn
		--     keys[away] = true
		--     joypad.set(keys)
		-- end
    end
}

return dummyNeutralModule