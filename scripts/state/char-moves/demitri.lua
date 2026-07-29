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
--
-- `notes`: condition text transcribed from vsav-knowledge's
-- Vampire_Savior_Reverse_Engineering.md ("Demitri Conditions"), cited by the
-- ROM handler address it came from. NOT the same thing as `conditions` --
-- most of that prose describes the handler's internal BRANCHING (guard-cancel
-- setup, meter cost, invincibility windows, which button strength fired) or
-- gates a move-ID DISPATCH that has already happened by the time this table
-- is consulted (e.g. ground vs air Chaos Flare are already two separate
-- entries below), not this table's actual job -- deciding whether an entry
-- is ELIGIBLE to be offered right now. Only added to `conditions` where a
-- condition maps CLEANLY onto an existing MoveConditions.PREDICATES name;
-- everything else stays here as a citation so it isn't lost, and so a
-- candidate new predicate is visible next to the move it would gate.
return {
    {value = 0x00, name = "Ground Chaos Flare", conditions = {}, isReversalMove = true,
     notes = "0x30026. 'Projectile on-screen' and 'y-position > 38' are real, " ..
             "data-backed candidates (Player.PROJECTILE_ACTIVE, Player.Y_POS " ..
             "both already exist in memory-map.lua) but neither predicate has " ..
             "been built or live-verified yet -- see move-conditions.lua." },
    {value = 0x02, name = "Air Chaos Flare",    conditions = {}, isReversalMove = false,
     notes = "0x30026, same handler as Ground Chaos Flare -- see its notes." },
    {value = 0x04, name = "Demon Cradle",       conditions = {}, isReversalMove = true,
     notes = "0x2FFE2. Wiki's conditions here are guard-cancel setup and an " ..
             "8-frame invincibility window on block-stun, not eligibility -- " ..
             "out of this table's scope (move-conditions.lua only decides " ..
             "which moves are OFFERED, not what a handler does once it fires)." },
    {value = 0x06, name = "Dash DP",            conditions = {}, isReversalMove = true  },
    {value = 0x08, name = "Negative Stolen",    conditions = {}, isReversalMove = true,
     notes = "0x2FFb2. 'Character is crouching OR in hit-stun' is a "..
             "disjunction the PREDICATES schema (a plain AND'd dict) cannot " ..
             "express yet, and there is no self-hit-stun predicate (only " ..
             "opponent_blocking_or_hit exists)." },
    {value = 0x0A, name = "Pursuit",            conditions = {}, isReversalMove = false },
    {value = 0x0C, name = "Bat Spin",           conditions = {}, isReversalMove = true,
     notes = "0x3008C. Wiki's conditions are button-strength selection and " ..
             "air-enabled allocation, not eligibility." },
    {value = 0x0E, name = "Demon Billion",      conditions = {self_airborne = false},
     isReversalMove = true, isEX = true,
     notes = "0x300A8. Wiki: 'character is not in the air' -- self_airborne " ..
             "already exists in MoveConditions.PREDICATES." },
    {value = 0x10, name = "Midnight Bliss",     conditions = {self_airborne = false},
     isReversalMove = true, isEX = true,
     notes = "0x300C4. Same condition text as Demon Billion." },
    {value = 0x12, name = "Taunt",              conditions = {self_airborne = false, min_taunts_remaining = 1},
     isReversalMove = true,
     notes = "0x300E0. 'check player's remaining-taunts value' -- confirmed " ..
             "via Ghidra annotation (0xFF8579 = Player.TAUNTS_REMAINING) and " ..
             "built as min_taunts_remaining, applied here." },
    {value = 0x14, name = "Midnight Pleasure",  conditions = {self_airborne = false, min_meter_stocks = 2},
     isReversalMove = true, isEX = true,
     notes = "0x30106. Wiki: 'not in the air' + 'has 2-meter' -- both map " ..
             "directly onto existing predicates, no new code needed." },
}
