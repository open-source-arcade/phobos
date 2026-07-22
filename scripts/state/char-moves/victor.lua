-- PL1 (VI) FF8506
-- 00 = Gyro Crush
-- 02 = Giga Burn
-- 04 = Giga Hammer - !!Night Warriors!!
-- 06 = Giga Buster - !!Night Warriors!!
-- 08 = Pursuit
-- 0A = Mega Shock
-- 0C = Minimum Step
-- 0E = 360
-- 10 = Thunder Break
-- 12 = Mega Forehead
-- 14 = Mega Stake
-- 16 = Taunt
-- 18 = 720
-- 1A = 720-Taunt
-- 1C = Crash
return {
    {value = 0x00, name = "Gyro Crush",                 conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "Giga Burn ",                 conditions = {}, isReversalMove = true  },
    {value = 0x04, name = "Giga Hammer ~~Easter Egg~~", conditions = {}, isReversalMove = true  },
    {value = 0x06, name = "Giga Buster ~~Easter Egg~~", conditions = {}, isReversalMove = true  },
    {value = 0x08, name = "Pursuit",                    conditions = {}, isReversalMove = false },
    {value = 0x0A, name = "Mega Shock",                 conditions = {}, isReversalMove = true  },
    {value = 0x0C, name = "Minimum Step",               conditions = {}, isReversalMove = true  },
    {value = 0x0E, name = "Mega Spike",                 conditions = {}, isReversalMove = true  },
    {value = 0x10, name = "Thunder Break",              conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x12, name = "Mega Forehead",              conditions = {}, isReversalMove = true  },
    {value = 0x14, name = "Mega Stake",                 conditions = {}, isReversalMove = true  },
    {value = 0x16, name = "Taunt",                      conditions = {}, isReversalMove = true  },
    {value = 0x18, name = "Gerdenheim 3",               conditions = {}, isReversalMove = true  , isEX = true},
}
