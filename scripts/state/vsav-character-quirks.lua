--[[
  Character-specific per-frame memory pokes, extracted from dummyState.lua
  (see scripts/ARCHITECTURE.md's dummyState.lua spec, extraction step 1).
  Each function is self-contained and already character-gated (early-returns
  if the active P1 character doesn't match), called unconditionally every
  frame -- moved verbatim, no behavior change. This is the clearest instance
  in this codebase of what ARCHITECTURE.md calls a per-driver "extension
  registration": a generic engine would have no reason to know these exist,
  they're purely VSAV-character-specific bolt-ons.
]]

local MemoryMap = require './scripts/state/memory-map'

local function set_lei_lei_stun_item()
    local current = globals.config.options.lei_lei_stun_item
    if globals and globals.modules.getCharacter(MemoryMap.P1_BASE) ~= "Lei-Lei" then
        return
    end
    if current == true then
        memory.writebyte(MemoryMap.addr(1, MemoryMap.Player.GROUND_SPECIAL_FLAG), 0x08)
    end
end

-- current -> {trigger_flag (nil if none), data1, data2, data3}. Names match
-- S.menu.choices.ANAK_PROJECTILE 1:1 (index 1 = "None", handled separately
-- below since it's a disable-and-return, not a data-triple write).
local ANAK_PROJECTILE_MOVES = {
  [2]  = {0x06, 0x0000, 0xFF0A, 0x6000}, -- "Bulleta St.Hk"
  [3]  = {nil,  0x0200, 0xFF0A, 0x6000}, -- "Bulleta Missile"
  [4]  = {nil,  0x0401, 0xFF0A, 0x6000}, -- "Demitri Chaos Flare"
  [5]  = {nil,  0x0B05, 0xFF0A, 0x0000}, -- "Morrigan Soul Fist"
  [6]  = {0x06, 0x0C05, 0xFF0A, 0x0000}, -- "Morrigan Air Soul Fist"
  [7]  = {0x06, 0x1206, 0xFF0A, 0x4000}, -- "Anakaris Curse"
  [8]  = {0x06, 0x1E09, 0xFF0A, 0x6000}, -- "Aulbath Sonic Wave"
  [9]  = {0x06, 0x2D0D, 0xFF0A, 0x0000}, -- "Lei-Lei Anki Oh"
  [10] = {0x06, 0x330E, 0xFF0A, 0x0000}, -- "Lillith Soul Flash"
  [11] = {0x06, 0x380F, 0xFF0A, 0x4000}, -- "Jedah Dio Sega"
}

local function apply_anak_projectile_move(trigger_flag, data1, data2, data3)
  if trigger_flag then
    memory.writebyte(MemoryMap.Unconfirmed.PROJECTILE_TRIGGER_FLAG, trigger_flag)
  end
  memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_1), data1)
  memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_2), data2)
  memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INJECTED_MOVE_DATA_3), data3)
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
    end
    local move = ANAK_PROJECTILE_MOVES[current]
    if move then
        apply_anak_projectile_move(move[1], move[2], move[3], move[4])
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
		memory.registerexec(MemoryMap.ExecHooks.LILITH_PUPPET_SHOW_SELECT, nil)
		return
	end
	memory.registerexec(MemoryMap.ExecHooks.LILITH_PUPPET_SHOW_SELECT, function()
		memory.setregister("m68000.d1", resolve_puppet_show_from_config(selected_gps))
	end)
end

return {
	set_lei_lei_stun_item = set_lei_lei_stun_item,
	get_anak_projectile = get_anak_projectile,
	set_lilith_gloomy_puppet_show = set_lilith_gloomy_puppet_show,
	-- exposed for tests only; not part of the per-frame call surface
	ANAK_PROJECTILE_MOVES = ANAK_PROJECTILE_MOVES,
	PUPPET_SHOW_VALUES = PUPPET_SHOW_VALUES,
	resolve_puppet_show_from_config = resolve_puppet_show_from_config,
}
