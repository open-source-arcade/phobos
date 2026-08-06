-- 00 = Kienzan - Uppercut
-- 02 = Iai Giri High
-- 04 = Iai Giri Low
-- 06 = Air K.D.
-- 08 = K.D.
-- 0A = Command Throw
-- 0C = Oni Kubi
-- 0E = Bricks
-- 10 = Pursuit
-- 12 = OTG Slap-Chop
-- 14 = K.D. 4+P
-- 16 = K.D. Hayate
-- 18 = K.D. ES-Hayate
-- 1A = Taunt
-- 1C = Not allocated
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Bishamon Conditions".
return {
    {value = 0x00, name = "Kienzan",        conditions = {}, isReversalMove = true,
     notes = "0x417E4 ('Kienzan & Guard-Cancel'). Branch: block-stun " ..
             "guard-cancel path vs normal ground-state path -- not a flat " ..
             "gate, skipped." },
    {value = 0x02, name = "Iai Giri High",  conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x41840." },
    {value = 0x04, name = "Iai Giri Low",   conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x41840, same address as Iai Giri High (documented as two " ..
             "wiki entries for one handler, strength-selected)." },
    {value = 0x06, name = "Air K.D.",       conditions = {self_airborne = true}, isReversalMove = false,
     notes = "0x41878 ('Karame Dama (Air-State)'). '✔ Player is in " ..
             "Air-state' -- opposite gate from ground K.D. Wiki also has " ..
             "'projectile on-screen', explicitly flagged BROKEN ('Check " ..
             "does not work! Fail if 0xFFF9BE = 0, defaults to 20') -- no " ..
             "predicate added for it." },
    {value = 0x08, name = "K.D.",           conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x418BA ('Karame Dama', ground variant)." },
    {value = 0x0A, name = "Command Throw",  conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x418D6 ('Kirisute Gomen'). Also 'crouching or in hit-stun' " ..
             "(disjunction, not representable) and command-throw internals." },
    {value = 0x0C, name = "Oni Kubi",       conditions = {self_airborne = false}, isReversalMove = true  , isEX = true,
     notes = "0x4190E ('Onikubi - Hand Grab'). isEX ADDED 2026-08-06: the " ..
             "handler's own Ghidra label is BI_EX_OniKubi-HandGrab, and its " ..
             "recogniser (0x041784, INPUT_6324+P_Check) is the same motion " ..
             "that reaches Oboro's OB_EX_KimenKudaki-Hand-Grab from 0x053522. " ..
             "Found by tools/attempt_tables_from_rom.py --check, which joins " ..
             "this table to the ROM on the handler address in these notes." },
    {value = 0x0E, name = "Bricks",         conditions = {self_airborne = false}, isReversalMove = true  , isEX = true,
     notes = "0x4192A ('Enma Seki - Brick Super'). Wiki: 'projectile on-" ..
             "screen', explicitly flagged BROKEN, same as Air K.D. -- no " ..
             "predicate added." },
    {value = 0x10, name = "Pursuit",        conditions = {}, isReversalMove = false },
    {value = 0x12, name = "OTG Slap Chop",  conditions = { self_airborne = false, self_otg_restricted = false }, isReversalMove = false , isEX = true,
     notes = "0x41952 ('Togakubi Sarashi'). Also gates on a Pursuit/OTG-hit " ..
             "restriction timer and opponent K.O.-state / facing-direction " ..
             "-- none representable yet." },
    {value = 0x14, name = "K.D. 4+P",       conditions = {}, isReversalMove = false,
     notes = "0x419EE ('Karame Dama > Vacuum & Hayate'), a Rekka follow-up " ..
             "-- the wiki's own comment calls this handler unusually " ..
             "complex ('I will generalize the principles'). Real gates " ..
             "documented (opponent's hit-state = possessed, Bishamon " ..
             "executed a special move) have no predicates, and applying " ..
             "only the air-state parts alone would misrepresent how " ..
             "restrictive this move actually is -- left fully untouched " ..
             "rather than half-encoded." },
    {value = 0x16, name = "K.D. Hayate",    conditions = {}, isReversalMove = false,
     notes = "Same 0x419EE Rekka handler as K.D. 4+P -- see its note." },
    {value = 0x18, name = "K.D. ES-Hayate?",conditions = {}, isReversalMove = false,
     notes = "Same 0x419EE Rekka handler family -- see K.D. 4+P's note." },
    {value = 0x1A, name = "Taunt",          conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x41A86. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note." },
}
