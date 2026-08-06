-- 00 = Skull Sting
-- 02 = Air Death Hurricane
-- 04 = Death Voltage
-- 06 = Skull Punish
-- 08 = Evil Scream
-- 0A = Hell Dunk
-- 0C = Hell Gate
-- 0E = Pursuit
-- 10 = Guard Cancel
-- 12 = Taunt
-- 14 = Incomplete no animation
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Zabel Conditions".
return {
    {value = 0x00, name = "Skull Sting",            conditions = {}, isReversalMove = true,
     notes = "0x36926. Wiki describes an internal air/ground BRANCH (air " ..
             "path needs y-position > 38, ground path checks kick strength) " ..
             "-- both states are valid, so no self_airborne gate; airborne " ..
             "isn't excluded, it changes which path executes." },
    {value = 0x02, name = "Air Death Hurricane",    conditions = {}, isReversalMove = false,
     notes = "0x36960. Same air/ground branch shape as Skull Sting -- see " ..
             "its note. Despite the char-moves name, the wiki's single " ..
             "handler covers both states; not gated to airborne only." },
    {value = 0x04, name = "Death Voltage",          conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x3699E. Same air/ground branch shape again." },
    {value = 0x06, name = "Skull Punish",           conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x369E0 (wiki: 'Command Throw'). Also 'crouching or in " ..
             "hit-stun' (disjunction, not representable) and command-throw " ..
             "internals (out of scope)." },
    {value = 0x08, name = "Evil Scream",            conditions = {self_airborne = false}, isReversalMove = true  , isEX = true,
     notes = "0x36A18." },
    {value = 0x0A, name = "Hell Dunk",              conditions = {self_airborne = false}, isReversalMove = true  , isEX = true,
     notes = "0x36A34." },
    {value = 0x0C, name = "Hell Gate",              conditions = {self_airborne = false}, isReversalMove = true  , isEX = true,
     notes = "0x36A50. isEX ADDED 2026-08-06: the handler's own Ghidra label " ..
             "is ZA_EX_HellGate. Its recogniser is 0x0368D4, one of the two " ..
             "Zabel entries suffixed `_Check` rather than `_Attempt` and so " ..
             "missing from every label survey of that block. Found by " ..
             "tools/attempt_tables_from_rom.py --check." },
    {value = 0x0E, name = "Pursuit",                conditions = {}, isReversalMove = false },
    {value = 0x10, name = "Guard Cancel",           conditions = {self_blocking = true}, isReversalMove = true,
     notes = "0x36A6E (wiki: 'Death Phrase - Guard Cancel'). Annotation at " ..
             "that address confirms the exact address (0xFF8558 == " ..
             "PlayerAbsolute.P1_BLOCK_STUN_TIMER, already in memory-map.lua) " ..
             "-- self_blocking added to move-conditions.lua's PREDICATES." },
    {value = 0x12, name = "Taunt",                  conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x36A94. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note." },
}
