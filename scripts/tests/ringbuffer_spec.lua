-- Behavior spec for scripts/ringbuffer.lua (pure module, no host deps).
-- First spec: proves the off-emulator harness works end to end.

local H = require("harness")
local eq, same = H.assert.eq, H.assert.same
local RingBuffer = require("./scripts/core/ringbuffer")

H.test("push appends while below capacity", function()
  local b = {}
  RingBuffer.push(b, 3, "a")
  RingBuffer.push(b, 3, "b")
  same(b, { "a", "b" })
end)

H.test("push fills exactly to capacity", function()
  local b = {}
  RingBuffer.push(b, 3, "a")
  RingBuffer.push(b, 3, "b")
  RingBuffer.push(b, 3, "c")
  same(b, { "a", "b", "c" })
  eq(#b, 3)
end)

H.test("push evicts the oldest (FIFO) once at capacity", function()
  local b = {}
  for _, v in ipairs({ "a", "b", "c", "d" }) do
    RingBuffer.push(b, 3, v)
  end
  same(b, { "b", "c", "d" })
  eq(#b, 3)
end)

H.test("capacity 1 keeps only the latest value", function()
  local b = {}
  RingBuffer.push(b, 1, "x")
  RingBuffer.push(b, 1, "y")
  same(b, { "y" })
end)

H.test("an already-over-capacity buffer shrinks by one per push", function()
  -- Documents the actual contract: push evicts ONE per call, it does not
  -- hard-truncate down to `capacity`.
  local b = { 1, 2, 3, 4, 5 } -- length 5, capacity 3
  RingBuffer.push(b, 3, 6)
  same(b, { 2, 3, 4, 5, 6 })
end)
