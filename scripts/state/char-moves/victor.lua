-- PL1 (VI) FF8506
-- 00 = Gyro Crush
-- 02 = Giga Burn
-- 04 = Giga Hammer - !!Night Warriors!!
-- 06 = Giga Buster - !!Night Warriors!!
-- 08 = Pursuit
-- 0A = Mega Shock
-- 0C = Minimum Step
-- 0E = 360
-- 10 = Thunder Break
-- 12 = Mega Forehead
-- 14 = Mega Stake
-- 16 = Taunt
-- 18 = 720
-- 1A = 720-Taunt
-- 1C = Crash
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Victor Conditions". "Mega Shock" here is the wiki's "Giga Shock -
-- Command Throw" (naming varies, same move -- Victor's own move set has no
-- other command throw to confuse it with).
return {
    {value = 0x00, name = "Gyro Crush",                 conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x344E8." },
    {value = 0x02, name = "Giga Burn ",                 conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x34502. Wiki also has guard-cancel setup / 12-frame " ..
             "invincibility on block-stun -- out of scope, not eligibility." },
    {value = 0x04, name = "Giga Hammer ~~Easter Egg~~", conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x3462E. Wiki: 'There is no execution to enable these " ..
             "operations' -- matches this file's own '~~Easter Egg~~' " ..
             "naming; likely unreachable in normal play regardless of this " ..
             "condition." },
    {value = 0x06, name = "Giga Buster ~~Easter Egg~~", conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x3464A. Same 'no execution' caveat as Giga Hammer." },
    {value = 0x08, name = "Pursuit",                    conditions = {}, isReversalMove = false },
    {value = 0x0A, name = "Mega Shock",                 conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x34538 (wiki: 'Giga Shock - Command Throw')." },
    {value = 0x0C, name = "Minimum Step",               conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x345C8. Wiki also gates on 'player is holding towards' -- " ..
             "no held-direction predicate exists." },
    {value = 0x0E, name = "Mega Spike",                 conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x34552 (wiki: 'Mega Spike - 360+P'). Comment: 'Strength " ..
             "Allocation is hard coded into the move itself'." },
    {value = 0x10, name = "Thunder Break",              conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x3456C. Wiki: 'player has a projectile on-screen' -- " ..
             "Player.PROJECTILE_ACTIVE exists in memory-map.lua, a " ..
             "candidate predicate, not built/verified. Air-state check here " ..
             "reads as branching, not an explicit ground-only gate like " ..
             "other moves -- not asserted as self_airborne=false." },
    {value = 0x12, name = "Mega Forehead",              conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x34590." },
    {value = 0x14, name = "Mega Stake",                 conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x345AC." },
    {value = 0x16, name = "Taunt",                      conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x345EC. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note, same candidate predicate." },
    {value = 0x18, name = "Gerdenheim 3",               conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x34612 (wiki: '720+KK'). Only an ambiguous air-state branch " ..
             "documented, not a clear ground-only gate -- left untouched." },
}
