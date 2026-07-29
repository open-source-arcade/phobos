-- PL1 (GA) FF8506
-- 00 = Climb Razor
-- 02 = Million Flicker
-- 04 = Dragon Cannon
-- 06 = Moment Slice
-- 08 = Horiz. Beast.C
-- 0A = Vert. Beast.C
-- 0C = 3- Beast.C
-- 0E = 8-Beast.C
-- 10 = 2-Beast.C
-- 12 = Pursuit
-- 14 = Wild Circular
-- 16 = Quick Move
-- 18 = Taunt
-- 1A = Unlisted - No Crash
-- 1C = Crash
--
-- Shared verbatim by both "Gallon" and "Dark Gallon" in charMoves.lua's
-- moves_lookup (Lua's require() caches this module, so both keys resolve
-- to the same table object -- fine since nothing anywhere mutates a
-- movelist table after creation, confirmed by grep across every consumer).
-- `notes`/`conditions`: see char-moves/demitri.lua's header for what this
-- does and doesn't encode. Wiki source: vsav-knowledge's
-- Vampire_Savior_Reverse_Engineering.md, "Gallon Conditions".
--
-- The four numbered Beast Cannon variants (Vert./3-/8-/2-) are NOT matched
-- to the wiki's "Diagonal-Upwards"/"Diagonal-Downwards" descriptive names
-- below -- the mapping between VSAV's numpad-notation abbreviations and the
-- wiki's prose names isn't unambiguous, and guessing it wrong would attach
-- a real condition to the wrong move-id. Left untouched rather than guessed.
return {
    {value = 0x00, name = "Climb Razor",        conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x31DBC." },
    {value = 0x02, name = "Million Flicker",    conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x31DD6." },
    {value = 0x04, name = "Dragon Cannon",      conditions = {self_airborne = false}, isReversalMove = true, isEX = true,
     notes = "0x31DF2. Wiki also lists 'player has a projectile on-screen' " ..
             "but flags it explicitly: 'Check does not work! - Fail if " ..
             "0xFFF9BE = 0 (Defaults to 20)' -- i.e. the projectile-count " ..
             "guard is broken/bypassed in the shipped ROM, so no predicate " ..
             "was added for it; adding one would assert a gate that doesn't " ..
             "actually function." },
    {value = 0x06, name = "Moment Slice",       conditions = {self_airborne = false, min_meter_stocks = 1}, isReversalMove = true, isEX = true,
     notes = "0x31E98. Wiki: 'not in the air' + 'meter stock is not zero'." },
    {value = 0x08, name = "Horiz. Beast Cannon (qcf)",  conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x31E16." },
    {value = 0x0A, name = "Vert. Beast Cannon (dp)",    conditions = {}, isReversalMove = false },
    {value = 0x0C, name = "3-Beast Cannon",             conditions = {}, isReversalMove = false },
    {value = 0x0E, name = "8 Beast Cannon",     conditions = {}, isReversalMove = true  },
    {value = 0x10, name = "2 Beast Cannon",     conditions = {}, isReversalMove = false },
    {value = 0x12, name = "Pursuit",            conditions = {}, isReversalMove = false },
    {value = 0x14, name = "Wild Circular",      conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x31D84. Wiki also has 'crouching or in hit-stun' (a " ..
             "disjunction the conditions schema can't express) and 'command " ..
             "throw conditions' (internal, not eligibility)." },
    {value = 0x16, name = "Quick Move",         conditions = {}, isReversalMove = true,
     notes = "0x31EC2. Wiki gates on 'player is holding towards' -- no " ..
             "predicate exists for held-direction state; not built." },
    {value = 0x18, name = "Taunt",            conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x31EE6. Wiki also has 'check remaining-taunts value' -- " ..
             "Player.TAUNTS_REMAINING exists in memory-map.lua, a " ..
             "min_taunts_remaining predicate is buildable but not built yet." },
}
