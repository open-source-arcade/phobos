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
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Felicia Conditions".
return {
    {value = 0x00, name = "Taunt",              conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x3F272. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note." },
    {value = 0x02, name = "22+KK",              conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x3F28E ('Meter Charge - Cookie'). Also 'inputs are not " ..
             "punches' -- no button-history predicate exists." },
    {value = 0x04, name = "Rolling Buckler",    conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x3F2Be." },
    {value = 0x06, name = "Delta Kick",         conditions = {}, isReversalMove = true,
     notes = "0x3F2DA. Branch: block-stun guard-cancel path vs normal " ..
             "ground-state path -- not a flat gate, skipped." },
    {value = 0x08, name = "Cat Spike",          conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x3F310." },
    {value = 0x0A, name = "Hell Cat",           conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x3F32C. Also 'crouching or in hit-stun' (disjunction, not " ..
             "representable) and command-throw internals." },
    {value = 0x0C, name = "Dancing Flash",      conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x3F364. Only an ambiguous 'air-state check' documented, not " ..
             "a clear ground-only gate -- left untouched." },
    {value = 0x0E, name = "Please Help me",     conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x3F380. Wiki: 'player has a projectile on-screen', flagged " ..
             "explicitly as broken -- 'Check does not work! Fail if " ..
             "0xFFF9BE = 4 (Defaults to 20)' -- same brokenness pattern as " ..
             "Gallon's Dragon Cannon. No predicate added." },
    {value = 0x10, name = "Head Ride",          conditions = {self_airborne = true, opponent_airborne = false,
                                                                opponent_crouching = false, max_distance = 30},
     isReversalMove = false,
     notes = "0x3F3C0. Rich condition set, applied with the RAM fields " ..
             "already used elsewhere (X_POS/Y_POS/AIR_STATE/IS_CROUCHING): " ..
             "requires Felicia jumping, opponent neither airborne nor " ..
             "crouching, and 'x-position less than 30 to the opponent' " ..
             "mapped to max_distance=30 (MoveConditions.context's `distance` " ..
             "is exactly |self_x - opp_x|, same units). NOT applied: the " ..
             "head-ride restriction timer and 'Felicia is ascending (Y " ..
             "velocity)' and 'y-position greater than 14' -- no cooldown-timer " ..
             "or Y-velocity predicate exists yet, and the y-position check " ..
             "is redundant with the jump-state requirement already applied." },
    {value = 0x12, name = "Toy Touch",          conditions = { self_otg_restricted = false }, isReversalMove = false,
     notes = "0x3F43E. Gates on a Pursuit/OTG-hit restriction timer, " ..
             "opponent K.O.-state, and opponent facing-direction -- none " ..
             "representable yet." },
    {value = 0x14, name = "Pursuit",            conditions = {}, isReversalMove = false },
    {value = 0x16, name = "Command Taunt",      conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x3F246. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note." },
    -- {value = 0x18, name = "Delta Kick ?", conditions = {}, isReversalMove = false},
}
