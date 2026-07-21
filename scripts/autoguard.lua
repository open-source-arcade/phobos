local MemoryMap = require './scripts/memory-map'
local StateEvents = require './scripts/state-events'

-- Values to write into memory
local auto_guard_addr_1 = MemoryMap.System.AUTOGUARD_TOGGLE_1
local auto_guard_addr_2 = MemoryMap.System.AUTOGUARD_TOGGLE_2
local first_frame = nil

local function get_block_chance()
    local block_freq_value = globals.config.options.p2_block_chance
    local function maybe(x) 
        if 100 * math.random() < x then 
            return true
        else 
            return false
        end  
    end    

    local should_block = false

    if block_freq_value == 0x2 then
        should_block = maybe(35)
    elseif block_freq_value == 0x3 then
        should_block = maybe(50)
    elseif block_freq_value == 0x4 then
        should_block = maybe(65)
    elseif block_freq_value == 0x5 then
        should_block = true
    elseif block_freq_value == 0x1 then
        should_block = false
    end

    return should_block    
end

local block_started_frame = nil
local is_blocking = false
local current_block_chance = nil

-- block_started_frame/is_blocking only ever become non-default while the
-- attacker's attack_flag is true (both are set inside the `attack_flag
-- and close_enough` branch below), so resetting them once on the
-- attacker's falling edge is behaviorally identical to the original
-- code's "reset every frame attack_flag is false" -- just without
-- re-running the reset on every single one of those frames. Two
-- subscriptions (not one dynamic lookup) because the attacker can be
-- either player depending on globals.ui.controlling_p1, and that can
-- change at runtime; each callback re-checks which one it currently is,
-- same pattern as the controlling_p1 fixes elsewhere in this file.
local function resetBlockingState()
	block_started_frame = nil
	is_blocking = false
end

local function registerStart()
	StateEvents.deltas["p1_is_attacking"]:subscribe(function(delta)
		if globals.ui.controlling_p1 and delta.previous == true and delta.current == false then
			resetBlockingState()
		end
	end)

	StateEvents.deltas["p2_is_attacking"]:subscribe(function(delta)
		if not globals.ui.controlling_p1 and delta.previous == true and delta.current == false then
			resetBlockingState()
		end
	end)
end

local function dummy_guard(cur_keys,player_objects)
    local block_chance = get_block_chance()

    -- Whoever isn't human-controlled is the dummy being attacked
    -- (defender); the human is the attacker. Toggled at runtime via
    -- globals.ui.controlling_p1 -- same convention guardCancel.lua uses.
    -- Previously this whole function assumed P1 was always the attacker
    -- and P2 always the dummy; fixed so switching control actually
    -- retargets it.
    local defender_num = globals.ui.controlling_p1 and 2 or 1
    local attacker_num = globals.ui.controlling_p1 and 1 or 2
    local defender_prefix = "p"..defender_num
    local attacker_prefix = "p"..attacker_num
    local defender_key_prefix = "P"..defender_num

    -- Standing or crouching normal-attack indicator. 2 = crouch
    local attacker_is_crouch_attack = memory.readbyte(MemoryMap.addr(attacker_num, MemoryMap.Player.CROUCH_ATTACK_INDICATOR)) == 2
    if globals.state.dummy[attacker_prefix.."_status_2"] == "Jump" then
        attacker_is_crouch_attack = false
    end
    -- print("is crouch?", attacker_is_crouch_attack)
    local p1_x_pos = memory.readword(MemoryMap.addr(1, MemoryMap.Player.X_POS))
	local p2_x_pos = memory.readword(MemoryMap.addr(2, MemoryMap.Player.X_POS))
    local p1_proj  = memory.readword(MemoryMap.addr(1, MemoryMap.Player.PROJECTILE_ACTIVE))
    local p2_proj  = memory.readword(MemoryMap.addr(2, MemoryMap.Player.PROJECTILE_ACTIVE))
    local attacker_supers_that_activate_proxy_block_check =  memory.readbyte(MemoryMap.addr(attacker_num, MemoryMap.Player.PROXY_BLOCK_TRIGGER)) ~= 0x00
    local attacker_initiating_proj = memory.readbyte(MemoryMap.addr(attacker_num, MemoryMap.Player.PROJECTILE_INITIATING)) ~= 0
    local close_enough      = math.abs(p1_x_pos - p2_x_pos) < 0x100
    -- local should_block      = false

    local attack_flag, away_btn, proj
    if globals.ui.controlling_p1 then
        attack_flag = globals.state.dummy.p1_attack_flag
        away_btn    = globals.state.dummy.p2_away_btn
        proj        = p1_proj
     else
        attack_flag = globals.state.dummy.p2_attack_flag
        away_btn    = globals.state.dummy.p1_away_btn
        proj        = p2_proj
     end

    if proj ~= 0 or attacker_initiating_proj or attacker_supers_that_activate_proxy_block_check then
        cur_keys[ away_btn ] = true
		return cur_keys
    end
    if globals.state.dummy[defender_prefix.."_status_1"] == "Hurt or Block" then
        is_blocking = false
    end

    if attack_flag and current_block_chance == nil then
        current_block_chance = get_block_chance()
    end
    if player_objects[defender_num].guard_ended then
        current_block_chance = nil
        return cur_keys
    end
    if current_block_chance == false then
        return cur_keys
    end


    if current_block_chance == true and attack_flag and close_enough then
        if not is_blocking then
            block_started_frame = emu.framecount()
            cur_keys[ away_btn ] = true
            if attacker_is_crouch_attack and globals.config.options.guard == 0x04 then
                cur_keys[defender_key_prefix.." Down"] = true
            end
            is_blocking = true
            return cur_keys
        elseif block_started_frame and emu.framecount() == block_started_frame + 1 then
            if attacker_is_crouch_attack and globals.config.options.guard == 0x04 then
                cur_keys[ away_btn ] = true
                cur_keys[defender_key_prefix.." Down"] = true
            end
        end
    end
    return {}
end

local autoguardModule = {
    ["registerStart"] = registerStart,
    ["registerBefore"] = function(cur_keys, player_objects)
        if globals.config.options.guard == 0x3 then
            memory.writebyte(auto_guard_addr_1, 0x1)
            memory.writebyte(auto_guard_addr_2, 0x1)
        else
            memory.writebyte(auto_guard_addr_1, 0x0)
            memory.writebyte(auto_guard_addr_2, 0x0)
        end
        if globals.config.options.guard == 2 or globals.config.options.guard == 4 then
            return dummy_guard(cur_keys, player_objects)
        else
            return {}
        end
    end
}
return autoguardModule