-- 00 = Coffin
-- 02 = Spell of Turn - IN
-- 04 = Spell of Turn - OUT
-- 06 = Curse
-- 08 = Cobra Blow
-- 0A = Hands
-- 0C = Float
-- 0E = Pit to Underworld
-- 10 = P.Magic
-- 1E = P.Magic
-- 12 = Pursuit
-- 14 = P.Decoration
-- 16 = Pit of Blame
-- 18 = Guard Cancel
-- 1A = Taunt
-- 1C = P.Salvation
-- `notes`/`conditions`: see char-moves/demitri.lua's header. Wiki source:
-- "Anakaris Conditions". Most of his moves gate on Dark-Force state,
-- opponent-cursed state, or specific meter tiers (1/2/3) -- none of which
-- have an existing predicate (only min/max_meter_stocks as a plain
-- threshold exists, not "opponent is cursed" or "self is in Dark Force").
-- Documented as candidates throughout, not fabricated.
--
-- PRE-EXISTING DATA ISSUE, found while doing this, not introduced by it:
-- value 0x1C is used TWICE below, for both "Pit of Blame" and "P.
-- Salvation" -- two different moves cannot share one move-id. Left as-is
-- (fixing it needs knowing which is actually correct, which this pass
-- doesn't establish) but flagged rather than silently worked around.
return {
    {value = 0x00, name = "Coffin",             conditions = {}, isReversalMove = true,
     notes = "0x3B910 ('Dance of Coffin'). Wiki: 'Projectile is on-screen' " ..
             "(candidate, not built). No air-state gate documented." },
    {value = 0x02, name = "Spell of Turn - IN", conditions = { self_dark_force = false }, isReversalMove = true,
     notes = "0x3B95A. Gates on 'is in Dark Force' -- no such predicate " ..
             "exists yet." },
    {value = 0x04, name = "Spell of Turn - OUT",conditions = {self_dark_force = false}, isReversalMove = true,
     notes = "0x3B978. Same Dark-Force gate as Spell of Turn - IN." },
    {value = 0x06, name = "Curse",              conditions = { self_dark_force = false }, isReversalMove = true,
     notes = "0x3B9A4 ('Royal Judgement - Curse'). Gates on Dark Force, " ..
             "opponent-cursed state, and projectile-on-screen -- none " ..
             "representable yet." },
    {value = 0x08, name = "Cobra Blow",         conditions = { self_airborne = false, self_dark_force = false }, isReversalMove = true,
     notes = "0x3B9DC. Also gates on 'is in Dark Force' (not representable)." },
    {value = 0x0A, name = "Hands",              conditions = { self_airborne = false, self_dark_force = false }, isReversalMove = true,
     notes = "0x3BA00 ('Mummy Drop'). Also 'is in Dark Force' and " ..
             "'opponent is cursed' (not representable)." },
    {value = 0x0C, name = "Float",              conditions = {}, isReversalMove = true },
    {value = 0x0E, name = "Pit to Underworld",  conditions = { self_airborne = false, self_dark_force = false }, isReversalMove = true  , isEX = true,
     notes = "0x3BA30. Also 'is in Dark Force' and 'opponent is cursed' " ..
             "(not representable)." },
    {value = 0x10, name = "Pharoah Magic",      conditions = {}, isReversalMove = true  , isEX = true,
     notes = "Wiki has TWO Pharoah's Magic entries (0x3BA60 Level-1: 'has " ..
             "meter'; 0x3BAD6 Level-3: 'has 2-meter') that both share this " ..
             "char-moves name across two ids (0x10/0x1E) with nothing here " ..
             "distinguishing which is which -- not confident enough to " ..
             "assign min_meter_stocks to either without guessing." },
    {value = 0x1E, name = "Pharoah Magic",      conditions = {}, isReversalMove = true  , isEX = true,
     notes = "See the 0x10 entry's note -- same ambiguity." },
    {value = 0x12, name = "Pursuit",            conditions = {}, isReversalMove = false },
    {value = 0x14, name = "Pharoah Decoration", conditions = {}, isReversalMove = true  , isEX = true,
     notes = "Wiki has TWO Level-3 variants (0x3BAD6: 'has 2-meter'; " ..
             "0x3BB12 'Variant': 'has 3-meter') mapping to this one " ..
             "char-moves id -- same ambiguity as Pharoah Magic, not guessed." },
    {value = 0x16, name = "Pit of Blame",       conditions = { self_dark_force = false }, isReversalMove = true,
     notes = "0x3BB4E ('OTG-Super'). Gates on Dark Force, opponent-cursed, " ..
             "and an OTG-state check -- none representable yet." },
    {value = 0x18, name = "Guard Cancel",       conditions = { self_blocking = true, self_dark_force = false }, isReversalMove = false,
     notes = "0x3BBA2 ('Word of Truth Guard Cancel'). self_blocking added -- " ..
             "see zabel.lua's Guard Cancel note. Also gates on Dark Force / " ..
             "meter / cursed-opponent checks, none representable yet." },
    {value = 0x1C, name = "Pit of Blame",       conditions = {}, isReversalMove = true  },
    {value = 0x1A, name = "Taunt",              conditions = { self_airborne = false, min_taunts_remaining = 1, self_dark_force = false }, isReversalMove = true,
     notes = "0x3BB74. Also 'is in Dark Force' and remaining-taunts (see " ..
             "demitri.lua's Taunt note for the latter)." },
    {value = 0x1C, name = "P. Salvation",       conditions = {}, isReversalMove = true  },
}
