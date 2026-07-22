-- PL1 (GA) FF8506
-- 00 = Climb Razor
-- 02 = Million Flicker
-- 04 = Dragon Cannon
-- 06 = Moment Slice
-- 08 = Horiz. Beast.C
-- 0A = Vert. Beast.C
-- 0C = 3- Beast.C
-- 0E = 8-Beast.C
-- 10 = 2-Beast.C
-- 12 = Pursuit
-- 14 = Wild Circular
-- 16 = Quick Move
-- 18 = Taunt
-- 1A = Unlisted - No Crash
-- 1C = Crash
--
-- Shared verbatim by both "Gallon" and "Dark Gallon" in charMoves.lua's
-- moves_lookup (Lua's require() caches this module, so both keys resolve
-- to the same table object -- fine since nothing anywhere mutates a
-- movelist table after creation, confirmed by grep across every consumer).
return {
    {value = 0x00, name = "Climb Razor",        conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "Million Flicker",    conditions = {}, isReversalMove = true  },
    {value = 0x04, name = "Dragon Cannon",      conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x06, name = "Moment Slice",       conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x08, name = "Horiz. Beast Cannon (qcf)",  conditions = {}, isReversalMove = true },
    {value = 0x0A, name = "Vert. Beast Cannon (dp)",    conditions = {}, isReversalMove = false },
    {value = 0x0C, name = "3-Beast Cannon",             conditions = {}, isReversalMove = false },
    {value = 0x0E, name = "8 Beast Cannon",     conditions = {}, isReversalMove = true  },
    {value = 0x10, name = "2 Beast Cannon",     conditions = {}, isReversalMove = false },
    {value = 0x12, name = "Pursuit",            conditions = {}, isReversalMove = false },
    {value = 0x14, name = "Wild Circular",      conditions = {}, isReversalMove = true  },
    {value = 0x16, name = "Quick Move",         conditions = {}, isReversalMove = true  },
    {value = 0x18, name = "Taunt",            conditions = {}, isReversalMove = true  },
}
