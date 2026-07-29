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
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Q.Bee Conditions". Note: Q-Bee's Float mechanic is documented separately
-- (deferred elsewhere in this project); nothing here encodes it.
return {
    {value = 0x00, name = "Delta-A",    conditions = {}, isReversalMove = true,
     notes = "0x49266. Only an ambiguous air-state check documented ('f(x) " ..
             "Check if character is in air-State'), no explicit ground-only " ..
             "or air-only marker -- left untouched." },
    {value = 0x02, name = "SxP",        conditions = {}, isReversalMove = true,
     notes = "0x49280 ('SxP Lightning Legs'). Same ambiguous air-state " ..
             "check as Delta-A. Comment: 'checks for ES, but ES version " ..
             "does not exist?'." },
    {value = 0x04, name = "OM",         conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x492AC ('O.M. Command Grab'). Also 'crouching or in " ..
             "hit-stun' (disjunction, not representable) and command-throw " ..
             "internals." },
    {value = 0x06, name = "C>R",        conditions = {}, isReversalMove = true,
     notes = "0x492EC. Same ambiguous air-state check as Delta-A." },
    {value = 0x08, name = "Pursuit",    conditions = {}, isReversalMove = false },
    {value = 0x0A, name = "QJ",         conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x49308 ('Q.J.'). Wiki: 'projectile on-screen', explicitly " ..
             "flagged BROKEN ('Fail if 0xFFF9BE = 0, defaults to 20') -- no " ..
             "predicate added. Comment: 'punch strength function makes no " ..
             "sense, no Return To Subroutine command'." },
    {value = 0x0C, name = "+B",         conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x49330. Same broken projectile-check pattern as Q.J." },
    {value = 0x10, name = "Taunt",      conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x49360. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note." },
    {value = 0x12, name = "R.M.",       conditions = {}, isReversalMove = true,
     notes = "0x49382 ('R.M. Guard Cancel'). Gates on 'player is in " ..
             "block-stun' -- same SELF-side blockstun gap noted in " ..
             "zabel.lua's Guard Cancel." },
    -- {value = 0x14, name = "Pursuit", conditions = {}, isReversalMove = false},
}
