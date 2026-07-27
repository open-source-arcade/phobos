--[[
  The lean core (scripts/reactive.lua) proven against the SAME delta
  contract as RxLua -- equivalence, not similarity -- plus a few cases
  covering what the lean core adds over the RxLua usage: error isolation,
  teardown, and combineLatest.
]]

local H = require("harness")
local contract = require("delta_contract")
local eq, ok = H.assert.eq, H.assert.ok

local Reactive = require("scripts.core.reactive")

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

H.test("reactive: Stream:at reads the last N values in order", function()
  local s = Reactive.Stream.new(3)
  s({ n = 1 }); s({ n = 2 }); s({ n = 3 })
  eq(s:at(0).n, 3)
  eq(s:at(1).n, 2)
  eq(s:at(2).n, 1)
  eq(s:at(3), nil) -- past what's stored
end)

H.test("reactive: ring wraps without losing current/previous", function()
  local s = Reactive.Stream.new(3) -- tiny cap forces wraparound
  local d = Reactive.delta(s, "n")
  for i = 1, 10 do s({ n = i }) end -- 10 pushes into a 3-slot ring
  local v = d:getValue()
  eq(v.current, 10)
  eq(v.previous, 9)
end)

H.test("reactive: delta preserves a `false` previous (no and/or collapse)", function()
  local s = Reactive.Stream.new(4)
  local d = Reactive.delta(s, "flag")
  s({ flag = false })
  s({ flag = true })
  local v = d:getValue()
  eq(v.current, true)
  eq(v.previous, false) -- must be false, NOT nil
end)

H.test("reactive: identical subscriber errors are deduped, not spammed", function()
  local printed = {}
  local realprint = print
  print = function(m) printed[#printed + 1] = m end
  local prev_counts = Reactive.error_counts
  Reactive.error_counts = {}
  local s = Reactive.Signal.new(0)
  s:subscribe(function() error("boom-dedupe") end)  -- fires once on subscribe
  for _ = 1, 20 do s:set(1) end                      -- and 20 more times
  print = realprint
  local first, repeats = 0, 0
  for _, m in ipairs(printed) do
    if m:find("subscriber error: ", 1, true) then first = first + 1 end
    if m:find("subscriber error x", 1, true) then repeats = repeats + 1 end
  end
  eq(first, 1, "the full error prints exactly once")
  ok(repeats >= 1 and repeats <= 3, "repeats collapse to occasional counted lines")
  local n = 0
  for _, c in pairs(Reactive.error_counts) do n = n + c end
  eq(n, 21, "every occurrence is still counted")
  Reactive.error_counts = prev_counts
end)

H.test("reactive: capture_tracebacks attaches a stack to the error", function()
  local caught
  local prev_handler, prev_counts = Reactive.on_error, Reactive.error_counts
  Reactive.on_error = function(err) caught = err end
  Reactive.error_counts = {}
  Reactive.capture_tracebacks = true
  local s = Reactive.Signal.new(0)
  s:subscribe(function() error("boom-traced") end)
  Reactive.capture_tracebacks = false
  Reactive.on_error, Reactive.error_counts = prev_handler, prev_counts
  ok(caught and caught:find("boom-traced", 1, true), "error text present")
  ok(caught and caught:find("stack traceback", 1, true),
     "traceback attached when capture is on")
end)
