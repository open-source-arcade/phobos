--[[
  Guards scripts/core/breakpoints.lua -- the filter/arm/toggle layer over the
  generated breakpoint catalogue.

  The behaviours worth pinning down are the ones that would silently mislead:
  a filter that leaks another character's entries, and a disarm that doesn't
  actually unregister (leaving a hook firing after off() would look like the
  address was wrong rather than the API).
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

-- Stub memory.registerexec before requiring the module under test. Records the
-- live registration per address; nil means unregistered, matching how
-- vsav-character-quirks.lua unhooks.
--
-- Only registerexec is replaced -- `memory` is a shared global and every spec
-- in the suite is required before any test body runs, so assigning a fresh
-- table here would delete whatever other specs installed (it did: it removed
-- memory.readbyte and broke utilities_character_spec's get_character tests).
local hooks
local function reset_hooks()
  hooks = {}
  memory = memory or {}
  memory.registerexec = function(addr, fn) hooks[addr] = fn end
end
reset_hooks()

local BP = require("scripts.core.breakpoints")
local Catalog = require("scripts.state.breakpoint-catalog")

H.test("breakpoints: catalogue loaded and non-empty", function()
  ok(#BP.all() > 0)
  eq(#BP.all(), Catalog.meta.count, "meta.count must match the real entry count")
end)

H.test("breakpoints: every entry is generated unverified", function()
  -- The whole catalogue is inferred from labels. If something ships as
  -- verified without a live confirmation, that distinction is gone.
  local verified = 0
  for _, e in ipairs(BP.all()) do
    if e.verified then verified = verified + 1 end
  end
  eq(verified, 0, "generated entries must all be verified = false")
end)

H.test("breakpoints: find filters by character and does not leak others", function()
  local mo = BP.find{char = "MO"}
  ok(#mo > 0)
  for _, e in ipairs(mo) do eq(e.char, "MO") end
end)

H.test("breakpoints: find ANDs its filters together", function()
  local attempts = BP.find{char = "MO", kind = "attempt"}
  ok(#attempts > 0)
  for _, e in ipairs(attempts) do
    eq(e.char, "MO")
    eq(e.kind, "attempt")
  end
  -- narrower than filtering on character alone
  ok(#attempts <= #BP.find{char = "MO"})
end)

H.test("breakpoints: name filter is a literal substring, not a pattern", function()
  -- Labels contain '.' and '-' (e.g. AN_P.Salvation-L2_Attempt). Treating the
  -- needle as a pattern would make '.' match any character and quietly return
  -- the wrong rows.
  local dotted = BP.find{name = "P.Salvation"}
  for _, e in ipairs(dotted) do
    ok(string.find(e.name, "P.Salvation", 1, true) ~= nil)
  end
  eq(#BP.find{name = "PxSalvation"}, 0, "'.' must not match an arbitrary char")
end)

H.test("breakpoints: on() registers, off() actually unregisters", function()
  reset_hooks()
  local entry = BP.find{char = "MO", kind = "attempt"}[1]
  ok(entry ~= nil)

  ok(BP.on(entry.name, function() end))
  ok(hooks[entry.address] ~= nil, "expected a live registration")
  ok(BP.is_armed(entry.name))

  ok(BP.off(entry.name))
  eq(hooks[entry.address], nil, "off() must clear the registration, not just forget it")
  ok(not BP.is_armed(entry.name))
end)

H.test("breakpoints: the callback receives its own entry", function()
  reset_hooks()
  local entry = BP.find{char = "MO", kind = "attempt"}[1]
  local got
  BP.on(entry.name, function(e) got = e end)
  hooks[entry.address]()          -- simulate the hook firing
  eq(got.name, entry.name)
  BP.off(entry.name)
end)

H.test("breakpoints: unknown name fails loudly rather than silently", function()
  local okd, err = BP.on("NO_SUCH_LABEL", function() end)
  ok(not okd)
  ok(err ~= nil and string.find(err, "NO_SUCH_LABEL", 1, true) ~= nil)
end)

H.test("breakpoints: on() rejects a missing callback", function()
  local entry = BP.all()[1]
  local okd, err = BP.on(entry.name, nil)
  ok(not okd)
  ok(err ~= nil)
end)

H.test("breakpoints: toggle flips both ways", function()
  reset_hooks()
  local entry = BP.all()[1]
  eq(BP.toggle(entry.name, function() end), true, "first toggle arms")
  ok(BP.is_armed(entry.name))
  eq(BP.toggle(entry.name), false, "second toggle disarms")
  ok(not BP.is_armed(entry.name))
  eq(hooks[entry.address], nil)
end)

H.test("breakpoints: arm/disarm a filtered group, and disarm_all clears state", function()
  reset_hooks()
  local group = BP.find{char = "MO", kind = "attempt"}
  local n = BP.arm(group, function() end)
  eq(n, #group)
  eq(#BP.armed_names(), #group)

  local cleared = BP.disarm_all()
  eq(cleared, #group)
  eq(#BP.armed_names(), 0)
  for _, e in ipairs(group) do
    eq(hooks[e.address], nil, "disarm_all must unregister every hook")
  end
end)

H.test("breakpoints: known Morrigan variant pair are distinct addresses", function()
  -- These two are the live test that decides whether the _Attempt table is
  -- indexed per move or per move VARIANT. They must at least be separate
  -- addresses for that experiment to mean anything.
  local ground = BP.get("MO_SoulFist_Attempt")
  local air = BP.get("MO_SPCL_SoulFist_Air_Attempt")
  ok(ground ~= nil and air ~= nil)
  ok(ground.address ~= air.address, "ground and air Soul Fist must be distinct entries")
end)
