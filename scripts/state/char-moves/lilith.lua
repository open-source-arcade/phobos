-- 00 = Shining Blade
-- 02 = Soul Flash
-- 04 = Air Soul Flash
-- 06 = Merry Twirl
-- 08 = Splendor Love
-- 0A = Super Jump
-- 0C = Mystic Arrow
-- 0E = Soul Flash (Lower) ?
-- 10 = Air Soul Flash (Lower) ?
-- 12 = Pursuit
-- 14 = Taunt
-- 16 = Puppet Show
-- 18 = LI
-- 1A = Not allocated - can crash
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Lilith Conditions".
return {
    {value = 0x00, name = "Shining Blade",  conditions = {}, isReversalMove = true,
     notes = "0x4DEFA. Branch: block-stun guard-cancel path vs normal " ..
             "ground-state path -- not a flat gate, skipped." },
    {value = 0x02, name = "Soul Flash",     conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x4DF2C (ground handler). '✔ Character is Not Air-State " ..
             "Check' is a flat, explicit ground-only gate. Also 'Soul Flash " ..
             "on-screen' and 'Gloomy Puppet Show on-screen' (both " ..
             "candidates, no predicates)." },
    {value = 0x04, name = "Air Soul Flash", conditions = {self_airborne = true}, isReversalMove = false,
     notes = "0x4DF2C, SAME address as ground Soul Flash (wiki: 'Soul " ..
             "Flash Air-State') -- separate move-id here, opposite gate, " ..
             "matching the Air K.D./Air Soul Fist precedent for a distinct " ..
             "air-specific handler sharing an address family with its " ..
             "ground sibling. The internal ascending-vs-y-position branch " ..
             "is how airborne-ness is confirmed, not a separate condition." },
    {value = 0x06, name = "Merry Twirl",    conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x4DEDE (wiki: 'Merry Turn')." },
    {value = 0x08, name = "Splendor Love",  conditions = {self_airborne = false}, isReversalMove = true  , isEX = true,
     notes = "0x4DEC2. Comment: 'lots of common commands are hard coded " ..
             "into the data of the attack, not the OpCode'." },
    {value = 0x0A, name = "Super Jump",     conditions = {self_airborne = false}, isReversalMove = true,
     notes = "0x4DE62. Also gates on 'not in a hit-state' and 'not " ..
             "performing a normal attack (while dashing)' -- self-move-state " ..
             "checks preventing special/kara-cancel into Super Jump, no " ..
             "predicates exist for them -- and 'Gloomy Puppet Show " ..
             "on-screen' (candidate). Applying self_airborne=false alone " ..
             "understates how gated this move really is; the rest is real " ..
             "but unbuilt." },
    {value = 0x0C, name = "Mystic Arrow",   conditions = {}, isReversalMove = true,
     notes = "0x4DE46 ('Mystic Arrow Command Grab'). Only an ambiguous " ..
             "air-state check documented, no explicit ground/air marker." },
    -- {value = 0x0E, name = "Soul Flash (Lower?)", conditions = {}, isReversalMove = true },
    -- {value = 0x10, name = "Air Soul Flash (Lower?)", conditions = {}, isReversalMove = true },
    {value = 0x12, name = "Pursuit",        conditions = {}, isReversalMove = false },
    {value = 0x14, name = "Taunt",          conditions = { self_airborne = false, min_taunts_remaining = 1 }, isReversalMove = true,
     notes = "0x4DDE6. Remaining-taunts check also documented -- see " ..
             "demitri.lua's Taunt note. Also 'Gloomy Puppet Show on-screen' " ..
             "(candidate)." },
    {value = 0x16, name = "Puppet Show",    conditions = {min_meter_stocks = 2}, isReversalMove = true  , isEX = true,
     notes = "0x4DDA6 ('Gloomy Puppet Show'). '✔ meter-stock is 2 or " ..
             "greater' maps directly onto min_meter_stocks. Also gates on " ..
             "'Soul Flash on-screen', 'Gloomy Puppet Show on-screen', " ..
             "'Soul Flash Unfinished on-screen' (all candidates, no " ..
             "predicates), and an ambiguous air-state check. Comment: " ..
             "'reducing another meter is hard coded into the data of the " ..
             "attack, not the OpCode'." },
    {value = 0x18, name = "LI",             conditions = {min_meter_stocks = 1}, isReversalMove = true  , isEX = true,
     notes = "Matched by elimination to 0x4DD80 ('Luminous Illusion') -- " ..
             "the only wiki entry unaccounted for and the only remaining " ..
             "char-moves slot, not confirmed by name. 'meter stock is " ..
             "empty' blocks the move, requiring >=1." },
}
