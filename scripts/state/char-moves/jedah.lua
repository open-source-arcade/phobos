-- 00 = Dio Sega
-- 02 = Air Dio Sega
-- 04 = Splecio - Guard Cancel
-- 06 = Finale Rosso
-- 08 = Prova di Servo
-- 0A = Ira Spinta
-- 0C = Nero fatica
-- 0E = Pursuit
-- 10 = San Bassale
-- 12 = Taunt
-- 14 = Unknown fly state - Weird
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Jedah Conditions".
return {
    {value = 0x00, name = "Dio Sega",       conditions = { self_projectile_active = false }, isReversalMove = true,
     notes = "0x50C4A ('Dio Sega Wheel'). Branch on air-state -- ground path " ..
             "re-confirms non-airborne internally, but the overall handler " ..
             "dispatches both states, matching the Chaos-Flare/Skull-Sting " ..
             "pattern -- not a flat gate, skipped. Also 'Dio Sega on-screen' " ..
             "(candidate, no predicate)." },
    {value = 0x02, name = "Air Dio Sega",   conditions = {self_airborne = true}, isReversalMove = false,
     notes = "Same address/handler as Dio Sega, air-specific path -- " ..
             "opposite gate, matching the Air K.D./Air Soul Fist precedent. " ..
             "Wiki: 'Y-position is 20 or greater' (candidate, no predicate), " ..
             "with a documented exception -- 'In Dark Force, there is no " ..
             "Y-Position restriction' (Dark-Force state also has no " ..
             "predicate, so this exception isn't representable either)." },
    {value = 0x04, name = "Guard Cancel",   conditions = {self_blocking = true}, isReversalMove = false,
     notes = "0x50CA0 ('Splecio Guard Cancel'). self_blocking added -- see " ..
             "zabel.lua's Guard Cancel note." },
    {value = 0x06, name = "Finale Rosso",   conditions = {self_airborne = false}, isReversalMove = true  , isEX = true,
     notes = "0x50CC6 ('Finale Rosso Pit Super'). Comment: 'lots of common " ..
             "commands are hard coded into the data of this super, not the " ..
             "OpCode'." },
    {value = 0x08, name = "Prova di servo", conditions = {self_airborne = false}, isReversalMove = true  , isEX = true,
     notes = "0x50CE8 ('Prova di Servo Hand Super'). Same hard-coded-data " ..
             "comment as Finale Rosso." },
    {value = 0x0A, name = "Ira Spinta",     conditions = {}, isReversalMove = true,
     notes = "0x50D0A ('Ira Spinta Air Grab'). Wiki: 'if character is in " ..
             "the air - added processing' -- reads as conditional EXTRA " ..
             "behaviour when airborne, not a hard ground/air requirement " ..
             "either way, despite the 'Air Grab' name -- left untouched." },
    {value = 0x0C, name = "Nero Fatica",    conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x50D2A ('Nero Fatica Swipe')." },
    {value = 0x0E, name = "Pursuit",        conditions = {}, isReversalMove = false },
    {value = 0x10, name = "San Bassale",    conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x50D46 ('San Bassale Command Throw'). Also 'crouching or in " ..
             "hit-stun' (disjunction, not representable) and command-throw " ..
             "internals." },
    {value = 0x12, name = "Taunt",          conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x50D80. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note." },
    -- {value = 0x14, name = "Unknown Fly State", conditions = {}, isReversalMove = true},
}
