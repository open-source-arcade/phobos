--[[
  Spec for scripts/state/evidence.lua.

  This module exists because of a specific, repeated failure in this project:
  a guess and a measurement get stored identically, and an hour later nobody
  can tell which is which. The tile page as a fixed 0x30000, the size byte
  read as flip, polled handlers taken for events, positions recorded off a
  frame that was not on screen -- all looked like data.

  So the properties worth pinning are not "does it store a number" but:
  nothing promotes without stated evidence, ROM is never overruled by
  observation, contradictions are kept rather than averaged away, and a
  rebuild cannot launder a refuted claim back into a plausible one.
]]

local H = require("harness")
local E = require("scripts.state.evidence")

H.test("evidence: a claim with no stated evidence is a guess", function()
  local c = E.new()
  H.assert.eq(c.level, E.TENTATIVE,
    "anything created without evidence starts as a guess, not as neutral")
  H.assert.eq(E.name(c.level), "TENTATIVE")
  H.assert.eq(c.sightings, 0)
end)

H.test("evidence: one sighting is OBSERVED, not MEASURED", function()
  local c = E.observe(E.new())
  H.assert.eq(c.level, E.OBSERVED,
    "seen once is real but could be a coincidence -- a mid-transition frame")
  H.assert.eq(c.sightings, 1)
end)

H.test("evidence: repetition promotes to MEASURED at the stated threshold", function()
  local c = E.new()
  for _ = 1, E.MEASURED_MIN - 1 do c = E.observe(c) end
  H.assert.eq(c.level, E.OBSERVED, "still short of the threshold")
  c = E.observe(c)
  H.assert.eq(c.level, E.MEASURED, "and promotes exactly when it is met")
  H.assert.eq(c.why ~= nil, true, "promotion states its reason, never silent")
end)

H.test("evidence: a contradiction blocks promotion rather than being averaged", function()
  local c = E.new()
  c = E.observe(c)            -- 1 agree
  c = E.observe(c, false)     -- 1 conflict
  for _ = 1, 5 do c = E.observe(c) end
  H.assert.eq(c.conflicts, 1, "the disagreement is remembered")
  H.assert.eq(c.level, E.OBSERVED,
    "a claim with a known contradiction never reaches MEASURED, however often "
    .. "it is then confirmed -- the conflict is the interesting part")
end)

H.test("evidence: sustained contradiction refutes", function()
  local c = E.new()
  c = E.observe(c, false)
  c = E.observe(c, false)
  H.assert.eq(c.level, E.REFUTED, "two contradictions and no support")
  H.assert.eq(c.why ~= nil, true, "and says why")
end)

H.test("evidence: ROM is not promoted by watching, nor demoted by it", function()
  local c = E.new(E.ROM, "program image")
  c = E.observe(c)
  H.assert.eq(c.level, E.ROM, "already the top; nothing above it")
  c = E.observe(c, false)
  H.assert.eq(c.level, E.ROM,
    "live data disagreeing with the program image is a fact about the READER")
  H.assert.eq(c.conflicts, 1, "but the disagreement is recorded, not ignored")
  H.assert.eq(c.why ~= nil, true, "and flagged for investigation")
end)

--[[ Reconciliation -- the property that makes regeneration safe.

  anim_names_from_rom.py --write rebuilds the whole table from ROM. Without
  this, every confirmation earned by play would be silently reset to false,
  and the tool everyone is told to re-run would be the thing that destroys
  the data.
]]
H.test("evidence: regenerating keeps confidence earned by play", function()
  local prior = E.new()
  for _ = 1, E.MEASURED_MIN do prior = E.observe(prior) end
  H.assert.eq(prior.level, E.MEASURED)

  local fresh = E.new(E.TENTATIVE, "rom")     -- what a rebuild produces
  local out = E.reconcile(fresh, prior)
  H.assert.eq(out.level, E.MEASURED,
    "a rebuild must not reset what play established")
  H.assert.eq(out.sightings, E.MEASURED_MIN, "and carries the evidence with it")
end)

H.test("evidence: regenerating cannot launder a refuted claim", function()
  local prior = E.new()
  prior = E.observe(prior, false)
  prior = E.observe(prior, false)
  H.assert.eq(prior.level, E.REFUTED)

  local out = E.reconcile(E.new(E.TENTATIVE, "rom"), prior)
  H.assert.eq(out.level, E.REFUTED,
    "known-false must not become merely-unproven just because it was rebuilt")
end)

H.test("evidence: a stronger fresh claim wins over a weaker prior", function()
  local prior = E.observe(E.new())            -- OBSERVED
  local out = E.reconcile(E.new(E.ROM, "program image"), prior)
  H.assert.eq(out.level, E.ROM,
    "decoding it from ROM beats having watched it")
end)

H.test("evidence: reconcile with no prior is the fresh claim", function()
  local out = E.reconcile(E.new(E.ROM, "rom"), nil)
  H.assert.eq(out.level, E.ROM)
end)

H.test("evidence: every level has a distinct colour and a name", function()
  local seen = {}
  for lvl = 0, 4 do
    local n = E.name(lvl)
    H.assert.eq(n ~= "UNKNOWN", true, ("level %d is named"):format(lvl))
    local c = E.colour(lvl)
    local key = table.concat(c, ",")
    H.assert.eq(seen[key], nil,
      "levels must be visually distinguishable without a legend")
    seen[key] = true
  end
end)

H.test("evidence: describe surfaces the counts, not just the level", function()
  local c = E.new()
  c = E.observe(c) c = E.observe(c) c = E.observe(c)
  H.assert.eq(E.describe(c):find("MEASURED") ~= nil, true)
  H.assert.eq(E.describe(c):find("3x") ~= nil, true, "how much evidence, not just how strong")

  local d = E.observe(E.new(E.ROM), false)
  H.assert.eq(E.describe(d):find("conflict") ~= nil, true,
    "a ROM claim under dispute must say so on its face")
end)
