-- PL1 (AU) 0xFF8506
-- 00 = Sonic Wave
-- 02 = Gas
-- 04 = Aqua Spread
-- 06 = Incomplete - Crash
-- 08 = Sea Rage
-- 0A = Water Jail
-- 0C = Direct Scissors
-- 0E = Gem's Anger
-- 10 = Crystal Lancer
-- 12 = Trick Fish
-- 14 = Pursuit
-- 16 = Incomplete - Backdash startup ?
-- 18 = Taunt
return {
    {value = 0x00, name = "Sonic Wave",     conditions = {}, isReversalMove = true },
    {value = 0x02, name = "Gas",            conditions = {}, isReversalMove = true },
    {value = 0x04, name = "Aqua Spread",    conditions = {}, isReversalMove = true  , isEX = true },
    -- {value = 0x06, name = "Incomplete - Crash", conditions = {}, isReversalMove = false },
    {value = 0x08, name = "Sea Rage",       conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x0A, name = "Water Jail",     conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x0C, name = "Direct Scissors",conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x0E, name = "Gem's Anger",    conditions = {}, isReversalMove = true },
    {value = 0x10, name = "Crystal Lancer", conditions = {}, isReversalMove = true },
    {value = 0x12, name = "Trick Fish",     conditions = {}, isReversalMove = true },
    {value = 0x14, name = "Pursuit",        conditions = {}, isReversalMove = true },
    -- {value = 0x16, name = "Incomplete", conditions = {}, isReversalMove = false},
    {value = 0x18, name = "Taunt",          conditions = {}, isReversalMove = true },
}
