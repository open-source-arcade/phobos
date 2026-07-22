-- 00 = High Missile
-- 02 = Low Missile
-- 04 = Molotov Cocktail
-- 06 = Basket
-- 08 = Apple 4 You
-- 0A = Pursuit
-- 0C = Vert Missile
-- 0E = Beautiful Memory
-- 10 = Sentimental Typhoon
-- 12 = Guard Cancel
-- 14 = Huntsman
-- 16 = Tell Me Why
-- 18 = Taunt
-- 1A = Not Allocated - No crash
-- 1C = Crash
return {
    {value = 0x00, name = "High Missile",           conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "Low Missile",            conditions = {}, isReversalMove = true  },
    {value = 0x04, name = "Molotov Cocktail",       conditions = {}, isReversalMove = true  },
    {value = 0x06, name = "Basket",                 conditions = {}, isReversalMove = true  },
    {value = 0x08, name = "Apple 4 You",            conditions = {}, isReversalMove = true  , isEX = true  },
    {value = 0x0A, name = "Pursuit",                conditions = {}, isReversalMove = false },
    {value = 0x0C, name = "Vert Missile",           conditions = {}, isReversalMove = true  },
    {value = 0x0E, name = "Beautiful Memory",       conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x10, name = "Sentimental Typhoon",    conditions = {}, isReversalMove = true  },
    {value = 0x12, name = "Guard Cancel",           conditions = {}, isReversalMove = true  },
    {value = 0x14, name = "Cool Hunting",           conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x16, name = "Tell Me Why",            conditions = {}, isReversalMove = true  },
    {value = 0x18, name = "Taunt",            conditions = {}, isReversalMove = true  },
}
