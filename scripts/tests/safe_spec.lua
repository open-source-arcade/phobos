--[[
  scripts/safe.lua -- per-frame hook error isolation.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok
local Safe = require("./scripts/core/safe")

H.test("safe: returns fn's first result on success", function()
  eq(Safe.call("t", function() return 42 end), 42)
  eq(Safe.call("t", function(a, b) return a + b end, 3, 4), 7)
end)

H.test("safe: catches a throw and returns nil", function()
  Safe.reset()
  eq(Safe.call("boom", function() error("nope") end), nil)
end)

H.test("safe: a throwing call does not stop the next (isolation)", function()
  Safe.reset()
  local reached = false
  Safe.call("a", function() error("x") end)
  Safe.call("b", function() reached = true end)
  ok(reached, "second call ran despite the first throwing")
end)

H.test("safe: a repeated error logs only once (no 60fps spam)", function()
  Safe.reset()
  local boom = function() error("boom", 0) end -- level 0 -> identical message
  local orig_print = print
  local count = 0
  print = function() count = count + 1 end
  Safe.call("dup", boom)
  Safe.call("dup", boom)
  Safe.call("dup", boom)
  print = orig_print
  eq(count, 1) -- three identical errors, one log line
end)
