-- 00 = Dio Sega
-- 02 = Air Dio Sega
-- 04 = Splecio - Guard Cancel
-- 06 = Finale Rosso
-- 08 = Prova di Servo
-- 0A = Ira Spinta
-- 0C = Nero fatica
-- 0E = Pursuit
-- 10 = San Bassale
-- 12 = Taunt
-- 14 = Unknown fly state - Weird
return {
    {value = 0x00, name = "Dio Sega",       conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "Air Dio Sega",   conditions = {}, isReversalMove = false },
    {value = 0x04, name = "Guard Cancel",   conditions = {}, isReversalMove = false },
    {value = 0x06, name = "Finale Rosso",   conditions = {}, isReversalMove = true  , isEX = true  },
    {value = 0x08, name = "Prova di servo", conditions = {}, isReversalMove = true  , isEX = true  },
    {value = 0x0A, name = "Ira Spinta",     conditions = {}, isReversalMove = true  },
    {value = 0x0C, name = "Nero Fatica",    conditions = {}, isReversalMove = true  },
    {value = 0x0E, name = "Pursuit",        conditions = {}, isReversalMove = false },
    {value = 0x10, name = "San Bassale",    conditions = {}, isReversalMove = true  },
    {value = 0x12, name = "Taunt",          conditions = {}, isReversalMove = true },
    -- {value = 0x14, name = "Unknown Fly State", conditions = {}, isReversalMove = true},
}
