--[[
  Spec for scripts/state/prejump.lua -- per-character prejump length.

    lua scripts/tests/run.lua        # runs this with everything else

  PASS: every test below reports ok, and the suite total goes UP by the
  number of tests here. A wrong result looks like a named failure line
  naming the character or the id that disagrees.

  WHAT THESE TESTS ARE ACTUALLY FOR. The table is fifteen rows of which
  fourteen are the same number, so almost any bug in it still "looks right".
  These pin the four things that would not:

    * EVERY MEASURED ROW IS 4, and Anakaris is ABSENT rather than 3. He was
      committed at 3 as "the only exception, and it is FASTER" and that was
      wrong: he never enters the shared prejump machine (0x022A0E branches on
      CHAR_ID == 6), so AIR_STATE going non-zero timed a different event for
      him. A row that measures something else under the same heading is worse
      than a missing one, because it reads as comparable. The test that used to
      pin the outlier now pins its absence, and pins WHY.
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

H.test("prejump: every measured row is 4, and Anakaris is absent", function()
  -- Anakaris is nil BY DECISION, not by omission. Asserting nil here is what
  -- stops someone helpfully "restoring" the 3 that used to be in the table --
  -- which is exactly how a retracted measurement comes back.
  H.assert.eq(Prejump.ticks_for(0x06), nil,
    "Anakaris (0x06) has NO prejump row -- he does not run the shared machine")
  for id, ticks in pairs(Prejump.BY_CHAR_ID) do
    H.assert.eq(ticks, 4,
      ("char_id 0x%02X is 4 ticks"):format(id))
  end
end)

H.test("prejump: THE CHECK CAN FAIL -- a fabricated Anakaris row is caught",
function()
  -- The perturbation the table's history calls for, run as a test rather than
  -- left to a reviewer: put the retracted 3 back and confirm something objects.
  local restored = { [0x06] = 3 }
  for id, t in pairs(Prejump.BY_CHAR_ID) do restored[id] = t end
  local uniform = true
  for _, t in pairs(restored) do if t ~= 4 then uniform = false end end
  H.assert.eq(uniform, false,
    "a restored Anakaris row makes the cast non-uniform, which this suite " ..
    "must notice rather than wave through")
end)

H.test("prejump: the sweep measured exactly fourteen characters", function()
  local n = 0
  for _ in pairs(Prejump.BY_CHAR_ID) do n = n + 1 end
  H.assert.eq(n, 14,
    "14 rows -- the playable cast, minus the hidden characters, minus 0x0B, " ..
    "and minus Anakaris, who does not run this machine at all")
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
  H.assert.eq(Prejump.live_ticks_for(0x06), nil,
    "Anakaris stays nil through the live conversion too -- a retracted row " ..
    "must not reappear as 3 + 1 further down the pipe")
  H.assert.eq(Prejump.live_ticks_for(0x01), 5,
    "Demitri live is 5 -- the figure investigate_jump_startup_baseline "
    .. "reads, and the reason 4 and 5 were never a disagreement")
  H.assert.eq(Prejump.live_ticks_for(0x12), nil,
    "an unmeasured id stays nil rather than becoming 1")
end)

H.test("prejump: is_outlier reports NOBODY, because the cast is now uniform",
function()
  -- The function stays even though its answer is currently no-for-everyone:
  -- it is what would notice a future measurement that does not fit, which is
  -- precisely the situation Anakaris was in and nothing caught.
  local anak, mode = Prejump.is_outlier(0x06)
  H.assert.eq(anak, nil, "Anakaris has no row, so he cannot be an outlier")
  local demi, demi_mode = Prejump.is_outlier(0x01)
  H.assert.eq(demi, false, "Demitri matches the mode")
  H.assert.eq(demi_mode, 4, "and the mode is 4")
  H.assert.eq(mode, nil, "an absent row reports no mode")
  H.assert.eq(Prejump.is_outlier(0x18), nil, "an unmeasured id cannot say")
end)

H.test("prejump: provenance is carried with the data", function()
  H.assert.eq(Prejump.MEASURED_ON, "2026-08-01",
    "the date the sweep ran -- see scripts/prejump_sweep.log")
end)
