-- 00 = Shining Blade
-- 02 = Soul Flash
-- 04 = Air Soul Flash
-- 06 = Merry Twirl
-- 08 = Splendor Love
-- 0A = Super Jump
-- 0C = Mystic Arrow
-- 0E = Soul Flash (Lower) ?
-- 10 = Air Soul Flash (Lower) ?
-- 12 = Pursuit
-- 14 = Taunt
-- 16 = Puppet Show
-- 18 = LI
-- 1A = Not allocated - can crash
return {
    {value = 0x00, name = "Shining Blade",  conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "Soul Flash",     conditions = {}, isReversalMove = true  },
    {value = 0x04, name = "Air Soul Flash", conditions = {}, isReversalMove = false },
    {value = 0x06, name = "Merry Twirl",    conditions = {}, isReversalMove = true  },
    {value = 0x08, name = "Splendor Love",  conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x0A, name = "Super Jump",     conditions = {}, isReversalMove = true  },
    {value = 0x0C, name = "Mystic Arrow",   conditions = {}, isReversalMove = true  },
    -- {value = 0x0E, name = "Soul Flash (Lower?)", conditions = {}, isReversalMove = true },
    -- {value = 0x10, name = "Air Soul Flash (Lower?)", conditions = {}, isReversalMove = true },
    {value = 0x12, name = "Pursuit",        conditions = {}, isReversalMove = false },
    {value = 0x14, name = "Taunt",          conditions = {}, isReversalMove = true  },
    {value = 0x16, name = "Puppet Show",    conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x18, name = "LI",             conditions = {}, isReversalMove = true  , isEX = true},
}
