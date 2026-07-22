-- PL1 (MO) FF8506
-- 00 = Finishing Shower
-- 02 = Shadow Blade
-- 04 = Soul Fist
-- 06 = Air Soul Fist
-- 08 = Darkness Illusion
-- 0A = Cryptic Needle
-- 0C = Valkyrie Turn
-- 0E = Vector Drain
-- 10 = Pursuit
-- 12 = Taunt
-- 14 = Incomplete Animation - Invincible
return {
    {value = 0x00, name = "Finishing Shower",   conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x02, name = "Shadow Blade",       conditions = {}, isReversalMove = true  },
    {value = 0x04, name = "Soul Fist",          conditions = {}, isReversalMove = true  },
    {value = 0x06, name = "Air Soul Fist",      conditions = {}, isReversalMove = false },
    {value = 0x08, name = "Darkness Illusion",  conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x0A, name = "Cryptic Needle",     conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x0C, name = "Valkyrie Turn",      conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x0E, name = "Vector Drain",       conditions = {}, isReversalMove = true  },
    {value = 0x10, name = "Pursuit",            conditions = {}, isReversalMove = false },
    {value = 0x12, name = "Taunt",              conditions = {}, isReversalMove = true },
    -- {value = 0x14, name = "Incomplete Animation - Invincible"},
}
