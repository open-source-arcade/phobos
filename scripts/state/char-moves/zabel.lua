-- 00 = Skull Sting
-- 02 = Air Death Hurricane
-- 04 = Death Voltage
-- 06 = Skull Punish
-- 08 = Evil Scream
-- 0A = Hell Dunk
-- 0C = Hell Gate
-- 0E = Pursuit
-- 10 = Guard Cancel
-- 12 = Taunt
-- 14 = Incomplete no animation
return {
    {value = 0x00, name = "Skull Sting",            conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "Air Death Hurricane",    conditions = {}, isReversalMove = false },
    {value = 0x04, name = "Death Voltage",          conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x06, name = "Skull Punish",           conditions = {}, isReversalMove = true  },
    {value = 0x08, name = "Evil Scream",            conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x0A, name = "Hell Dunk",              conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x0C, name = "Hell Gate",              conditions = {}, isReversalMove = true  },
    {value = 0x0E, name = "Pursuit",                conditions = {}, isReversalMove = false },
    {value = 0x10, name = "Guard Cancel",           conditions = {}, isReversalMove = true  },
    {value = 0x12, name = "Taunt",                  conditions = {}, isReversalMove = true  },
}
