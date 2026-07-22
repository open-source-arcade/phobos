-- 00 = Delta-A
-- 02 = SxP
-- 04 = OM
-- 06 = C>R
-- 08 = Pursuit
-- 0A = QJ
-- 0C = +B
-- 10 = Taunt
-- 12 = R.M.
-- 14 = Not allocated - Can crash
return {
    {value = 0x00, name = "Delta-A",    conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "SxP",        conditions = {}, isReversalMove = true  },
    {value = 0x04, name = "OM",         conditions = {}, isReversalMove = true  },
    {value = 0x06, name = "C>R",        conditions = {}, isReversalMove = true  },
    {value = 0x08, name = "Pursuit",    conditions = {}, isReversalMove = false },
    {value = 0x0A, name = "QJ",         conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x0C, name = "+B",         conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x10, name = "Taunt",      conditions = {}, isReversalMove = true  },
    {value = 0x12, name = "R.M.",       conditions = {}, isReversalMove = true  },
    -- {value = 0x14, name = "Pursuit", conditions = {}, isReversalMove = false},
}
