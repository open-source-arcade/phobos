-- 00 = Pursuit
-- 02 = Ankihou
-- 04 = Henkyouki
-- 06 = Senpuubu
-- 08 = Houtengeki
-- 0A = Chireitou
-- 0C = Tenraiha
-- 0E = Chuukadan
-- 10 = Taunt
-- 12 = Not allocated - can crash
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Lei-Lei Conditions". Nearly every special here has a wiki comment
-- flagging its projectile/resource-count guard as explicitly BROKEN in the
-- shipped ROM -- preserved as documentation, never built as a predicate.
return {
    {value = 0x00, name = "Pursuit",    conditions = {}, isReversalMove = true,
     notes = "0x4B37A. Branch on a kick-vs-punch input flag -- internal " ..
             "dispatch, not eligibility. Wiki comment: 'the initial part of " ..
             "this OpCode is not currently documented'." },
    {value = 0x02, name = "Ankihou",    conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x4B39E ('Ankihou - Item Toss'). Wiki: 'projectile on-screen', " ..
             "explicitly flagged BROKEN ('Fail if 0xFFF9BE < 3, defaults to " ..
             "20') -- no predicate added." },
    {value = 0x04, name = "Henkyouki",  conditions = {}, isReversalMove = true,
     notes = "0x4B3C6 ('Henkyouki - Gong'). Branch on air-state; the " ..
             "ground-path's OWN dash-state sub-check is separately flagged " ..
             "BROKEN ('does not work because gong is enabled from a " ..
             "dashing-state'), and its projectile check is flagged BROKEN " ..
             "too. Branch structure -- skipped, not a flat gate." },
    {value = 0x06, name = "Senpuubu",   conditions = {}, isReversalMove = true,
     notes = "0x4B3FA ('Senpuubu - Pendulum'). Gates on 'remaining " ..
             "pendulums' (a resource-count candidate, no predicate) and a " ..
             "BROKEN projectile check, inside a Branch (block-stun " ..
             "guard-cancel vs dash-gated normal path) -- skipped as " ..
             "internal dispatch, not a flat gate." },
    {value = 0x08, name = "Houtengeki", conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x4B448 ('Houtengeki - Command Grab'). Also 'crouching or in " ..
             "hit-stun' (disjunction, not representable) and command-throw " ..
             "internals." },
    {value = 0x0A, name = "Chireitou",  conditions = {}, isReversalMove = true , isEX = true,
     notes = "0x4B47E ('Chireitou - Sword Super'). BROKEN projectile check " ..
             "('Fail if 0xFFF9BE < 3'); 'active Chireitou already on-screen' " ..
             "is a real candidate (no predicate); air-state check here is " ..
             "ambiguous, not a flat gate." },
    {value = 0x0C, name = "Tenraiha",   conditions = {self_airborne = false, min_meter_stocks = 1}, isReversalMove = true , isEX = true,
     notes = "0x4B4AC. 'meter stock is empty' blocks the move (requires " ..
             ">=1); 'Lei-Lei is in an air-state' blocks the move (requires " ..
             "ground). Also BROKEN projectile check ('Fail if 0xFFF9BE = " ..
             "4') and 'spiked balls on-screen' (candidate, no predicate)." },
    {value = 0x0E, name = "Chuukadan",  conditions = {}, isReversalMove = true , isEX = true,
     notes = "0x4B4EC ('Chuukadan - Bomb'). BROKEN projectile check; " ..
             "'Chuukadan already on-screen' is a real candidate (no " ..
             "predicate); air-state check here is ambiguous." },
    {value = 0x10, name = "Taunt",      conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x4B518. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note." },
}
