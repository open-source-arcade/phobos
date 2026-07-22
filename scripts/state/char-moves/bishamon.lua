-- 00 = Kienzan - Uppercut
-- 02 = Iai Giri High
-- 04 = Iai Giri Low
-- 06 = Air K.D.
-- 08 = K.D.
-- 0A = Command Throw
-- 0C = Oni Kubi
-- 0E = Bricks
-- 10 = Pursuit
-- 12 = OTG Slap-Chop
-- 14 = K.D. 4+P
-- 16 = K.D. Hayate
-- 18 = K.D. ES-Hayate
-- 1A = Taunt
-- 1C = Not allocated
return {
    {value = 0x00, name = "Kienzan",        conditions = {}, isReversalMove = true  },
    {value = 0x02, name = "Iai Giri High",  conditions = {}, isReversalMove = true  },
    {value = 0x04, name = "Iai Giri Low",   conditions = {}, isReversalMove = true  },
    {value = 0x06, name = "Air K.D.",       conditions = {}, isReversalMove = false },
    {value = 0x08, name = "K.D.",           conditions = {}, isReversalMove = true  },
    {value = 0x0A, name = "Command Throw",  conditions = {}, isReversalMove = true  },
    {value = 0x0C, name = "Oni Kubi",       conditions = {}, isReversalMove = true  },
    {value = 0x0E, name = "Bricks",         conditions = {}, isReversalMove = true  , isEX = true},
    {value = 0x10, name = "Pursuit",        conditions = {}, isReversalMove = false },
    {value = 0x12, name = "OTG Slap Chop",  conditions = {}, isReversalMove = false , isEX = true},
    {value = 0x14, name = "K.D. 4+P",       conditions = {}, isReversalMove = false },
    {value = 0x16, name = "K.D. Hayate",    conditions = {}, isReversalMove = false },
    {value = 0x18, name = "K.D. ES-Hayate?",conditions = {}, isReversalMove = false },
    {value = 0x1A, name = "Taunt",          conditions = {}, isReversalMove = true  },

}
