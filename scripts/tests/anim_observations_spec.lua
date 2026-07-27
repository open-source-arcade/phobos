--[[
  Spec for scripts/dev/anim-observations.lua.

  The failure that matters: treating "seen once" as confirmation. These
  observations exist to test a human's annotations, so the store has to keep
  enough evidence for the claim to be argued with -- counts, per-frame tallies
  and the raw input tallies, not just a boolean. A store that collapsed to
  "confirmed = true" on first sight would launder a guess into a fact.
]]

local H = require("harness")
local Obs = require("scripts.dev.anim-observations")

H.test("anim observations: accumulates counts, frames and inputs per label", function()
  local s = Obs.new()
  Obs.record(s, "5HP", 1, { ["P1 HP"] = true }, true)
  Obs.record(s, "5HP", 2, { ["P1 HP"] = true }, true)
  Obs.record(s, "5HP", 3, {}, false)
  local e = s.labels["5HP"]
  H.assert.eq(e.count, 3, "every observation counted")
  H.assert.eq(e.verified, 2, "verified counted separately from seen")
  H.assert.eq(e.frames["1"], 1)
  H.assert.eq(e.frames["3"], 1, "per-frame tally kept, not just the label")
  H.assert.eq(e.inputs["P1 HP"], 2, "raw input tally kept for arguing with")
end)

H.test("anim observations: unnamed pointers are recorded, not dropped", function()
  local s = Obs.new()
  Obs.record(s, nil, nil, {}, false, 0x17902E)
  Obs.record(s, nil, nil, {}, false, 0x17902E)
  H.assert.eq(s.unnamed["0x17902E"], 2,
    "the gaps in the map are the point, so they must survive")
  H.assert.eq(s.ticks, 2, "unnamed ticks still count as observed")
end)

H.test("anim observations: signature keeps inputs held for a share of the move", function()
  local s = Obs.new()
  -- HP held for the first 2 of 10 ticks: the button that CAUSED the move is
  -- released long before the move ends, so a high threshold would discard it.
  for i = 1, 10 do
    Obs.record(s, "5HP", i, i <= 2 and { ["P1 HP"] = true } or {}, true)
  end
  local sig = Obs.signature(s.labels["5HP"])
  H.assert.same(sig, { "P1 HP" }, "the causing input survives a short hold")
end)

H.test("anim observations: an input held only once in many is not a signature", function()
  local s = Obs.new()
  for i = 1, 100 do
    Obs.record(s, "DE_idle", 1, i == 7 and { ["P1 LP"] = true } or {}, true)
  end
  H.assert.same(Obs.signature(s.labels["DE_idle"]), {},
    "a single stray press does not become the move's signature")
end)

H.test("anim observations: summary is serialisable and keeps the evidence", function()
  local s = Obs.new()
  Obs.record(s, "5LK", 1, { ["P1 LK"] = true }, true)
  local sum = Obs.summary(s)
  H.assert.eq(sum.ticks, 1)
  H.assert.eq(sum.labels["5LK"].count, 1)
  H.assert.same(sum.labels["5LK"].signature, { "P1 LK" })
  H.assert.eq(sum.labels["5LK"].inputs["P1 LK"], 1,
    "raw counts survive into the file, not only the derived signature")
end)

H.test("anim observations: merge accumulates across sessions", function()
  local s = Obs.new()
  Obs.record(s, "5HP", 1, { ["P1 HP"] = true }, true)
  Obs.merge(s, {
    ticks = 5,
    labels = { ["5HP"] = { count = 4, verified = 3,
                           frames = { ["1"] = 4 }, inputs = { ["P1 HP"] = 4 } } },
    unnamed = { ["0x12FFFF"] = 2 },
  })
  local e = s.labels["5HP"]
  H.assert.eq(e.count, 5, "prior session folded in rather than overwritten")
  H.assert.eq(e.verified, 4)
  H.assert.eq(e.inputs["P1 HP"], 5)
  H.assert.eq(s.unnamed["0x12FFFF"], 2, "prior unnamed pointers survive too")
  H.assert.eq(s.ticks, 6)
end)

H.test("anim observations: merging junk is ignored rather than fatal", function()
  local s = Obs.new()
  Obs.record(s, "5HP", 1, {}, true)
  Obs.merge(s, nil)
  Obs.merge(s, "not a table")
  H.assert.eq(s.labels["5HP"].count, 1, "a missing or broken prior file is survivable")
end)
