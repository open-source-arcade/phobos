--[[
  Spec for scripts/dev/anim-tagger.lua.

  Two failures that matter.

  Arming a hook on animation DATA. Four of Demitri's catalog entries have
  addresses inside animation blocks, because the catalog inferred "handler"
  from the label. An exec hook there never fires -- and a hook that never
  fires looks exactly like a move that never happened, so the conclusion would
  be "the annotation is wrong" when the truth is "the probe was never wired
  up". armable() has to drop them.

  Matching too eagerly. Handler names and block labels come from two
  independent annotation passes, so a near-match is precisely the thing that
  reads as confirmation while being wrong. Matching is exact-after-
  normalisation only.
]]

local H = require("harness")
local T = require("scripts.dev.anim-tagger")

H.test("anim tagger: handler names and block labels normalise to the same move", function()
  H.assert.eq(T.match("DE_ChaosFlare_Attempt", "LP_Chaos_Flare"), true,
    "strength prefix and _Attempt suffix are not part of the move")
  H.assert.eq(T.match("DE_ChaosFlare_Attempt", "ES_Chaos_Flare"), true)
  H.assert.eq(T.match("DE_BatSpin_Attempt", "Bat_Spin_Start"), true)
  H.assert.eq(T.match("DE_DemonCradle_Attempt", "MP_Demon_Cradle"), true)
  H.assert.eq(T.match("DE_SPCL_Taunt", "Taunt"), true)
end)

H.test("anim tagger: different moves do not match", function()
  H.assert.eq(T.match("DE_ChaosFlare_Attempt", "LP_Demon_Cradle"), false,
    "two real but different specials")
  H.assert.eq(T.match("DE_BatSpin_Attempt", "Demon_Billion_Start"), false)
  H.assert.eq(T.match("DE_Taunt_Attempt", "DE_idle"), false,
    "a move must not match the idle animation")
end)

H.test("anim tagger: a missing or unnameable side never matches", function()
  H.assert.eq(T.match(nil, "LP_Chaos_Flare"), false)
  H.assert.eq(T.match("DE_ChaosFlare_Attempt", nil), false)
  H.assert.eq(T.normalise("DE_"), nil, "a name that reduces to nothing is not a move")
  H.assert.eq(T.match("DE_", "DE_"), false,
    "two empty normalisations must not count as agreement")
end)

H.test("anim tagger: armable drops entries whose address is animation data", function()
  local blocks = {
    { addr = 0x12C362, frames = 12 },   -- DE_idle, 12 * 0x18 = 0x120 bytes
    { addr = 0x12C5AA, frames = 12 },
  }
  local entries = {
    { name = "DE_ChaosFlare_Attempt", address = 0x02FF7C },  -- real code
    { name = "DE_idle",               address = 0x12C362 },  -- data
    { name = "DE_walk_forward",       address = 0x12C5AA },  -- data
    { name = "DE_SPCL_BatSpin",       address = 0x03008C },  -- real code
  }
  local ok, dropped = T.armable(entries, blocks)
  H.assert.eq(#ok, 2, "only the code addresses are armable")
  H.assert.eq(#dropped, 2, "the data addresses are reported, not silently skipped")
  H.assert.eq(ok[1].name, "DE_ChaosFlare_Attempt")
  H.assert.eq(dropped[1].name, "DE_idle")
end)

H.test("anim tagger: an address INSIDE a block, not just at its start, is data", function()
  local blocks = { { addr = 0x12C362, frames = 12 } }
  local ok = T.armable({ { name = "x", address = 0x12C362 + 0x18 * 5 } }, blocks)
  H.assert.eq(#ok, 0, "mid-block addresses are data too")
end)

H.test("anim tagger: verdict reports disagreement rather than swallowing it", function()
  local v = T.verdict("DE_ChaosFlare_Attempt", "LP_Demon_Cradle", 3)
  H.assert.eq(v.agree, false, "a mismatch is a finding, not a dropped result")
  H.assert.eq(v.handler, "DE_ChaosFlare_Attempt", "raw names kept for a human to judge")
  H.assert.eq(v.label, "LP_Demon_Cradle")

  local ok = T.verdict("DE_BatSpin_Attempt", "Bat_Spin_Start", 2)
  H.assert.eq(ok.agree, true)
end)

H.test("anim tagger: a handler too long ago is not attributed", function()
  H.assert.eq(T.verdict("DE_ChaosFlare_Attempt", "LP_Chaos_Flare", 99), nil,
    "an old handler must not claim an unrelated later animation")
  H.assert.eq(T.verdict("DE_ChaosFlare_Attempt", "LP_Chaos_Flare", 5) ~= nil, true)
end)
