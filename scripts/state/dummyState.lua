-- remember 100 most recent states
local Reactive = require './scripts/core/reactive'
local dummy_state_producer = Reactive.Stream.new(100)

local MemoryMap = require './scripts/state/memory-map'

-- "knocked down" is not a distinct flag -- it re-reads BLOCKING_OR_HIT_FLAG
-- under a different name (see memory-map.lua's KNOWN_ISSUES). p1's copy is
-- read via -0x400 below rather than P1_BASE directly, matching the source's
-- original form.
local dummy_knocked_down_addr = MemoryMap.addr(2, MemoryMap.Player.BLOCKING_OR_HIT_FLAG)
local p2_facing_addr          = MemoryMap.addr(2, MemoryMap.Player.FACING)
local p1_facing_addr          = MemoryMap.addr(1, MemoryMap.Player.FACING)
local p1_can_pursuit = false
local p2_can_pursuit = false
local p1_ground_special = false
local p2_ground_special = false

local GC_BUTTON_TYPES = {
    [0x2] = "LP",
    [0x3] = "LK",
    [0x4] = "MP+HP",
    [0x5] = "MK+HK",
}
local function get_gc_button()
    return GC_BUTTON_TYPES[globals.config.options.gc_button] or "none"
end

local function get_p2_facing()
	local p2_facing_val  = memory.readbyte(p2_facing_addr)

	if p2_facing_val == 1 then
		return "right"
	end
	if p2_facing_val == 0 then
		return "left"
	end
end

local function get_p1_facing()
	local p1_facing_val  = memory.readbyte(p1_facing_addr)

	if p1_facing_val == 1 then
		return "right"
	end
	if p1_facing_val == 0 then
		return "left"
	end
end

local function get_p1_towards()
	local facing = get_p1_facing()
	local p1_towards = nil

	if facing == "right" then
		p1_towards = "P1 Right"
	else
		p1_towards = "P1 Left"
	end
	return p1_towards
end

local function get_p1_away()
	local facing = get_p1_facing()
	local p1_away = nil
	if facing == "right" then
		p1_away = "P1 Left"
	else
		p1_away = "P1 Right"
	end
	return p1_away
end

local function get_p2_towards()
	local facing = get_p2_facing()
	local p2_towards = nil

	if facing == "right" then
		p2_towards = "P2 Right"
	else
		p2_towards = "P2 Left"
	end
	return p2_towards
end

local function get_p2_away()
	local facing = get_p2_facing()
	local p2_away = nil
	if facing == "right" then
		p2_away = "P2 Left"
	else
		p2_away = "P2 Right"
	end
	return p2_away
end

local function setShouldRoll()
    if globals.state.game_state.match_begun and memory.readbyte(dummy_knocked_down_addr) == 2 then
        return true
    else
        return false
    end
end

local GUARD_ACTION_NAMES = {
    [0x1] = "none",
    [0x2] = "gc",
    [0x3] = "pb",
    [0x4] = "Character Specific Reversal",
    [0x5] = "recording on reversal",
    [0x6] = "reversal",
    [0x7] = "Character Specific Counter",
    [0x8] = "counter",
    [0x9] = "recording on counter",
    [0xA] = "recording on pushblock",
}
local function get_guard_action()
    return GUARD_ACTION_NAMES[globals.config.options.guard_action]
end

local PB_TYPE_NAMES = {
    [0x1] = "none",
    [0x2] = "light",
    [0x3] = "medium",
    [0x4] = "heavy",
    [0x5] = "ascending",
    [0x6] = "descending",
    [0x7] = "random",
}
local function get_pb_type()
    return PB_TYPE_NAMES[globals.config.options.pb_type] or "none"
end

local function get_pb_type_rec()
    return PB_TYPE_NAMES[globals.config.options.pb_type_rec] or "none"
end

local COUNTER_ATTACK_BUTTON_NAMES = {
    [0x1] = "none",
    [0x2] = "LP",
    [0x3] = "LK",
    [0x4] = "MP",
    [0x5] = "MK",
    [0x6] = "HP",
    [0x7] = "HK",
    [0x8] = "MP+HP",
    [0x9] = "MK+HK",
    [0xA] = "LP+LK",
    [0xB] = "MP+MK",
    [0xC] = "MP+MK",
}
local function get_counter_attack_button()
    return COUNTER_ATTACK_BUTTON_NAMES[globals.config.options.counter_attack_button] or "none"
end

local COUNTER_ATTACK_STICK_NAMES = {
    [0x1] = "none",
    [0x2] = "up",
    [0x3] = "up-back",
    [0x4] = "down-back",
    [0x5] = "up-forward",
    [0x6] = "down-forward",
    [0x7] = "QCF",
    [0x8] = "QCB",
    [0x9] = "HCF",
    [0xA] = "HCB",
    [0xB] = "DPF",
    [0xC] = "DPB",
    [0xD] = "360",
    [0xE] = "720",
    [0xF] = "back dash",
    [0x10] = "back dash cancel",
    [0x11] = "forward dash",
    [0x12] = "forward dash cancel",
}
local function get_counter_attack_stick()
    return COUNTER_ATTACK_STICK_NAMES[globals.config.options.counter_attack_stick] or "none"
end

local RECORDING_SLOT_NAMES = {
    [0x1] = "last_recording.mis",
    [0x2] = "slot_1.mis",
    [0x3] = "slot_2.mis",
    [0x4] = "slot_3.mis",
    [0x5] = "slot_4.mis",
    [0x6] = "slot_5.mis",
}
local function get_recording_slot()
    return RECORDING_SLOT_NAMES[globals.config.options.recording_slot] or "none"
end

local p1_base_addr = MemoryMap.P1_BASE
local p2_base_addr = MemoryMap.P2_BASE

local STATUS_1_NAMES = {
    [0x00] = "Normal",
    [0x02] = "Hurt or Block",
    [0x04] = "Throw",
    [0x06] = "Be Thrown",
    [0x08] = "Win Pose",
    [0x0A] = "Time Up Lose",
    [0x0C] = "Trigger Opponent Win-pose",
    [0x0E] = "Intro",
    [0x10] = "Cursed",
    [0x12] = "Time Up Win",
}
local function parse_status_1(base_addr)
    return STATUS_1_NAMES[memory.readbyte(base_addr + MemoryMap.Player.BLOCKING_OR_HIT_FLAG)]
end

local STATUS_2_NAMES = {
    [0x00] = "Normal",
    [0x02] = "Stand/Crouch Transition",
    [0x04] = "Walk",
    [0x06] = "Jump",
    [0x08] = "Intro Animation",
    [0x0A] = "Ground Normal Attack",
    [0x0C] = "Proximity Block",
    [0x0E] = "Special Attack",
    [0x10] = "ES Attack",
    [0x12] = "EX Attack",
    [0x14] = "Dashing",
    [0x16] = "DarkForce Activate",
    [0x18] = "Dark Force w/ Flight Activate",
    [0x1A] = "Dark Force Deactivate",
    [0x1C] = "Dark Force w/ Sting Ray",
    [0x1E] = "Vic Dark Force Grab - Whiff",
    [0x20] = "Vic Dark Force Grab - Animation 1",
    [0x22] = "Vic Dark Force Grab - Animation 2",
    [0x24] = "Vic Dark Force Grab - Animation 3",
    [0x26] = "Vic Dark Force Grab - Animation 4",
    [0x28] = "Grapple Mash Startup - No Throw-Tech",
    [0x2A] = "Grapple Mash",
    [0x2C] = "Grapple Mash Recovery",
}
local function parse_status_2(base_addr)
    return STATUS_2_NAMES[memory.readbyte(base_addr + MemoryMap.Player.ACTION_SUB_STATE)]
end

local CHARACTER_NAMES = {
    [0x00] = "Bulleta",
    [0x01] = "Demitri",
    [0x02] = "Gallon",
    [0x03] = "Victor",
    [0x04] = "Zabel",
    [0x05] = "Morrigan",
    [0x06] = "Anakaris",
    [0x07] = "Felicia",
    [0x08] = "Bishamon",
    [0x09] = "Aulbath",
    [0x0A] = "Sasquatch",
    [0x0B] = "Random Select",
    [0x0C] = "Q-Bee",
    [0x0D] = "Lei-Lei",
    [0x0E] = "Lilith",
    [0x0F] = "Jedah",
    [0x12] = "Dark Gallon",
    [0x18] = "Oboro",
}
local function get_character(base_addr)
    return CHARACTER_NAMES[memory.readbyte(base_addr + MemoryMap.Player.CHAR_ID)]
end

local function get_pursuit_ok(player)
    local pursuit_ok = false
    if player == 1 then
        if p1_can_pursuit == true and p1_ground_special == true then
            pursuit_ok = true
        else 
            pursuit_ok = false
        end
    end
    if player == 2 then
        if p2_can_pursuit == true and p2_ground_special == true then
            pursuit_ok = true
        else 
            pursuit_ok = false
        end
    end
    return pursuit_ok
end
local function get_p1_char_specific_reversal()
    local current = globals.config.options.p1_reversal_list
    if globals.stats.p1_current_move_list then
        local move_name = globals.stats.p1_current_move_list[current] 
        local move_object
        for k, v in pairs( globals.state.char_moves.P1.reversals) do
            if v["name"] == move_name then
                move_object = v
            end
        end
        return move_object
    end
end

local function get_p2_char_specific_reversal()
    local current = globals.config.options.p2_reversal_list
    if globals.stats.p2_current_move_list then
        local move_name = globals.stats.p2_current_move_list[current] 
        local move_object
        for k, v in pairs( globals.state.char_moves.P2.reversals) do
            if v["name"] == move_name then
                move_object = v
            end
        end
        return move_object
    end
end

local REVERSAL_STRENGTH_VALUES = {
    [1] = 0x00,
    [2] = 0x02,
    [3] = 0x04,
    [4] = 0x06,
}
local function get_p1_reversal_strength()
    return REVERSAL_STRENGTH_VALUES[globals.config.options.p1_reversal_strength]
end

local function get_p2_reversal_strength()
    return REVERSAL_STRENGTH_VALUES[globals.config.options.p2_reversal_strength]
end

local function set_min_pb_inputs()
  local fn = nil
  local min_inputs = globals.config.options.min_pb_inputs + 2
  if min_inputs > 3 then
    fn = function()
      if memory.getregister("m68000.d0") < min_inputs then
        memory.setregister("m68000.d0", 0x00000000)
      end
    end
  end
  memory.registerexec(0x2760E, fn)
end

local function set_lei_lei_stun_item()
    local current = globals.config.options.lei_lei_stun_item
    if globals and globals.modules.getCharacter(MemoryMap.P1_BASE) ~= "Lei-Lei" then 
        return
    end
    if current == true then
        memory.writebyte(MemoryMap.addr(1, MemoryMap.Player.GROUND_SPECIAL_FLAG), 0x08)
    end
end

local function get_anak_projectile()
    local current = globals.config.options.anak_projectile
    if globals and globals.modules.getCharacter(MemoryMap.P1_BASE) ~= "Anakaris" then 
        memory.writedword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0xFFFFFFFF0000)
        return
    end
    if current == 1 then
        memory.writedword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0xFFFFFFFF0000)
        return
    elseif current == 2 then
        -- "Bulleta St.Hk"
        memory.writebyte(MemoryMap.Unconfirmed.PROJECTILE_TRIGGER_FLAG, 0x06)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0x0000)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), 0xFF0A)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), 0x6000)
    elseif current == 3 then
        -- "Bulleta Missile"
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0x0200)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), 0xFF0A)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), 0x6000)
    elseif current == 4 then
        -- "Demitri Chaos Flare"
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0x0401)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), 0xFF0A)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), 0x6000)
    elseif current == 5 then
        -- "Morrigan Soul Fist"
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0x0B05)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), 0xFF0A)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), 0x0000)

    elseif current == 6 then
        -- "Morrigan Air Soul Fist"
        memory.writebyte(MemoryMap.Unconfirmed.PROJECTILE_TRIGGER_FLAG, 0x06)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0x0C05)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), 0xFF0A)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), 0x0000)
    elseif current == 7 then
        -- "Anakaris Curse"
        memory.writebyte(MemoryMap.Unconfirmed.PROJECTILE_TRIGGER_FLAG, 0x06)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0x1206)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), 0xFF0A)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), 0x4000)

    elseif current == 8 then
        -- "Aulbath Sonic Wave",
        memory.writebyte(MemoryMap.Unconfirmed.PROJECTILE_TRIGGER_FLAG, 0x06)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0x1E09)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), 0xFF0A)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), 0x6000)

    elseif current == 9 then
        -- "Lei-Lei Anki Oh"
        memory.writebyte(MemoryMap.Unconfirmed.PROJECTILE_TRIGGER_FLAG, 0x06)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0x2D0D)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), 0xFF0A)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), 0x0000)

    elseif current == 10 then
        -- "Lillith Soul Flash"
        memory.writebyte(MemoryMap.Unconfirmed.PROJECTILE_TRIGGER_FLAG, 0x06)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0x330E)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), 0xFF0A)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), 0x0000)

    elseif current == 11 then
        -- "Jedah Dio Sega"
        memory.writebyte(MemoryMap.Unconfirmed.PROJECTILE_TRIGGER_FLAG, 0x06)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), 0x380F)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), 0xFF0A)
        memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), 0x4000)
    end
end

local PUPPET_SHOW_VALUES = {
	[1] = 0x00,
	[2] = 0x0A,
	[3] = 0x13,
	[4] = 0x1D,
	[5] = 0x1E,
	[6] = 0x1F,
}
local function resolve_puppet_show_from_config(config_value)
	return PUPPET_SHOW_VALUES[config_value] or 0x00
end

local function set_lilith_gloomy_puppet_show()
	local is_lilith = globals.modules.getCharacter(MemoryMap.P1_BASE) == "Lilith"
	local selected_gps = globals.config.options.lilith_gps
	if not is_lilith or selected_gps == 0 then
		memory.registerexec(0x4F4F2, nil)
		return
	end
	memory.registerexec(0x4F4F2, function()
		memory.setregister("m68000.d1", resolve_puppet_show_from_config(selected_gps))
	end)
end

local function a6_contains_p1()
  return memory.getregister("m68000.a6") == p1_base_addr
end


local function set_pursuit_hooks()
  memory.registerexec(0x27ACC, function()
    if a6_contains_p1() and p1_can_pursuit then
      p1_can_pursuit = false
    elseif not a6_contains_p1() and p2_can_pursuit then
      p2_can_pursuit = false
    end
  end)
  memory.registerexec(0x27B14, function()
    if a6_contains_p1() then
      p1_can_pursuit = true
    else
      p2_can_pursuit = true
    end
  end)
end

local function set_ground_special()
    if memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.AIR_STATE)) ~= 0x00 -- P1 Air State
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.CHAIN_FLAG)) ~= 0x00 -- P1 Chain p1_attack_flag
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.DASH_ATTACK)) ~= 0x00 -- P1 Dash Attack
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_TECH_HIT)) ~= 0x00 -- P1 is Tech HIt
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.OTG_RESTRICTION)) ~= 0x00 -- P1 OTG Restriction
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.DARK_FORCE_ON_CRAB)) ~= 0x00 -- P1 Dark Force / On Crab
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT) ~= 0x00 -- Total Disarmament
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_LOSE) ~= 0x00 -- P1 Time Over Lose
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_WIN) ~= 0x00 -- P1 Time Over Win
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT_INTRO) ~= 0x00 -- P1 Intro Disarmament
    or memory.readword(MemoryMap.addr(1, MemoryMap.Player.ACTION_STATE)) == 0x0202 -- P1 is hit
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0xE -- P1 is Special
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x10 -- P1 is ES
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x12 -- P1 is EX
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x16 -- P1 Dark Force Startup
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x1A -- P1 Dark Force Recovery
    or memory.readword(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0606 -- P1 Air attack
    or memory.readword(MemoryMap.addr(1, MemoryMap.Player.THROW_STATE)) == 0x4 -- P1 is throw
    or memory.readword(MemoryMap.addr(1, MemoryMap.Player.THROW_STATE)) == 0x6 -- P1 get throw
    or memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0A and memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.CANCEL_TIMER)) == 0x00 -- P1 Normals & Special Cancels
    then p1_ground_special = false
    else p1_ground_special = true
    end   

    if memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.AIR_STATE)) ~= 0x00 -- P2 Air State
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.CHAIN_FLAG)) ~= 0x00 -- P2 Chain p1_attack_flag
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.DASH_ATTACK)) ~= 0x00 -- P2 Dash Attack
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_TECH_HIT)) ~= 0x00  -- P2 is Tech HIt
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.OTG_RESTRICTION)) ~= 0x00 -- P2 OTG Restriction
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.DARK_FORCE_ON_CRAB)) ~= 0x00 -- P2 Dark Force / On Crab
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT) ~= 0x00 -- Total Disarmament
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_LOSE) ~= 0x00 -- P2 Time Over Lose
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_WIN) ~= 0x00 -- P2 Time Over Win
    or memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT_INTRO) ~= 0x00 -- P2 Intro Disarmament
    or memory.readword(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x0202 -- P2 is hit
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0xE -- P2 is Special
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x10 -- P2 is ES
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x12 -- P2 is EX
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x16 -- P2 Dark Force Startup
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x1A -- P2 Dark Force Recovery
    or memory.readword(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0606 -- P2 Air attack
    or memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0A and memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.CANCEL_TIMER)) == 0x00 -- P2 Normals & Special Cancels
    then p2_ground_special = false
    else p2_ground_special = true
    end
end

local function get_distance_between_players()
    local pushes = globals.state.pushboxes
    if not pushes then
        return
    end
    if not pushes.p1 or not pushes.p2 then
        return
    end
    local distance = 0
    local on_left = 'p1'
    if pushes.p1.right > pushes.p2.right then
        on_left = 'p2'
    end

    if on_left == 'p1' then
        distance = pushes.p2.left - pushes.p1.right
    else
        distance = pushes.p1.left - pushes.p2.right
    end

    return distance
end

local config = {}
local function get_dummy_state()
    config = {
        distance_between_players = get_distance_between_players(),

        p1_char               = get_character(p1_base_addr),
        p1_status_1           = parse_status_1(p1_base_addr),
        p1_status_2           = parse_status_2(p1_base_addr),
        p1_block_stun_timer   = memory.readbyte(MemoryMap.PlayerAbsolute.P1_BLOCK_STUN_TIMER),
        p1_proxy_block        = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0C,
        p1_block_state        = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x00,
        p1_es_attack_flag     = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x12,
        p1_ex_attack_flag     = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x10,
        p1_dashing            = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x14,
        p1_attack_flag        = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_ATTACKING)) ~= 0x00,
        p1_reversal           = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.REVERSAL)),
        p1_facing             = get_p1_facing(),
        p1_away_btn           = get_p1_away(),
        p1_toward_btn         = get_p1_towards(),
        p1_is_dashing         = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_DASHING)) ~= 0,
        p1_is_attacking       = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_ATTACKING)) ~= 0,
        p1_in_air             = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.AIR_STATE)) ~= 0,
        p1_y                  = memory.readword(MemoryMap.addr(1, MemoryMap.Player.Y_POS)),
        p1_guarding           = memory.readbyte(MemoryMap.PlayerAbsolute.P1_GUARDING) ~= 0,
        p1_is_blocking_or_hit = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.BLOCKING_OR_HIT_FLAG)) == 2,
        p1_pushback_timer     = memory.readword(MemoryMap.addr(1, MemoryMap.Player.PUSHBACK_TIMER)),
        p1_is_crouching       = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_CROUCHING)) ~= 0,
        p1_tech_hit           = memory.readword(MemoryMap.addr(2, MemoryMap.Player.PUSH_BLOCK_PUSHBACK_TIMER)) ~= 0,
        p1_can_pursuit        = p1_can_pursuit,
        p1_pursuit_ok         = get_pursuit_ok(1),

        p1_chain              = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.CHAIN_FLAG)) ~= 0x00,
        p1_dash_Attack        = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.DASH_ATTACK)) ~= 0x00,
        p1_is_tech_hit        = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_TECH_HIT)) ~= 0,
        p1_otg_restriction    = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.OTG_RESTRICTION)) ~= 0,
        p1_DF_on_the_crab     = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.DARK_FORCE_ON_CRAB)) ~= 0,
        p1_disarmament        = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT) ~= 0,
        p1_time_over_lose     = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_LOSE) ~= 0,
        p1_time_over_win      = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_WIN) ~= 0,
        p1_disarmament_intro  = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT_INTRO) ~= 0,
        p1_is_hit             = memory.readdword(MemoryMap.addr(1, MemoryMap.Player.ACTION_STATE)) == 0x02020400,
        p1_not_actively_hurt  = memory.readword(MemoryMap.addr(1, MemoryMap.Player.ACTION_STATE)) == 0x0200,
        p1_is_special         = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0E,
        p1_is_es              = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x10,
        p1_is_ex              = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x12,
        p1_is_df_startup      = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x16,
        p1_is_df_recovery     = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x1A,
        p1_jump_attack        = memory.readword(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0606,
        p1_cancel_timer       = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.CANCEL_TIMER)) ~= 0,
        p1_ground_special     = p1_ground_special,

        p2_char               = get_character(p2_base_addr),
        p2_status_1           = parse_status_1(p2_base_addr),
        p2_status_2           = parse_status_2(p2_base_addr),
        p2_knocked_down       = memory.readbyte(dummy_knocked_down_addr), -- our knocked down is actually guard stun
        p2_facing             = get_p2_facing(),
        p2_away_btn           = get_p2_away(),
        p2_toward_btn         = get_p2_towards(),
        p2_is_dashing         = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_DASHING)),
        p2_in_air             = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.AIR_STATE)),
        p2_guarding           = memory.readbyte(MemoryMap.PlayerAbsolute.P2_GUARDING) ~= 0,
        p2_is_blocking_or_hit = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.BLOCKING_OR_HIT_FLAG)) == 2,
        p2_is_attacking       = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_ATTACKING)) ~= 0,
        p2_y                  = memory.readword(MemoryMap.addr(2, MemoryMap.Player.Y_POS)),
        p2_pushback_timer     = memory.readword(MemoryMap.addr(2, MemoryMap.Player.PUSHBACK_TIMER)),
        -- KNOWN_ISSUES #2 resolved: the stride-based address
        -- (P2_BLOCK_STUN_TIMER_ALT, == P1_BLOCK_STUN_TIMER + PLAYER_STRIDE)
        -- confirmed correct, not the bare literal P2_BLOCK_STUN_TIMER.
        -- This field was previously dead (zero consumers) using the wrong
        -- address; now live via state-events.lua for guardCancel.lua.
        p2_block_stun_timer   = memory.readbyte(MemoryMap.PlayerAbsolute.P2_BLOCK_STUN_TIMER_ALT),
        p2_proxy_block        = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0C,
        p2_block_state        = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x00,
        p2_attack_flag        = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_ATTACKING)) ~= 0x00,
        p2_reversal           = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.REVERSAL)),
        p2_reversal_frame     = memory.readdword(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x02020400,
        p2_is_crouching       = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_CROUCHING)),
        p2_can_pursuit        = p2_can_pursuit,
        p2_chain              = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.CHAIN_FLAG)) ~= 0,
        p2_dash_Attack        = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.DASH_ATTACK)) ~= 0,
        p2_is_tech_hit        = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.IS_TECH_HIT)) ~= 0,
        p2_otg_restriction    = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.OTG_RESTRICTION)) ~= 0,
        p2_DF_on_the_crab     = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.DARK_FORCE_ON_CRAB)) ~= 0,
        p2_disarmament        = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT) ~= 0,
        p2_time_over_lose     = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_LOSE) ~= 0,
        p2_time_over_win      = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.TIME_OVER_WIN) ~= 0,
        p2_disarmament_intro  = memory.readbyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.DISARMAMENT_INTRO) ~= 0,
        p2_is_hit             = memory.readdword(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x02020400,
        p2_not_actively_hurt  = memory.readword(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x0200,
        p2_is_special         = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x0E,
        p2_is_es              = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 10,
        p2_is_ex              = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 12,
        p2_is_df_startup      = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 16,
        p2_is_df_recovery     = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.ACTION_STATE)) == 0x1A,
        p2_jump_attack        = memory.readword(MemoryMap.addr(2, MemoryMap.Player.ACTION_SUB_STATE)) == 0x0606,
        p2_cancel_timer       = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.CANCEL_TIMER)) ~= 0,
        p2_ground_special     = p2_ground_special,
        p2_pursuit_ok         = get_pursuit_ok(2),

        enable_roll  = setShouldRoll(),
        guard_action = get_guard_action(),
        gc_button    = get_gc_button(),

        counter_attack_button = get_counter_attack_button(),
        counter_attack_stick  = get_counter_attack_stick(),

        recording_slot = get_recording_slot(), 

        pb_type        = get_pb_type(),
        pb_type_rec    = get_pb_type_rec(),
        p1_char_specific_reversal = get_p1_char_specific_reversal(),
        p1_reversal_strength      = get_p1_reversal_strength(),
        p2_char_specific_reversal = get_p2_char_specific_reversal(),
        p2_reversal_strength      = get_p2_reversal_strength(),

        refresh_dummy = get_dummy_state,

    }
    return config
end

local dummyStateModule = {
    ["registerBefore"] = function()
        get_anak_projectile()
        set_lei_lei_stun_item()
        set_lilith_gloomy_puppet_show()
        set_min_pb_inputs()
        set_pursuit_hooks()
        set_ground_special()
        return {
            get_dummy_state = get_dummy_state,
        }
    end,
    ["dummy_state_service_updater"] = function(cycle, frame, tick)
        local state = get_dummy_state()
        state["cycle"] = cycle
        state["frame"] = frame
        state["tick"] = tick
        dummy_state_producer(state)
    end,
    ["dummy_state_service"] = function()
      return dummy_state_producer
    end,
}

return dummyStateModule
