--[[
  The lean core (scripts/reactive.lua) proven against the SAME delta
  contract as RxLua -- equivalence, not similarity -- plus a few cases
  covering what the lean core adds over the RxLua usage: error isolation,
  teardown, and combineLatest.
]]

local H = require("harness")
local contract = require("delta_contract")
local eq, ok = H.assert.eq, H.assert.ok

local Reactive = require("./scripts/reactive")

-- Same contract, lean adapter.
contract.run(H, "reactive", {
  producer = function() return Reactive.Stream.new(100) end,
  push = function(p, tbl) p(tbl) end, -- Streams are callable == push
  delta = function(p, key) return Reactive.delta(p, key) end,
})

-- ── lean-core additions ────────────────────────────────────────────────

H.test("reactive: Signal holds value and fires on subscribe", function()
  local s = Reactive.Signal.new(42)
  local seen
  s:subscribe(function(v) seen = v end)
  eq(seen, 42)
  eq(s:get(), 42)
  s:set(7)
  eq(s:get(), 7)
  eq(seen, 7)
end)

H.test("reactive: subscribe returns a working teardown", function()
  local s = Reactive.Signal.new(0)
  local hits = 0
  local unsub = s:subscribe(function() hits = hits + 1 end) -- immediate: 1
  s:set(1) -- 2
  unsub()
  s:set(2) -- ignored
  eq(hits, 2)
end)

H.test("reactive: a throwing subscriber is isolated, siblings still run", function()
  local default = Reactive.on_error
  local captured = 0
  Reactive.on_error = function() captured = captured + 1 end

  local s = Reactive.Signal.new(0)
  s:subscribe(function() error("boom") end)
  local reached = false
  s:subscribe(function() reached = true end)
  reached = false -- isolate the set() emit from the fire-on-subscribe
  local before = captured
  s:set(1)
  ok(reached, "sibling ran despite the other subscriber throwing")
  ok(captured > before, "error was caught and routed, not propagated")

  Reactive.on_error = default
end)

H.test("reactive: combineLatest recomputes when either input changes", function()
  local a = Reactive.Signal.new(1)
  local b = Reactive.Signal.new(2)
  local c = Reactive.combineLatest(a, b, function(x, y) return x + y end)
  eq(c:get(), 3)
  a:set(10)
  eq(c:get(), 12)
  b:set(5)
  eq(c:get(), 15)
end)

H.test("reactive: combineLatest models playerStateService's dash-attack combiner", function()
  -- Mirrors the migrated site: fire true only when dash is current and
  -- attack JUST started (current true, previous false).
  local dash = Reactive.Signal.new({ current = false })
  local attack = Reactive.Signal.new({ current = false, previous = false })
  local combiner = function(d, a)
    return d.current == true and a.current == true and a.previous == false
  end
  local out = Reactive.combineLatest(dash, attack, combiner)
  eq(out:get(), false) -- safe seed on empty-ish deltas
  dash:set({ current = true })
  attack:set({ current = true, previous = false }) -- dash-attack start
  eq(out:get(), true)
  attack:set({ current = true, previous = true }) -- still attacking, not a start
  eq(out:get(), false)
end)
