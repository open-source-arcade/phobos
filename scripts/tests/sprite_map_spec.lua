--[[
  Spec for scripts/state/sprite-map.lua.

  The failure that matters: promoting a scenery palette into the
  character's group. Scenery that happens not to move during a short
  sample looks exactly like a sprite that tracks the animation, and a
  table built over it would be confidently wrong -- so consistency alone
  is not enough, there has to be enough evidence behind it.
]]

local H = require("harness")
local SM = require("scripts.state.sprite-map")

local function obs(anim, pal_tiles) return { anim = anim, pal_tiles = pal_tiles } end

H.test("sprite map: finds palettes whose tiles track the animation", function()
  local o = {}
  for i = 1, 10 do
    -- Each animation observed TWICE. Scenery changes between the two
    -- observations while the animation holds -- which is what makes it
    -- ambiguous, and what a single observation per animation could never
    -- reveal.
    o[#o + 1] = obs(0x100 + i, { [1] = "a" .. i, [22] = "b" .. i, [7] = "sc" .. i })
    o[#o + 1] = obs(0x100 + i, { [1] = "a" .. i, [22] = "b" .. i, [7] = "sc" .. (i + 99) })
  end
  local group, report = SM.discover_group(o)
  H.assert.same(group, { 1, 22 }, "both tracking palettes found, scenery excluded")
  local by = {}
  for _, r in ipairs(report) do by[r.pal] = r end
  H.assert.eq(by[7].functional, false, "the independent palette is not functional")
  H.assert.ok(by[7].ambiguous > 0, "and its ambiguity is reported")
end)

H.test("sprite map: excludes a palette that never varies", function()
  -- The weakness the fixtures above exposed: consistency alone is not
  -- evidence of belonging to the sprite.
  local o = {}
  for i = 1, 10 do o[#o + 1] = obs(i, { [3] = "always-the-same" }) end
  local group, report = SM.discover_group(o)
  H.assert.same(group, {}, "a constant palette carries no animation information")
  H.assert.eq(report[1].distinct, 1, "and its single distinct set is reported")
end)

H.test("sprite map: refuses a palette with too little evidence", function()
  -- Two observations of a static background look perfectly consistent.
  -- Without a minimum, every such palette joins the group.
  local o = { obs(1, { [9] = "same" }), obs(2, { [9] = "same" }) }
  local group = SM.discover_group(o)
  H.assert.same(group, {}, "2 pointers is not enough evidence to promote a palette")
end)

H.test("sprite map: builds a table keyed by animation", function()
  local o = {}
  -- Palette 5 never changes: a constant function of the animation, which
  -- passes an ambiguity test but says nothing about the character.
  for i = 1, 8 do o[#o + 1] = obs(0x200 + i, { [1] = "t" .. i, [5] = "junk" }) end
  local group = SM.discover_group(o)
  H.assert.same(group, { 1 }, "the constant palette is excluded from the group")
  local tbl, conflicts = SM.build_table(o, group)
  H.assert.eq(conflicts, 0, "no conflicts when the group is right")
  H.assert.eq(SM.size(tbl), 8, "one entry per animation")
  H.assert.ok(tbl[0x201].tiles:find("1=t1"), "entry carries its palette=tiles")
  H.assert.ok(not tbl[0x201].tiles:find("5="), "and excludes palettes outside the group")
end)

H.test("sprite map: conflicts are counted, not silently overwritten", function()
  -- Same animation, two different tile sets for an in-group palette.
  -- Overwriting would produce a plausible table that is quietly wrong.
  local o = {}
  for i = 1, 6 do o[#o + 1] = obs(0x300 + i, { [1] = "t" .. i }) end
  o[#o + 1] = obs(0x301, { [1] = "DIFFERENT" })
  local tbl, conflicts = SM.build_table(o, { 1 })
  H.assert.eq(conflicts, 1, "the conflict is counted")
  H.assert.eq(tbl[0x301].conflicted, true, "and marked on the entry")
end)

H.test("sprite map: an empty observation set yields nothing, not a crash", function()
  local group = SM.discover_group({})
  H.assert.same(group, {}, "no palettes")
  local tbl, conflicts = SM.build_table({}, {})
  H.assert.eq(SM.size(tbl), 0, "empty table")
  H.assert.eq(conflicts, 0, "no conflicts")
end)
