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

--[[ A verified entry must CITE something.

  This used to assert `verified == 0` for the whole catalogue, which was right
  while nothing could ever be verified and became wrong the moment
  breakpoint-verified.json existed -- it would have failed on the first real
  result, i.e. on success.

  The property actually worth pinning is the one that assertion was protecting:
  an entry may only be verified through the overlay, which stamps `evidence`
  (the log it came from). A `verified = true` typed straight into the generated
  file has no evidence field and is caught here -- and it would be lost at the
  next regeneration anyway, silently, which is the failure this guards.
]]
H.test("breakpoints: nothing is verified without evidence", function()
  local bare = {}
  for _, e in ipairs(BP.all()) do
    if e.verified and not e.evidence then bare[#bare + 1] = e.name end
  end
  eq(#bare, 0,
    "verified entries must carry evidence (came via breakpoint-verified.json); "
    .. "offenders: " .. table.concat(bare, ", "))
end)

H.test("breakpoints: a disproved entry is not silently absent", function()
  -- An address that was CHECKED AND FAILED must not look like one nobody
  -- checked. The generator carries `result` through for exactly that.
  for _, e in ipairs(BP.all()) do
    if e.result and e.result ~= "verified" then
      ok(e.verified ~= true,
        e.name .. " has result " .. tostring(e.result) .. " but verified = true")
    end
  end
  ok(true)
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

--[[ Arming by raw ADDRESS.

  MOVE_MOTION (scripts/state/input-checks.lua) carries handler addresses as
  NUMBERS, and several of them are not in this catalogue at all --
  LoadAttackAnimation (0x027EB8) has no character prefix, so gen_breakpoints.py
  never emits a row for it. Without this path a probe would have to reach past
  this module to memory.registerexec, which is the per-caller workaround the
  catalogue exists to prevent.
]]
H.test("breakpoints: at() maps an address back to its catalogue entry", function()
  local soul = BP.get("MO_SPCL_SoulFist")
  ok(soul ~= nil, "MO_SPCL_SoulFist must be catalogued")
  local found = BP.at(soul.address)
  ok(found ~= nil)
  eq(found.name, "MO_SPCL_SoulFist")
  -- And an address nobody named is a real answer, not an error.
  eq(BP.at(0x000002), nil, "an uncatalogued address must return nil, not raise")
end)

H.test("breakpoints: on() accepts a number and arms an uncatalogued address", function()
  reset_hooks()
  local LOAD_ATTACK_ANIM = 0x027EB8
  eq(BP.at(LOAD_ATTACK_ANIM), nil,
    "this test is only meaningful while 0x027EB8 is NOT catalogued")

  local fired = 0
  local okArm = BP.on(LOAD_ATTACK_ANIM, function() fired = fired + 1 end)
  ok(okArm, "arming by address must succeed")
  ok(hooks[LOAD_ATTACK_ANIM] ~= nil, "registerexec must have been called")
  ok(BP.is_armed(LOAD_ATTACK_ANIM))

  hooks[LOAD_ATTACK_ANIM]()
  eq(fired, 1, "the callback must actually run")

  -- The synthetic name is what a log line will show.
  local names = BP.armed_names()
  eq(#names, 1)
  eq(names[1], "0x027EB8")

  ok(BP.off(LOAD_ATTACK_ANIM))
  eq(hooks[LOAD_ATTACK_ANIM], nil, "off() by address must unregister")
  ok(not BP.is_armed(LOAD_ATTACK_ANIM))
end)

H.test("breakpoints: arming a CATALOGUED address by number uses its real name", function()
  reset_hooks()
  local soul = BP.get("MO_SPCL_SoulFist")
  ok(BP.on(soul.address, function() end))
  local names = BP.armed_names()
  eq(#names, 1)
  eq(names[1], "MO_SPCL_SoulFist",
    "a catalogued address armed by number must report its label, not 0x...")
  -- armed_names() sorts, and a mixed number/string key list would raise there.
  BP.on(0x027EB8, function() end)
  local mixed = BP.armed_names()
  eq(#mixed, 2, "a mixed catalogued/uncatalogued armed set must sort, not raise")
  BP.disarm_all()
  eq(#BP.armed_names(), 0)
end)
