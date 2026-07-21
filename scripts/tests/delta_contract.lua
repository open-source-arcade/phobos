--[[
  Shared behavioral contract for "delta of a buffered stream, by key".

  Run against BOTH RxLua's pluckDeltaSubject and the lean core's
  Reactive.delta with the identical assertions, so equivalence is proven
  rather than asserted. An adapter abstracts the two impls:

    adapter = {
      producer = function() -> a pushable buffered stream,
      push     = function(p, tbl) -> push tbl onto the stream,
      delta    = function(streamOrJunk, key) -> delta obj (:getValue()/:subscribe()),
    }
]]

local M = {}

function M.run(H, label, a)
  local eq, ok = H.assert.eq, H.assert.ok
  local function name(s) return label .. ": " .. s end

  H.test(name("empty buffer -> no current/previous"), function()
    local d = a.delta(a.producer(), "x")
    eq(d:getValue().current, nil)
    eq(d:getValue().previous, nil)
  end)

  H.test(name("one push -> current set, previous nil"), function()
    local p = a.producer()
    local d = a.delta(p, "x")
    a.push(p, { x = 5, frame = 1 })
    local v = d:getValue()
    eq(v.current, 5)
    eq(v.previous, nil)
    eq(v.frame, 1)
  end)

  H.test(name("two pushes -> current=latest, previous=prior"), function()
    local p = a.producer()
    local d = a.delta(p, "x")
    a.push(p, { x = 5 })
    a.push(p, { x = 8 })
    local v = d:getValue()
    eq(v.current, 8)
    eq(v.previous, 5)
  end)

  H.test(name("carries cycle/frame/tick from the current entry"), function()
    local p = a.producer()
    local d = a.delta(p, "x")
    a.push(p, { x = 1, cycle = 10, frame = 20, tick = 30 })
    local v = d:getValue()
    eq(v.cycle, 10)
    eq(v.frame, 20)
    eq(v.tick, 30)
  end)

  H.test(name("delta created after a push seeds from current buffer"), function()
    local p = a.producer()
    a.push(p, { x = 7 })
    local d = a.delta(p, "x")
    eq(d:getValue().current, 7)
  end)

  H.test(name("subscribe fires immediately with the current delta"), function()
    local p = a.producer()
    a.push(p, { x = 7 })
    local d = a.delta(p, "x")
    local seen
    d:subscribe(function(val) seen = val end)
    ok(seen ~= nil, "subscribe should fire immediately")
    eq(seen.current, 7)
  end)

  H.test(name("delta updates live as the producer pushes"), function()
    local p = a.producer()
    local d = a.delta(p, "hp")
    local last
    d:subscribe(function(val) last = val end)
    a.push(p, { hp = 100 })
    a.push(p, { hp = 90 })
    eq(last.current, 90)
    eq(last.previous, 100)
  end)

  H.test(name("rejects a non-stream producer"), function()
    eq(pcall(function() a.delta({}, "x") end), false)
  end)

  H.test(name("rejects a non-string key"), function()
    eq(pcall(function() a.delta(a.producer(), 123) end), false)
  end)
end

return M
