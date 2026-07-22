-- PL1 (SA) 0xFF8506
-- 00 = Big Breath
-- 02 = Big Banana
-- 04 = Big Blow
-- 06 = Big Towers
-- 08 = Big Typhoon
-- 0A = Big Freezer
-- 0C = Big Swing
-- 0E = Big Sledge
-- 10 = Big Brunch
-- 12 = Big Eisbhan
-- 14 = Pursuit
-- 16 = Taunt
-- 18 = Incomplete - Can Crash
return {
    {value = 0x00, name = "Big Breath",     conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "Big Banana",     conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x04, name = "Big Blow",       conditions = {}, isReversalMove = true  },
    {value = 0x06, name = "Big Towers",     conditions = {}, isReversalMove = true  },
    {value = 0x08, name = "Big Typhoon",    conditions = {}, isReversalMove = true  },
    {value = 0x0A, name = "Big Freezer",    conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x0C, name = "Big Swing",      conditions = {}, isReversalMove = true  },
    {value = 0x0E, name = "Big Sledge",     conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x10, name = "Big Brunch",     conditions = {}, isReversalMove = true  },
    {value = 0x12, name = "Big Eisban",     conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x14, name = "Pursuit",        conditions = {}, isReversalMove = false },
    {value = 0x16, name = "Taunt",          conditions = {}, isReversalMove = true  },
    -- {value = 0x18, name = "Incomplete", conditions = {}, isReversalMove = false},
}
