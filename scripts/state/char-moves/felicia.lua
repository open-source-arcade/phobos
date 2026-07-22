-- 00 = Taunt
-- 02 = 22+KK
-- 04 = Rolling Buckler
-- 06 = Delta Kick
-- 08 = Cat Spike
-- 0A = Hell Cat
-- 0C = Dancing Flash
-- 0E = Please Help Me
-- 10 = Head Ride
-- 12 = Toy Touch
-- 14 = Pursuit
-- 16 = Command Taunt
-- 18 = Delta Kick (Previously could have been Sand Scratch ???)
return {
    {value = 0x00, name = "Taunt",              conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "22+KK",              conditions = {}, isReversalMove = true  },
    {value = 0x04, name = "Rolling Buckler",    conditions = {}, isReversalMove = true  },
    {value = 0x06, name = "Delta Kick",         conditions = {}, isReversalMove = true  },
    {value = 0x08, name = "Cat Spike",          conditions = {}, isReversalMove = true  },
    {value = 0x0A, name = "Hell Cat",           conditions = {}, isReversalMove = true  },
    {value = 0x0C, name = "Dancing Flash",      conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x0E, name = "Please Help me",     conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x10, name = "Head Ride",          conditions = {}, isReversalMove = false },
    {value = 0x12, name = "Toy Touch",          conditions = {}, isReversalMove = false },
    {value = 0x14, name = "Pursuit",            conditions = {}, isReversalMove = false },
    {value = 0x16, name = "Command Taunt",      conditions = {}, isReversalMove = true  },
    -- {value = 0x18, name = "Delta Kick ?", conditions = {}, isReversalMove = false},
}
