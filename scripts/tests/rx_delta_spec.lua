--[[
  Equivalence spec for scripts/rx-delta.lua against the CURRENT RxLua impl.

  Pins the observable behavior of pluckDeltaSubject so the future lean core
  (Signal/Stream/delta) can be proven to match before any consumer switches
  over. rx-delta references a bare global `Rx` (FBNeo sets this up), so we
  provide it here.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

Rx = require("./scripts/rx-lua/rx") -- luacheck: ignore (intentional global, mirrors FBNeo)
local RxDelta = require("./scripts/rx-delta")

local function producer()
  return Rx.ReplaySubject.create(100)
end

H.test("empty buffer -> delta has neither current nor previous", function()
  local d = RxDelta.pluckDeltaSubject(producer(), "x")
  local v = d:getValue()
  eq(v.current, nil, "current nil on empty")
  eq(v.previous, nil, "previous nil on empty")
end)

H.test("one push -> current set, previous still nil", function()
  local p = producer()
  local d = RxDelta.pluckDeltaSubject(p, "x")
  p({ x = 5, frame = 1 }) -- Subjects are callable == onNext
  local v = d:getValue()
  eq(v.current, 5)
  eq(v.previous, nil)
end)

H.test("two pushes -> current=latest, previous=prior", function()
  local p = producer()
  local d = RxDelta.pluckDeltaSubject(p, "x")
  p({ x = 5 })
  p({ x = 8 })
  local v = d:getValue()
  eq(v.current, 8)
  eq(v.previous, 5)
end)

H.test("carries cycle/frame/tick from the current entry", function()
  local p = producer()
  local d = RxDelta.pluckDeltaSubject(p, "x")
  p({ x = 1, cycle = 10, frame = 20, tick = 30 })
  local v = d:getValue()
  eq(v.cycle, 10)
  eq(v.frame, 20)
  eq(v.tick, 30)
end)

H.test("subscribe fires immediately with the current delta (BehaviorSubject)", function()
  local p = producer()
  p({ x = 7 })
  local d = RxDelta.pluckDeltaSubject(p, "x")
  local seen
  d:subscribe(function(val) seen = val end)
  ok(seen ~= nil, "subscribe should fire immediately")
  eq(seen.current, 7)
end)

H.test("delta updates live as the producer pushes", function()
  local p = producer()
  local d = RxDelta.pluckDeltaSubject(p, "hp")
  local last
  d:subscribe(function(val) last = val end)
  p({ hp = 100 })
  p({ hp = 90 })
  eq(last.current, 90)
  eq(last.previous, 100)
end)

H.test("rejects a non-ReplaySubject producer", function()
  local safe = pcall(function() RxDelta.pluckDeltaSubject({}, "x") end)
  eq(safe, false, "should error on non-ReplaySubject")
end)

H.test("rejects a non-string key", function()
  local safe = pcall(function() RxDelta.pluckDeltaSubject(producer(), 123) end)
  eq(safe, false, "should error on non-string key")
end)
