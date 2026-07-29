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
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Bulleta Conditions".
--
-- Nearly every Bulleta special shares the exact same step, "Air Check Then
-- a Reversal Check" -- distinct wording from every other character's plain
-- "Character is not in the air", and present even on moves clearly usable
-- from either state. Reads as a Bulleta-specific dispatcher preamble
-- (plausibly related to her air-normal-into-special option-select), not a
-- per-move ground/air eligibility gate -- so, unlike other characters,
-- self_airborne is NOT applied anywhere here even though the phrase
-- appears on nearly every move.
return {
    {value = 0x00, name = "High Missile",           conditions = {}, isReversalMove = true,
     notes = "0x2E02A." },
    {value = 0x02, name = "Low Missile",            conditions = {}, isReversalMove = true,
     notes = "0x2E044." },
    {value = 0x04, name = "Molotov Cocktail",       conditions = {}, isReversalMove = true,
     notes = "0x2E07C ('Molotov'). Gates on 'projectile on-screen' -- " ..
             "candidate, not built (no 'does not work' caveat documented " ..
             "for this one, unlike several other characters' equivalents)." },
    {value = 0x06, name = "Basket",                 conditions = {}, isReversalMove = true,
     notes = "0x2E0A4." },
    {value = 0x08, name = "Apple 4 You",            conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x2E0E8 ('Apple For You')." },
    {value = 0x0A, name = "Pursuit",                conditions = {}, isReversalMove = false },
    {value = 0x0C, name = "Vert Missile",           conditions = {}, isReversalMove = true,
     notes = "0x2E05E ('Vertical-Missile')." },
    {value = 0x0E, name = "Beautiful Memory",       conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x2E104 ('Beautiful Memory (Obaa-Chan)'). Gates on " ..
             "'projectile on-screen' -- candidate, not built." },
    {value = 0x10, name = "Sentimental Typhoon",    conditions = {}, isReversalMove = true,
     notes = "0x2E144. Also 'crouching or in hit-stun' (disjunction, not " ..
             "representable) and command-throw internals." },
    {value = 0x12, name = "Guard Cancel",           conditions = {}, isReversalMove = true,
     notes = "0x2E17C. Gates on 'player is in block-stun' -- same SELF-side " ..
             "blockstun gap noted in zabel.lua's Guard Cancel." },
    {value = 0x14, name = "Cool Hunting",           conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x2E128 ('Huntsman')." },
    {value = 0x16, name = "Tell Me Why",            conditions = {}, isReversalMove = true,
     notes = "0x2E0C0. Gates on 'player is holding towards' -- no " ..
             "held-direction predicate exists." },
    {value = 0x18, name = "Taunt",            conditions = {}, isReversalMove = true,
     notes = "0x2E1A6. Remaining-taunts check documented -- see " ..
             "demitri.lua's Taunt note. Also human-controlled / facing / " ..
             "crouching-direction bookkeeping, internal not eligibility." },
}
