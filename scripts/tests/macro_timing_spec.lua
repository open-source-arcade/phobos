--[[
  Spec for scripts/state/macro-timing.lua.

  The whole module is one number and the rules around it, and the rules are
  where the mistakes live -- the C++ side treats key 0 as "this take said
  nothing", so anything that can produce a 0 for a real setting silently turns a
  keyed macro into an unkeyed one and the check stops checking.
]]

local H = require("harness")
local MT = require("scripts.state.macro-timing")

H.test("macro-timing: speed 0 is a real setting and must not encode as 0", function()
  -- THE ONE THAT MATTERS. 0 is reserved for "no claim" on the C++ side, and
  -- game_speed 0 is the most common setting there is -- it is what the test
  -- harness forces on every run. Encoding it as 0 would mean every macro
  -- recorded at normal speed reported itself as unkeyed, and the mismatch
  -- check would quietly never fire for exactly the takes most likely to exist.
  H.assert.ok(MT.key(0) ~= 0, "game_speed 0 gets a non-zero key")
  H.assert.eq(MT.key(0), 1, "shifted by one")
  H.assert.eq(MT.speed_of(MT.key(0)), 0, "and decodes back to speed 0")
end)

H.test("macro-timing: every speed round-trips", function()
  for speed = 0, 15 do
    local k = MT.key(speed)
    H.assert.ok(k ~= 0, ("speed %d has a non-zero key"):format(speed))
    H.assert.eq(MT.speed_of(k), speed, ("speed %d round-trips"):format(speed))
  end
end)

H.test("macro-timing: distinct speeds get distinct keys", function()
  -- If two speeds collided, a genuine mismatch would read as a match. The
  -- game masks the speed to 0-15 (ANDI.W #$000F), so 16 is the whole space.
  local seen = {}
  for speed = 0, 15 do
    local k = MT.key(speed)
    H.assert.ok(not seen[k], ("key %d is not already taken"):format(k))
    seen[k] = true
  end
end)

H.test("macro-timing: out-of-range and junk fold rather than erroring", function()
  -- The speed is read from a byte, and the game masks it. A caller passing 16
  -- or 255 must get the folded answer, not nil -- this runs every frame and
  -- must not be able to throw.
  H.assert.eq(MT.key(16), MT.key(0), "speed wraps at 16, as the game masks it")
  H.assert.eq(MT.key(255), MT.key(15), "and a full byte folds too")
  H.assert.eq(MT.key(nil), 0, "junk is no claim, not a crash")
  H.assert.eq(MT.speed_of(0), nil, "the reserved key decodes to nothing")
  H.assert.eq(MT.speed_of(nil), nil, "and so does junk")
end)

H.test("macro-timing: an unkeyed take cannot disagree with anything", function()
  -- Every macro recorded before this field existed loads with key 0. Reporting
  -- those as mistimed would make the warning noise, and a warning that is
  -- always on is a warning nobody reads.
  H.assert.eq(MT.describe(0, MT.key(3)), nil, "an unkeyed take says nothing")
  H.assert.eq(MT.describe(MT.key(3), 0), nil, "and neither does an unknown machine")
  H.assert.eq(MT.describe(nil, nil), nil, "nor two absences")
end)

H.test("macro-timing: a real disagreement is described, with both speeds", function()
  local msg = MT.describe(MT.key(0), MT.key(3))
  H.assert.ok(msg ~= nil, "a genuine mismatch produces a message")
  H.assert.ok(msg:find("0", 1, true) and msg:find("3", 1, true),
    "and names both speeds rather than just complaining")
  -- Matching speeds are silent. Without this the message could be produced
  -- unconditionally and every check above would still pass.
  H.assert.eq(MT.describe(MT.key(3), MT.key(3)), nil, "matching speeds say nothing")
end)
