local MemoryMap = require './scripts/state/memory-map'

-- luacheck: ignore Y_FLIP_OFFSET COIN_MODE_OFFSET ENABLE_CONTINUES_OFFSET ENABLE_DEMO_SOUND_OFFSET SOUND_STEREO_MONO_OFFSET DIFFICULTY_OFFSET DAMAGE_LEVEL_OFFSET TIMER_SPEED_OFFSET BATS_PER_GAME_OFFSET EVENT_MODE_OFFSET AUTO_GUARD_SELECT_OFFSET
-- this module contains and exposes functionality that is in the test menu
-- to the in-game training mode menu
--
-- Only GAME_SPEED_MENU_OFFSET/FRAMESKIP_OFFSET are wired up so far (the one
-- shipped feature, game speed); the other offsets below are the rest of the
-- reverse-engineered test-menu memory map, kept for the TODO below.
local TEST_MENU_BASE_ADDR      = MemoryMap.SYSTEM_BASE
local Y_FLIP_OFFSET            = 0x96
local COIN_MODE_OFFSET         = 0x97
local ENABLE_CONTINUES_OFFSET  = 0x98
local ENABLE_DEMO_SOUND_OFFSET = 0x99
local SOUND_STEREO_MONO_OFFSET = 0x9A
local DIFFICULTY_OFFSET        = 0xA0
local DAMAGE_LEVEL_OFFSET      = 0xA1
local TIMER_SPEED_OFFSET       = 0xA2
local GAME_SPEED_MENU_OFFSET   = 0xA3
local FRAMESKIP_OFFSET         = 0x116
local BATS_PER_GAME_OFFSET     = 0xA4
local EVENT_MODE_OFFSET        = 0xA5
local AUTO_GUARD_SELECT_OFFSET = 0xBB

local current_speed = nil

local function get_frameskip_value(game_speed)
	if     game_speed == 3 then return 0x08
	elseif game_speed == 2 then return 0x07
	elseif game_speed == 1 then return 0x06
	else                        return 0x00
	end
end

-- TODO: find and hook function that updates test menu config, then overwrite
-- what's in the globals.config.options with what is selected? if possible, so that
-- making a new selection in the actual game test menu isn't overridden by this
-- functionality literally all the time
local function set_game_speed(game_speed)
	local frameskip_addr = TEST_MENU_BASE_ADDR + FRAMESKIP_OFFSET
	local game_speed_menu_addr = TEST_MENU_BASE_ADDR + GAME_SPEED_MENU_OFFSET
	memory.writebyte(frameskip_addr, get_frameskip_value(game_speed))
	memory.writebyte(game_speed_menu_addr, game_speed)
	current_speed = game_speed
end

local vsavTestMenuModule = {
	["registerBefore"] = function(game_speed)
		if current_speed ~= game_speed then
			set_game_speed(game_speed)
		end
	end
}
return vsavTestMenuModule
