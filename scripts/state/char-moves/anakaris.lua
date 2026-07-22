-- 00 = Coffin
-- 02 = Spell of Turn - IN
-- 04 = Spell of Turn - OUT
-- 06 = Curse
-- 08 = Cobra Blow
-- 0A = Hands
-- 0C = Float
-- 0E = Pit to Underworld
-- 10 = P.Magic
-- 1E = P.Magic
-- 12 = Pursuit
-- 14 = P.Decoration
-- 16 = Pit of Blame
-- 18 = Guard Cancel
-- 1A = Taunt
-- 1C = P.Salvation
return {
    {value = 0x00, name = "Coffin",             conditions = {}, isReversalMove = true },
    {value = 0x02, name = "Spell of Turn - IN", conditions = {}, isReversalMove = true },
    {value = 0x04, name = "Spell of Turn - OUT",conditions = {}, isReversalMove = true },
    {value = 0x06, name = "Curse",              conditions = {}, isReversalMove = true },
    {value = 0x08, name = "Cobra Blow",         conditions = {}, isReversalMove = true },
    {value = 0x0A, name = "Hands",              conditions = {}, isReversalMove = true },
    {value = 0x0C, name = "Float",              conditions = {}, isReversalMove = true },
    {value = 0x0E, name = "Pit to Underworld",  conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x10, name = "Pharoah Magic",      conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x1E, name = "Pharoah Magic",      conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x12, name = "Pursuit",            conditions = {}, isReversalMove = false },
    {value = 0x14, name = "Pharoah Decoration", conditions = {}, isReversalMove = true  , isEX = true },
    {value = 0x16, name = "Pit of Blame",       conditions = {}, isReversalMove = true  },
    {value = 0x18, name = "Guard Cancel",       conditions = {}, isReversalMove = false },
    {value = 0x1C, name = "Pit of Blame",       conditions = {}, isReversalMove = true  },
    {value = 0x1A, name = "Taunt",              conditions = {}, isReversalMove = true  },
    {value = 0x1C, name = "P. Salvation",       conditions = {}, isReversalMove = true  },
}
