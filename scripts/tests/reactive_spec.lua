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

-- ── the distinct gate ──────────────────────────────────────────────────

H.test("reactive: set re-emits equal values by default", function()
  -- The DEFAULT, pinned deliberately. Turning the gate on globally would be
  -- silent and total for delta consumers -- see the next case.
  local s = Reactive.Signal.new(1)
  local hits = 0
  s:subscribe(function() hits = hits + 1 end) -- immediate: 1
  s:set(1); s:set(1); s:set(1)
  eq(hits, 4, "an ungated Signal fires on every set, equal or not")
end)

H.test("reactive: a distinct-by-default set() would kill every delta subject", function()
  -- The measurement behind the default. Reactive.delta REUSES one output
  -- table, so a delta Signal's value is the same identity forever: an `==`
  -- gate suppresses ALL emissions, not the redundant ones. Every tracker,
  -- both trainers and playerStateService read these.
  local st = Reactive.Stream.new(10)
  local d = Reactive.delta(st, "n")
  local identities, hits = {}, 0
  d:subscribe(function(v) hits = hits + 1; identities[tostring(v)] = true end)
  st({ n = 1 }); st({ n = 2 }); st({ n = 3 })
  eq(hits, 4, "delta emits on every push")
  local distinct_identities = 0
  for _ in pairs(identities) do distinct_identities = distinct_identities + 1 end
  eq(distinct_identities, 1, "all emissions carry ONE reused table identity")

  -- and the same signal gated would go silent after the seed
  local gated = Reactive.delta(st, "n"):distinct()
  local gated_hits = 0
  gated:subscribe(function() gated_hits = gated_hits + 1 end) -- immediate: 1
  st({ n = 4 }); st({ n = 5 })
  eq(gated_hits, 1, "gating a delta Signal silences it -- why the default is off")
end)

H.test("reactive: distinct() suppresses equal values but passes changes", function()
  local s = Reactive.Signal.new(1):distinct()
  local seen = {}
  s:subscribe(function(v) seen[#seen + 1] = v end) -- immediate: 1
  s:set(1); s:set(1) -- both suppressed
  s:set(2)           -- change
  s:set(2)           -- suppressed
  s:set(1)           -- change back
  H.assert.same(seen, { 1, 2, 1 })
end)

H.test("reactive: distinct treats nil as a value, not as absent", function()
  local s = Reactive.Signal.new(nil):distinct()
  local hits = 0
  s:subscribe(function() hits = hits + 1 end) -- immediate: 1
  s:set(nil)  -- equal to the seed -> suppressed
  eq(hits, 1, "nil -> nil is unchanged")
  s:set(false) -- nil ~= false: a real change, and not collapsible by and/or
  eq(hits, 2, "nil -> false is a change")
  s:set(nil)
  eq(hits, 3, "false -> nil is a change")
end)

H.test("reactive: distinct counts NaN as unchanged (deliberate Rx divergence)", function()
  -- Under Rx's ===, NaN ~= NaN and a signal parked on NaN re-fires forever --
  -- the exact redundant-work problem the gate exists to stop, arriving
  -- through the one value that defeats it.
  local nan = 0 / 0
  ok(nan ~= nan, "premise: NaN is not == to itself in Lua")
  local s = Reactive.Signal.new(nan):distinct()
  local hits = 0
  s:subscribe(function() hits = hits + 1 end) -- immediate: 1
  s:set(0 / 0); s:set(0 / 0)
  eq(hits, 1, "NaN -> NaN is suppressed")
  s:set(1)
  eq(hits, 2, "NaN -> a number still fires")
end)

H.test("reactive: a gated get() never returns a value nobody was told about", function()
  -- Custom equals calling two distinct tables equal: set() must keep the
  -- OLD one, or get() and the last emission disagree undetectably.
  local first = { id = "first" }
  local twin = { id = "twin" }
  local s = Reactive.Signal.new(first):distinct(function(a, b)
    return type(a) == "table" and type(b) == "table" -- "all tables are equal"
  end)
  local last_emitted
  s:subscribe(function(v) last_emitted = v end)
  s:set(twin) -- compares equal -> suppressed
  -- compared by .id, not identity: two distinct tables both render as `{}`,
  -- so an identity assertion fails with "expected {}, got {}" and tells the
  -- reader nothing about which one arrived.
  eq(s:get().id, "first", "get() still returns what was actually emitted")
  eq(last_emitted.id, "first")
  eq(s:get(), first, "and it is the same table, not a copy")
end)

H.test("reactive: Signal.new takes the gate as a constructor option", function()
  local a = Reactive.Signal.new(1, { distinct = true })
  local hits_a = 0
  a:subscribe(function() hits_a = hits_a + 1 end)
  a:set(1)
  eq(hits_a, 1, "{distinct=true} gates with same_value")

  local b = Reactive.Signal.new(1, { equals = function() return false end })
  local hits_b = 0
  b:subscribe(function() hits_b = hits_b + 1 end)
  b:set(1)
  eq(hits_b, 2, "{equals=} that never agrees never suppresses")
end)

H.test("reactive: delta owns its stream subscription, so it disposes too", function()
  -- delta was the one derived Signal with no self-disposal: state-events.lua
  -- keeps only the Signal and drops the unsub, so its stream subscription
  -- had no reachable teardown.
  local st = Reactive.Stream.new(10)
  local d = Reactive.delta(st, "n")
  eq(#st._subs, 1, "premise: delta is subscribed to the stream")
  d:dispose()
  eq(#st._subs, 0, "dispose() releases it without needing the second return")
  st({ n = 7 })
  eq(d:getValue().current, nil, "no longer recomputing")
end)

-- ── combineLatest: N-ary, and disposable ───────────────────────────────

H.test("reactive: combineLatest goes N-ary and keeps the 2-arg form working", function()
  local a, b, c = Reactive.Signal.new(1), Reactive.Signal.new(2), Reactive.Signal.new(3)
  local out = Reactive.combineLatest(a, b, c, function(x, y, z) return x + y + z end)
  eq(out:get(), 6)
  c:set(10)
  eq(out:get(), 13)
  a:set(100)
  eq(out:get(), 112, "every source is wired, not just the first two")
end)

H.test("reactive: combineLatest accepts an array of sources", function()
  local sigs = { Reactive.Signal.new(1), Reactive.Signal.new(2), Reactive.Signal.new(3) }
  local out = Reactive.combineLatest(sigs, function(x, y, z) return x * y * z end)
  eq(out:get(), 6)
  sigs[2]:set(5)
  eq(out:get(), 15)
end)

H.test("reactive: combineLatest's default combiner packs N values with an n", function()
  local a, b, c = Reactive.Signal.new("x"), Reactive.Signal.new(nil), Reactive.Signal.new("z")
  local out = Reactive.combineLatest(a, b, c)
  local v = out:get()
  eq(v[1], "x")
  eq(v[2], nil)
  eq(v[3], "z")
  eq(v.n, 3, "arity is carried explicitly -- a nil leaves a hole and #t lies")
end)

H.test("reactive: combineLatest disposes, releasing both upstream subscriptions", function()
  local a, b = Reactive.Signal.new(1), Reactive.Signal.new(2)
  local out, dispose = Reactive.combineLatest(a, b, function(x, y) return x + y end)
  local hits = 0
  out:subscribe(function() hits = hits + 1 end) -- immediate: 1
  a:set(10)
  eq(hits, 2)
  eq(#a._subs, 1, "premise: combineLatest is subscribed upstream")
  dispose()
  eq(#a._subs, 0, "the source subscription is released, not leaked")
  eq(#b._subs, 0, "BOTH are released -- the original discarded both teardowns")
  a:set(99); b:set(99)
  eq(hits, 2, "no recompute after dispose")
end)

H.test("reactive: combineLatest refuses a non-Signal source", function()
  local ok_call, err = pcall(function()
    Reactive.combineLatest(Reactive.Signal.new(1), { not_a = "signal" },
                           function() return 1 end)
  end)
  eq(ok_call, false, "a bad source is refused, not silently combined")
  ok(tostring(err):find("not a Signal", 1, true), "and says which argument")
end)

-- ── map / filter ───────────────────────────────────────────────────────

H.test("reactive: map derives a Signal and tracks its source", function()
  local src = Reactive.Signal.new(2)
  local doubled = Reactive.map(src, function(v) return v * 2 end)
  eq(doubled:get(), 4, "seeded from the source's current value")
  src:set(5)
  eq(doubled:get(), 10)
end)

H.test("reactive: map runs its function exactly once per source value", function()
  -- subscribe() fires immediately, so a naive map calls fn twice just to
  -- build the signal -- invisible for a pure fn, a double count for anything
  -- that tallies.
  local calls = 0
  local src = Reactive.Signal.new(1)
  local m = Reactive.map(src, function(v) calls = calls + 1; return v end)
  eq(calls, 1, "one call to seed")
  src:set(2)
  eq(calls, 2, "one call per subsequent change")
  eq(m:get(), 2)
end)

H.test("reactive: map disposes, releasing its upstream subscription", function()
  local src = Reactive.Signal.new(1)
  local m, dispose = Reactive.map(src, function(v) return v * 2 end)
  eq(#src._subs, 1, "premise: map is subscribed upstream")
  dispose()
  eq(#src._subs, 0)
  src:set(50)
  eq(m:get(), 2, "the derived signal is frozen at its last value")
end)

H.test("reactive: filter only emits values that pass", function()
  local src = Reactive.Signal.new(1)
  local evens = Reactive.filter(src, function(v) return v % 2 == 0 end)
  eq(evens:get(), nil, "the seed failed the predicate, so there is no value yet")
  local seen = {}
  evens:subscribe(function(v) seen[#seen + 1] = v end) -- immediate: nil, not appended
  src:set(3)
  eq(evens:get(), nil, "a rejected value is never held")
  src:set(4)
  eq(evens:get(), 4)
  src:set(5)
  eq(evens:get(), 4, "holds the last value that PASSED, not the latest source value")
  H.assert.same(seen, { 4 })
end)

H.test("reactive: filter preserves a passing `false` (no and/or collapse)", function()
  -- `pred(v) and v or nil` would turn a passing `false` into nil. These
  -- signals carry booleans constantly; delta names the same trap.
  --
  -- BOTH paths, because they are separate code: the SEED (filter built over
  -- a source already holding false) and the post-seed set. An earlier draft
  -- of this case only covered the second, and a deliberate and/or collapse
  -- planted in the seed line passed all 715 specs.
  local seeded_false = Reactive.filter(Reactive.Signal.new(false),
                                       function() return true end)
  eq(seeded_false:get(), false, "seed path: must be false, NOT nil")

  local src = Reactive.Signal.new(true)
  local f = Reactive.filter(src, function() return true end) -- everything passes
  src:set(false)
  eq(f:get(), false, "set path: must be false, NOT nil")
end)

H.test("reactive: filter disposes, releasing its upstream subscription", function()
  local src = Reactive.Signal.new(2)
  local f, dispose = Reactive.filter(src, function(v) return v % 2 == 0 end)
  eq(#src._subs, 1, "premise: filter is subscribed upstream")
  dispose()
  eq(#src._subs, 0)
  src:set(8)
  eq(f:get(), 2, "no longer tracking")
end)

H.test("reactive: map/filter/combineLatest compose, and :owns collapses the chain", function()
  local a, b = Reactive.Signal.new(1), Reactive.Signal.new(2)
  local sum = Reactive.combineLatest(a, b, function(x, y) return x + y end)
  local big = Reactive.filter(sum, function(v) return v > 5 end)
  local label = Reactive.map(big, function(v) return "sum=" .. tostring(v) end)
  eq(label:get(), "sum=nil", "seed: 3 fails the filter")
  a:set(10)
  eq(label:get(), "sum=12")

  -- one dispose for the whole chain: the tail owns the links
  label:owns(big):owns(sum)
  label:dispose()
  eq(#a._subs, 0, "combineLatest's upstream released via the chain")
  eq(#b._subs, 0)
  eq(#sum._subs, 0, "filter's subscription to combineLatest released")
  a:set(1000)
  eq(label:get(), "sum=12", "the whole chain is inert")
end)

H.test("reactive: dispose is idempotent and clears subscribers in place", function()
  local src = Reactive.Signal.new(1)
  local m, dispose = Reactive.map(src, function(v) return v end)
  local subs_table = m._subs
  local hits = 0
  m:subscribe(function() hits = hits + 1 end) -- immediate: 1
  dispose()
  dispose() -- must not throw or double-release
  eq(#subs_table, 0, "the SAME table the unsub closures captured was cleared")
  m:set(9)
  eq(hits, 1, "no subscribers left to fire")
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
