local MemoryMap = require './scripts/state/memory-map'
local PlayerRoles = require './scripts/state/player-roles'

-- The values to write
local roll_toward_value  = 0x01
local roll_away_value    = 0xFF

-- luacheck: ignore roll_none
-- These are the values for the roll options in the cheat
local roll_toward_option         = 0x2
local roll_away_option           = 0x3
local roll_random_option         = 0x4
local roll_random_toward_or_away = 0x5
local roll_none                  = 0x1

local function getRandomIntBetween( lower, upper )
    return math.random(lower, upper)
end

local function getDirection()
    -- This is direction set by the user in cheats
    local direction = globals.config.options.roll_direction
    -- Handle random rolls
    if direction == roll_random_option then
        local flag = getRandomIntBetween(0,2)
        if flag == 1 then
            return roll_toward_value
        elseif flag == 2 then
            return roll_away_value
        else
            return 0x0
        end
    end
    if direction == roll_random_toward_or_away then
        local flag = getRandomIntBetween(1,2)
        if flag == 1 then
            return roll_toward_value
        else
            return roll_away_value
        end
    end
    if direction == roll_toward_option then
        return roll_toward_value
    end
    
    if direction == roll_away_option then
        return roll_away_value
    end

    return 0x0

end

local function rollToDirection( direction )
    if globals.state.dummy.enable_roll == true then
        -- Resolved fresh every call, not cached at module load -- the
        -- dummy side can change at runtime (the "P1 Coin" hotkey), and a
        -- load-time-cached address would silently keep targeting whichever
        -- side was the dummy when this file was required.
        memory.writebyte(MemoryMap.addr(PlayerRoles.dummy_num(), MemoryMap.Player.ROLL_DIRECTION), direction)
    end
end

local rollingModule = {
    ["roll"] = function()
        -- Sets ram address to roll in the direction specified in cheat
        rollToDirection(getDirection())
    end
}
return rollingModule