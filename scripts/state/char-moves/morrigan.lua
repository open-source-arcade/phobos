-- PL1 (MO) FF8506
-- 00 = Finishing Shower
-- 02 = Shadow Blade
-- 04 = Soul Fist
-- 06 = Air Soul Fist
-- 08 = Darkness Illusion
-- 0A = Cryptic Needle
-- 0C = Valkyrie Turn
-- 0E = Vector Drain
-- 10 = Pursuit
-- 12 = Taunt
-- 14 = Incomplete Animation - Invincible
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Morrigan Conditions". Rule refined here and applied from now on: a wiki
-- entry with a "Branch" step is treated as internal dispatch/flow (skip --
-- both outcomes are legitimate, the branch just picks the path), while a
-- FLAT sequential condition list is treated as this move's real entry gate.
return {
    {value = 0x00, name = "Finishing Shower",   conditions = {self_airborne = false, min_meter_stocks = 1}, isReversalMove = true  , isEX = true,
     notes = "0x398B8. Wiki: 'projectiles on-screen' (candidate, not built), " ..
             "'meter stock is empty' (blocks the move, i.e. requires >=1 -- " ..
             "min_meter_stocks=1), 'is in an air-state' (blocks the move, " ..
             "i.e. requires ground -- self_airborne=false)." },
    {value = 0x02, name = "Shadow Blade",       conditions = {}, isReversalMove = true,
     notes = "0x398EE. Branch: block-stun guard-cancel path vs normal path " ..
             "(which needs ground state) -- not a flat gate, skipped." },
    {value = 0x04, name = "Soul Fist",          conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x39920. Flat list: 'Soul Fist on-screen' (candidate, not " ..
             "built) + 'not in the air'." },
    {value = 0x06, name = "Air Soul Fist",      conditions = {self_airborne = true}, isReversalMove = false,
     notes = "0x39944 ('Air-State Soul Fist' handler, separate move-id from " ..
             "ground Soul Fist). 'Character is in air-State' is this " ..
             "handler's own entry condition, not a dispatch branch -- " ..
             "opposite gate from ground Soul Fist. Also 'Soul Fist on-screen' " ..
             "(candidate, not built)." },
    {value = 0x08, name = "Darkness Illusion",  conditions = {min_meter_stocks = 1}, isReversalMove = true  , isEX = true,
     notes = "0x3997E. 'meter stock is empty' blocks the move -- requires >=1." },
    {value = 0x0A, name = "Cryptic Needle",     conditions = {self_airborne = false, min_meter_stocks = 1}, isReversalMove = true  , isEX = true,
     notes = "0x399A4. Same shape as Finishing Shower: empty-meter and " ..
             "airborne both block the move." },
    {value = 0x0C, name = "Valkyrie Turn",      conditions = {min_meter_stocks = 1}, isReversalMove = true  , isEX = true,
     notes = "0x399D2. 'meter stock is empty' blocks the move; 'Air-Enabled " ..
             "Special Checks' reads as internal allocation, not a ground/air " ..
             "gate (this is an EX move usable from either, per the name)." },
    {value = 0x0E, name = "Vector Drain",       conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x39A12 (wiki: 'EX-Move'). Also 'crouching or in hit-stun' " ..
             "(disjunction, not representable) and command-throw internals." },
    {value = 0x10, name = "Pursuit",            conditions = {}, isReversalMove = false },
    {value = 0x12, name = "Taunt",              conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x3984E. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note." },
    -- {value = 0x14, name = "Incomplete Animation - Invincible"},
}
