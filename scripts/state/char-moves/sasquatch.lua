-- PL1 (SA) 0xFF8506
-- 00 = Big Breath
-- 02 = Big Banana
-- 04 = Big Blow
-- 06 = Big Towers
-- 08 = Big Typhoon
-- 0A = Big Freezer
-- 0C = Big Swing
-- 0E = Big Sledge
-- 10 = Big Brunch
-- 12 = Big Eisbhan
-- 14 = Pursuit
-- 16 = Taunt
-- 18 = Incomplete - Can Crash
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Sasquatch Conditions".
return {
    {value = 0x00, name = "Big Breath",     conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x46D4A." },
    {value = 0x02, name = "Big Banana",     conditions = {self_airborne = false, min_meter_stocks = 1}, isReversalMove = true  , isEX = true,
     notes = "0x46D64. 'meter stock is not zero' -- requires >=1." },
    {value = 0x04, name = "Big Blow",       conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x46D86." },
    {value = 0x06, name = "Big Towers",     conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x46DA2. Wiki: 'projectile on-screen', explicitly flagged " ..
             "BROKEN ('Check does not work! Fail if 0xFFF9BE = 0, defaults " ..
             "to 20') -- no predicate added." },
    {value = 0x08, name = "Big Typhoon",    conditions = {}, isReversalMove = true,
     notes = "0x46DC4. Branch: block-stun guard-cancel path vs normal " ..
             "ground-state path -- not a flat gate, skipped." },
    {value = 0x0A, name = "Big Freezer",    conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x46DFA. Only an ambiguous air-state check documented; " ..
             "Comment: 'Meter management is hard coded into the move " ..
             "itself'." },
    {value = 0x0C, name = "Big Swing",      conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x46E16." },
    {value = 0x0E, name = "Big Sledge",     conditions = {}, isReversalMove = true  , isEX = true,
     notes = "0x46E32. Same shape as Big Freezer -- ambiguous air-state " ..
             "check only, meter hard-coded." },
    {value = 0x10, name = "Big Brunch",     conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x46E4E." },
    {value = 0x12, name = "Big Eisban",     conditions = {}, isReversalMove = true  , isEX = true,
     notes = "Matched by list position to the wiki's 'Big Puddle' " ..
             "(0x46E6A) -- naming varies between sources, same relative " ..
             "slot in both lists. Same shape as Big Freezer/Sledge: " ..
             "ambiguous air-state check only, meter hard-coded, so the " ..
             "naming uncertainty doesn't affect what conditions apply " ..
             "(none)." },
    {value = 0x14, name = "Pursuit",        conditions = {}, isReversalMove = false },
    {value = 0x16, name = "Taunt",          conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x46E86. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note." },
    -- {value = 0x18, name = "Incomplete", conditions = {}, isReversalMove = false},
}
