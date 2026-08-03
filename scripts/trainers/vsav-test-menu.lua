local MemoryMap = require 'scripts.state.memory-map'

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
end

local vsavTestMenuModule = {
	-- COMPARE AGAINST RAM, NOT AGAINST A LUA CACHE.
	--
	-- This kept the last value it wrote in a module-level `current_speed` and
	-- skipped the write whenever the config still matched it. A Lua variable
	-- cannot see the machine being moved in time: a savestate load restores
	-- 0xFF8116 from the state, the cache still says "already at the configured
	-- speed", and the write that would put it back never happens. RAM and the
	-- module then disagree, silently, with the module believing itself right.
	--
	-- That matters well beyond the menu. Frameskip decides how many logic ticks
	-- a frame computes, so a macro replayed after a savestate load can run at a
	-- speed nobody chose -- and macro playback advances per emulated FRAME, so
	-- a speed change is a timing change. It is the kind of desync that looks
	-- like an inconsistent game rather than like a bug here.
	--
	-- Reading the byte back is one memory read per frame against a hook that
	-- already runs every frame, and it cannot go stale by construction.
	["registerBefore"] = function(game_speed)
		local want = get_frameskip_value(game_speed)
		local frameskip_addr = TEST_MENU_BASE_ADDR + FRAMESKIP_OFFSET
		local menu_addr      = TEST_MENU_BASE_ADDR + GAME_SPEED_MENU_OFFSET
		if memory.readbyte(frameskip_addr) ~= want
		   or memory.readbyte(menu_addr) ~= game_speed then
			set_game_speed(game_speed)
		end
	end
}
return vsavTestMenuModule
