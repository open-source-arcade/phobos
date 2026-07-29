-- PL1 (AU) 0xFF8506
-- 00 = Sonic Wave
-- 02 = Gas
-- 04 = Aqua Spread
-- 06 = Incomplete - Crash
-- 08 = Sea Rage
-- 0A = Water Jail
-- 0C = Direct Scissors
-- 0E = Gem's Anger
-- 10 = Crystal Lancer
-- 12 = Trick Fish
-- 14 = Pursuit
-- 16 = Incomplete - Backdash startup ?
-- 18 = Taunt
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Aulbath Conditions". Most moves gate on "Sting Ray" state, dash-state, or
-- an already-active projectile of the SAME kind -- none of which have an
-- existing predicate (PROJECTILE_ACTIVE is generic, not per-projectile-type).
return {
    {value = 0x00, name = "Sonic Wave",     conditions = { self_airborne = false, self_dashing = false, self_projectile_active = false }, isReversalMove = true,
     notes = "0x44C44. Also gates on 'Sonic Wave already on-screen' and " ..
             "'Aulbath is in a dash-state' -- neither representable yet." },
    {value = 0x02, name = "Gas",            conditions = { self_airborne = false, self_dashing = false }, isReversalMove = true,
     notes = "0x44C70 ('Poison Gas'). Also 'Poison Gas active on-screen', " ..
             "a 'Sea Rage restriction timer', and dash-state -- none " ..
             "representable yet." },
    {value = 0x04, name = "Aqua Spread",    conditions = { self_dashing = false }, isReversalMove = true  , isEX = true,
     notes = "Wiki has TWO Aqua Spread entries (0x44CA4 Punch, 0x44CD8 " ..
             "Kicks) mapping to this one char-moves id -- not confident " ..
             "which is which. Both share: 'projectile on-screen' explicitly " ..
             "flagged BROKEN, 'Aqua Spread already on-screen' (candidate), " ..
             "dash-state (no predicate), and an ambiguous air-state check -- " ..
             "no clean gate either way regardless of the ambiguity." },
    -- {value = 0x06, name = "Incomplete - Crash", conditions = {}, isReversalMove = false },
    {value = 0x08, name = "Sea Rage",       conditions = { self_dashing = false, self_dark_force = false }, isReversalMove = true  , isEX = true,
     notes = "0x44D0C. Projectile-on-screen flagged BROKEN (same comment " ..
             "as Aqua Spread). Also Poison Gas active, Sea Rage timer, " ..
             "dash-state, and 'in Dark Force' -- none representable, and " ..
             "the air-state check here is ambiguous (not a flat gate)." },
    {value = 0x0A, name = "Water Jail",     conditions = { self_dashing = false }, isReversalMove = true  , isEX = true,
     notes = "0x44D52. Gates on 'Water Jail on-screen' (candidate) and " ..
             "dash-state (no predicate); air-state check is ambiguous." },
    {value = 0x0C, name = "Direct Scissors",conditions = { min_meter_stocks = 3, self_dashing = false }, isReversalMove = true  , isEX = true,
     notes = "0x44DBE. 'has 3 meter' maps directly onto min_meter_stocks. " ..
             "Also gates on dash-state and 'Aulbath's color is LP or MP' " ..
             "(a palette/costume check -- no predicate for self palette " ..
             "variant exists); air-state check is ambiguous. Comment: " ..
             "'Reducing meter is hard coded into the move'." },
    {value = 0x0E, name = "Gem's Anger",    conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x44D7E. Also 'on the Sting Ray' (no predicate), 'crouching " ..
             "or in hit-stun' (disjunction, not representable), and " ..
             "command-throw internals." },
    {value = 0x10, name = "Crystal Lancer", conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x44C04. Same additional gates as Gem's Anger -- Sting Ray, " ..
             "crouching-or-hitstun disjunction, command-throw internals." },
    {value = 0x12, name = "Trick Fish",     conditions = {}, isReversalMove = true,
     notes = "0x44BC4 ('Tricky Fish'). Requires self dash-state (no " ..
             "predicate) OUTSIDE a block-stun-guard-cancel-vs-normal " ..
             "branch -- the branch structure plus the unrepresentable " ..
             "dash-state requirement means no clean flat gate here." },
    {value = 0x14, name = "Pursuit",        conditions = {}, isReversalMove = true },
    -- {value = 0x16, name = "Incomplete", conditions = {}, isReversalMove = false},
    {value = 0x18, name = "Taunt",          conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x44B70. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note." },
}
