--[[
  Spec for scripts/state/prejump.lua -- per-character prejump length.

    lua scripts/tests/run.lua        # runs this with everything else

  PASS: every test below reports ok, and the suite total goes UP by the
  number of tests here. A wrong result looks like a named failure line
  naming the character or the id that disagrees.

  WHAT THESE TESTS ARE ACTUALLY FOR. The table is fifteen rows of which
  fourteen are the same number, so almost any bug in it still "looks right".
  These pin the four things that would not:

    * Anakaris is 3 and everyone else is 4. A table that lost the outlier
      reads as a perfectly plausible constant, and a constant is exactly what
      this file exists to replace.
    * an unmeasured id returns nil, NOT the cast value. Filling 0x0B/0x12/0x18
      in with 4 would be a fabricated measurement for characters no savestate
      exists for.
    * the ids agree with scripts.utilities.game_memory's roster. That is the
      authoritative id->name map, and a hand-written duplicate has already
      shipped in this repo with two characters inverted -- so the reading-aid
      comments in prejump.lua are checked against it rather than trusted.
    * the live figure is the rollout figure plus exactly one, and the two are
      different functions. A caller that silently got the apparatus-corrected
      number would be off by one tick forever.
]]

local H       = require("harness")
local Prejump = require("scripts.state.prejump")
local GameMem = require("scripts.utilities.game_memory")

H.test("prejump: Anakaris is the outlier at 3, the rest of the cast is 4",
function()
  H.assert.eq(Prejump.ticks_for(0x06), 3, "Anakaris (0x06) is 3 ticks")
  for id, ticks in pairs(Prejump.BY_CHAR_ID) do
    if id ~= 0x06 then
      H.assert.eq(ticks, 4,
        ("char_id 0x%02X is 4 ticks (only Anakaris differs)"):format(id))
    end
  end
end)

H.test("prejump: the sweep measured exactly fifteen characters", function()
  local n = 0
  for _ in pairs(Prejump.BY_CHAR_ID) do n = n + 1 end
  H.assert.eq(n, 15,
    "15 rows -- the playable cast minus the hidden characters and 0x0B")
end)

H.test("prejump: an unmeasured id is nil, never the cast value", function()
  -- Random Select / Zabel's second slot, and the two hidden characters.
  H.assert.eq(Prejump.ticks_for(0x0B), nil, "0x0B (Random Select) unmeasured")
  H.assert.eq(Prejump.ticks_for(0x12), nil, "0x12 (Dark Gallon) unmeasured")
  H.assert.eq(Prejump.ticks_for(0x18), nil, "0x18 (Oboro) unmeasured")
  -- An alias slot. wakeup-model.lua resolves these to a base character;
  -- this table deliberately does not.
  H.assert.eq(Prejump.ticks_for(0x11), nil, "alias slot 0x11 is not resolved")
  -- And nothing that is not an id at all.
  H.assert.eq(Prejump.ticks_for(nil), nil, "nil id is nil")
  H.assert.eq(Prejump.ticks_for("Anakaris"), nil, "a NAME is not an id")
end)

H.test("prejump: every id is a character the authoritative roster knows",
function()
  local names = GameMem.character_names
  H.assert.ok(type(names) == "table", "game_memory exports character_names")
  for id in pairs(Prejump.BY_CHAR_ID) do
    H.assert.ok(names[id] ~= nil,
      ("char_id 0x%02X is named in game_memory.character_names"):format(id))
  end
  -- And the one row whose VALUE carries the finding is the character the
  -- roster calls Anakaris -- not merely "id 6", which is what a table with
  -- two characters transposed would still satisfy.
  H.assert.eq(names[0x06], "Anakaris",
    "id 0x06 is Anakaris in the authoritative roster")
end)

H.test("prejump: the live figure is the rollout figure plus one", function()
  H.assert.eq(Prejump.LIVE_INPUT_LAG, 1, "one tick of joypad.set delivery lag")
  H.assert.eq(Prejump.live_ticks_for(0x06), 4, "Anakaris live is 4")
  H.assert.eq(Prejump.live_ticks_for(0x01), 5,
    "Demitri live is 5 -- the figure investigate_jump_startup_baseline "
    .. "reads, and the reason 4 and 5 were never a disagreement")
  H.assert.eq(Prejump.live_ticks_for(0x12), nil,
    "an unmeasured id stays nil rather than becoming 1")
end)

H.test("prejump: is_outlier finds Anakaris without being told", function()
  local anak, mode = Prejump.is_outlier(0x06)
  H.assert.eq(anak, true, "Anakaris is the outlier")
  H.assert.eq(mode, 4, "the rest of the cast is 4")
  local demi = Prejump.is_outlier(0x01)
  H.assert.eq(demi, false, "Demitri is not")
  H.assert.eq(Prejump.is_outlier(0x18), nil, "an unmeasured id cannot say")
end)

H.test("prejump: provenance is carried with the data", function()
  H.assert.eq(Prejump.MEASURED_ON, "2026-08-01",
    "the date the sweep ran -- see scripts/prejump_sweep.log")
end)
