-- PL1 (DE) FF8506
-- 00 = Ground Chaos Flare
-- 02 = Air Chaos Flare
-- 04 = Demon Cradle
-- 06 = Dash DP
-- 08 = Negative Stolen
-- 0A = Pursuit
-- 0C = Bat Spin
-- 0E = Demon Billion
-- 10 = Midnight Bliss
-- 12 = Taunt
-- 14 = Midnight Pleasure
-- 16 = Crash
return {
    {value = 0x00, name = "Ground Chaos Flare", conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "Air Chaos Flare",    conditions = {}, isReversalMove = false },
    {value = 0x04, name = "Demon Cradle",       conditions = {}, isReversalMove = true  },
    {value = 0x06, name = "Dash DP",            conditions = {}, isReversalMove = true  },
    {value = 0x08, name = "Negative Stolen",    conditions = {}, isReversalMove = true  },
    {value = 0x0A, name = "Pursuit",            conditions = {}, isReversalMove = false },
    {value = 0x0C, name = "Bat Spin",           conditions = {}, isReversalMove = true  },
    {value = 0x0E, name = "Demon Billion",      conditions = {}, isReversalMove = true  , isEX = true  },
    {value = 0x10, name = "Midnight Bliss",     conditions = {}, isReversalMove = true  , isEX = true  },
    {value = 0x12, name = "Taunt",              conditions = {}, isReversalMove = true  },
    {value = 0x14, name = "Midnight Pleasure",  conditions = {}, isReversalMove = true  , isEX = true  },
}
