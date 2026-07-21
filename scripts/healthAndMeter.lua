local MemoryMap = require './scripts/memory-map'
local S = require './scripts/strings'

local p2_last_hit_frame = 0
local p1_last_hit_frame = 0
local p1_last_hurt = false
local p2_last_hurt = false
local last_red = 0
local last_white = 0
local last_meter = 0
local healthAndMeter = {
    ["registerBefore"] = function()
        -- Meter
        -- p1_is_hurt/p2_is_hurt used to re-read
        -- MemoryMap.Player.BLOCKING_OR_HIT_FLAG directly via a bare-global
        -- hurt(addr) helper redefined every frame. dummyStateModule
        -- .registerBefore() (hooks/register-before.lua, called before
        -- this file) already reads the exact same address into
        -- globals.state.dummy.p1_is_blocking_or_hit/.p2_is_blocking_or_hit
        -- -- reused instead of a redundant second memory read.
        local p2_max_life = globals.config.options.p2_max_life
        local p2_is_hurt = globals.state.dummy.p2_is_blocking_or_hit
        local p1_is_hurt = globals.state.dummy.p1_is_blocking_or_hit
        local meter = memory.readword(MemoryMap.addr(2, MemoryMap.Player.METER))

        local p1_refill_timer = globals.config.options.p1_refill_timer
        local p2_refill_timer = globals.config.options.p2_refill_timer

        local p1_seconds_before_refill = 60 * p1_refill_timer
        local p2_seconds_before_refill = 60 * p2_refill_timer

        local p1_red_health = memory.readword(MemoryMap.addr(1, MemoryMap.Player.RED_LIFE))
        local p1_white_health = memory.readword(MemoryMap.addr(1, MemoryMap.Player.WHITE_LIFE))

        local p2_red_health = memory.readword(MemoryMap.addr(2, MemoryMap.Player.RED_LIFE))
        local p2_white_health = memory.readword(MemoryMap.addr(2, MemoryMap.Player.WHITE_LIFE))

        local p2_red_health_delta = p2_max_life - last_red
        local p2_white_health_delta = p2_max_life- last_white

        globals.state.dmg_calc.p2_red_life = p2_red_health_delta
        globals.state.dmg_calc.p2_white_life = p2_white_health_delta

        if p2_red_health_delta ~= p2_max_life and 
            p2_white_health_delta ~= p2_max_life and
            globals.state.dmg_calc.red_life ~= 0 and
            globals.state.dmg_calc.white_life ~= 0 and 
            globals.config.options.show_damage_calc == true
        then
            gui.text( 23, 87, S.health_and_meter.RED_DMG_PREFIX..globals.state.dmg_calc.p2_red_life)
            gui.text( 23, 95, S.health_and_meter.WHITE_DMG_PREFIX..globals.state.dmg_calc.p2_white_life)
            gui.text( 23, 103, S.health_and_meter.TOTAL_DMG_PREFIX..globals.state.dmg_calc.p2_red_life + globals.state.dmg_calc.p2_white_life)
        end
        
        if p2_is_hurt == true then
            p2_last_hurt = true
        elseif p2_last_hurt == true and p2_is_hurt == false then
            p2_last_hit_frame = emu.framecount()
            p2_last_hurt = false
            last_white = p2_white_health 
            last_red = p2_red_health
        end
        if p1_is_hurt == true then
            p1_last_hurt = true
        elseif p1_last_hurt == true and p1_is_hurt == false then
            p1_last_hit_frame = emu.framecount()
            p1_last_hurt = false
        end

        if p2_last_hit_frame ~= nil 
            and (p2_last_hit_frame + p2_seconds_before_refill) == emu.framecount() 
        then
            memory.writeword(MemoryMap.addr(2, MemoryMap.Player.WHITE_LIFE), globals.config.options.p2_max_life)
            memory.writeword(MemoryMap.addr(2, MemoryMap.Player.RED_LIFE), globals.config.options.p2_max_life)
        end

        if p1_last_hit_frame ~= nil 
            and (p1_last_hit_frame + p1_seconds_before_refill) == emu.framecount() 
        then
            memory.writeword(MemoryMap.addr(1, MemoryMap.Player.WHITE_LIFE), globals.config.options.p1_max_life)
            memory.writeword(MemoryMap.addr(1, MemoryMap.Player.RED_LIFE), globals.config.options.p1_max_life)
        end


        -- Dark Force
        if globals.config.options.p1_infinite_df then
            memory.writeword(MemoryMap.addr(1, MemoryMap.Player.INFINITE_DARK_FORCE), 0x60)
        elseif globals.config.options.p2_infinite_df then
            memory.writeword(MemoryMap.addr(2, MemoryMap.Player.INFINITE_DARK_FORCE), 0x60)
        end
    end
}
return healthAndMeter
