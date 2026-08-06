--[[
  Prejump length, per character, in TICKS.  `[MEASURED 2026-08-01]`

  Prejump is the ground phase between the jump input registering and the
  character actually leaving the ground. The boundary this table is denominated
  against is `Player.AIR_STATE` (+0x038) going non-zero -- an observable a jump
  cannot half-satisfy, which is why it was chosen over a sprite count or an
  animation guess.

  THE NUMBER IS PER-CHARACTER, AND THAT IS THE WHOLE POINT OF THE FILE.
  A single measurement is a fact about one character. This repo published a
  one-character figure as though it were general once already (see the
  `[CORRECTED 2026-08-01]` note in docs/game-loop.md), so the table exists so
  that no caller has to pick a constant.

  PROVENANCE
    scripts/probes/physics/investigate_prejump_sweep.lua, run 2026-08-01,
    one savestate per character via savestate.library_load, input staged
    through spec.rollout, durations counted in LOGICAL_FRAME_COUNTER.
    Log: scripts/prejump_sweep.log (15 characters, spread 3..4).
    Audit the committed rows against the game with
    scripts/probes/physics/verify_prejump_table.lua.

  THESE ARE ROLLOUT-DENOMINATED FIGURES, WHICH IS THE GAME'S NUMBER.
  A staged input record applies at the start of its step, so there is no
  delivery lag folded in. A caller driving input with `joypad.set` from inside
  the tick hook lands on the FOLLOWING tick's BufferInput and will observe one
  more tick -- that extra tick is a property of the measuring apparatus, not of
  the character, so it is `LIVE_INPUT_LAG` below rather than baked into a row.

  `[OPEN]` -- NOT DERIVED FROM ROM, AND THE OBVIOUS ROUTE IS REFUTED.
  Our own published RE says where prejump is encoded is unidentified
  (docs/attack-phases-decoded.md, quoting vsav-knowledge). The natural
  hypothesis is that prejump is an animation block: the jump state machine
  advances its phase index on the per-frame animation mark (+0x23,
  `Consume_AnimFrameMark` at 0x026A3A), not on a countdown. It was tested and
  it does not hold. Across all 48 shared indices of AnimIndex.BY_CHAR, under
  three different rules -- whole-block total, ticks to the first marked frame,
  and first-frame duration -- NO index reproduces this table.

  The control is what makes that a refutation rather than a failed search:
  ELEVEN of the fifteen characters have ZERO blocks in their main animation
  table totalling their own prejump value at all, so the number cannot be a
  main-table block sum for most of the cast regardless of which index it is.
  The scan, its control and the exact output are in
  docs/character-move-data.md, under a heading carrying the command to re-run
  them against the cached ROM dump.

  So prejump stays `[MEASURED]`. What would settle it is finding the block
  pointer the prejump phase actually loads -- it is not one the main
  `<XX>_anim_table` index reaches.

  `[OPEN]` -- WHAT THIS TABLE DOES NOT COVER. Every row is a NEUTRAL (up) jump.
  The community wiki's Anakaris page records a different prejump for his
  diagonal jumps than his up jump, so prejump is plausibly per-DIRECTION as
  well as per-character. The sweep held `dir = 8` for all fifteen and measured
  nothing about 7 or 9. Do not read a row as "this character's prejump".

  THE ROSTER IS NOT RESTATED HERE. Names come from
  scripts.utilities.game_memory's `character_names`; the trailing comments
  below are a reading aid and prejump_spec.lua asserts they agree with it.

  USE

    local Prejump = require 'scripts.state.prejump'
    local n = Prejump.ticks_for(char_id)      -- ticks, or nil if unmeasured
]]

local Prejump = {}

-- The date the rows were measured, so a caller can show provenance without
-- hardcoding it a second time.
Prejump.MEASURED_ON = "2026-08-01"

-- Extra ticks a caller observes when it drives the input with `joypad.set`
-- from inside the tick hook rather than staging it into the frame's own input
-- record. An artifact of the apparatus, not of the game.
Prejump.LIVE_INPUT_LAG = 1

-- char_id -> ticks from the jump input to AIR_STATE going non-zero.
-- Neutral (up) jump only. See the [OPEN] notes above.
Prejump.BY_CHAR_ID = {
  [0x00] = 4,   -- Bulleta
  [0x01] = 4,   -- Demitri
  [0x02] = 4,   -- Gallon
  [0x03] = 4,   -- Victor
  [0x04] = 4,   -- Zabel
  [0x05] = 4,   -- Morrigan
  -- [0x06] Anakaris is DELIBERATELY ABSENT, and nil here is a finding rather
  -- than a gap. He was committed at 3 as "the only exception, and it is
  -- FASTER". He is not a faster version of this rule: he does not run this
  -- rule. `0x022A0E` opens `cmpi.b #6,CHAR_ID / beq.w 0x02678C`, so he never
  -- enters the shared prejump machine at all, and his phase 0 (`0x0267C4`)
  -- sets AIR_STATE = 1 UNCONDITIONALLY with no animation gate while arming his
  -- own Float-State Timer. The sweep's boundary -- AIR_STATE going non-zero --
  -- therefore measures "Float entered" for him and "left the ground after a
  -- prejump" for everyone else. Two different events under one column heading,
  -- which is worse than a missing row: it reads as comparable and is not.
  -- Decode: docs/qbee-float-decoded.md. [ROM]
  --
  -- He also loads three different anims (0x10/0x11/0x12) by ROLL_DIRECTION, so
  -- a per-direction prejump for him is now expected rather than speculative.
  [0x07] = 4,   -- Felicia
  [0x08] = 4,   -- Bishamon
  [0x09] = 4,   -- Aulbath
  [0x0A] = 4,   -- Sasquatch
  [0x0C] = 4,   -- Q-Bee
  [0x0D] = 4,   -- Lei-Lei
  [0x0E] = 4,   -- Lilith
  [0x0F] = 4,   -- Jedah
}

-- DELIBERATELY ABSENT, rather than filled in with the cast value:
--
--   0x0B  Random Select / Zabel's second slot. Phase-dependent (it reads as
--         Random Select on the select screen and as a character in a match),
--         and the sweep's savestate library has no state for it.
--   0x12  Dark Gallon / Shadow, and 0x18 Oboro -- the hidden characters. No
--         savestate exists for either, so neither was measured. Their absence
--         is not a hole in the cast sweep; it is the standing convention for
--         the two of them.
--   0x10+ the alias slots. wakeup-model.lua resolves those to a base
--         character; this table does NOT, because doing so would be a guess
--         about which base each alias jumps like, and a plausible number is
--         worse here than nil.
--
-- All of them return nil from ticks_for, which callers must handle.

-- Ticks of prejump for a character, or nil when it was never measured.
--
-- Returning nil rather than a cast default is the point: fourteen of fifteen
-- rows agree, so a default would be right most of the time and silently wrong
-- for exactly the character (Anakaris) the table exists to capture -- and
-- would invent a number outright for the hidden slots.
function Prejump.ticks_for(char_id)
  if type(char_id) ~= "number" then return nil end
  return Prejump.BY_CHAR_ID[char_id]
end

-- Ticks a caller will observe when it drives the jump with `joypad.set` from
-- inside the tick hook. Separate function, so the apparatus correction is
-- always a deliberate choice at the call site rather than a hidden constant.
function Prejump.live_ticks_for(char_id)
  local n = Prejump.ticks_for(char_id)
  if not n then return nil end
  return n + Prejump.LIVE_INPUT_LAG
end

-- Is this character's prejump different from the rest of the cast?
-- Reported rather than hardcoded, so the answer follows the table if a row
-- is ever corrected.
function Prejump.is_outlier(char_id)
  local n = Prejump.ticks_for(char_id)
  if not n then return nil end
  local seen = {}
  for id, v in pairs(Prejump.BY_CHAR_ID) do
    if id ~= char_id then seen[v] = (seen[v] or 0) + 1 end
  end
  -- The modal value of everyone else.
  local mode, best = nil, -1
  for v, c in pairs(seen) do
    if c > best or (c == best and mode and v < mode) then mode, best = v, c end
  end
  return n ~= mode, mode
end

return Prejump
