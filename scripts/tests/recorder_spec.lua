--[[
  Guards the pure half of scripts/dev/recorder.lua -- the coverage arithmetic.

  `coverage()` is the recorder's whole claim about itself: samples recorded
  versus the distance the GAME'S OWN tick counter travelled. It is the oracle
  because a recorder whose bookkeeping had come unstuck would still emit a
  tidy, strictly-increasing sequence, which is precisely what makes that
  failure invisible.

  The case worth pinning is the WRAP. LOGICAL_FRAME_COUNTER is a byte and rolls
  over at 256, roughly every 4.3 seconds at speed 0 and faster at turbo -- so
  any recording longer than a few seconds crosses it. Computing the span with
  plain subtraction gives a large negative number there, which would either
  fail every coverage check on long runs or, worse, be papered over with an
  abs() that hides a genuine desync.

  Off-emulator: Recorder.open touches no emulator globals, and Tape.open is
  already exercised without FBNeo (tape_spec.lua).
]]

local H = require("harness")
local eq = H.assert.eq

local Recorder = require("scripts.dev.recorder")

local function rec_with(first, last, n)
  local r = Recorder.open({ base = 0xFF8800, name = "spec" })
  r.first_tick, r.last_tick = first, last
  r.rows = {}
  for i = 1, n do r.rows[i] = {} end
  return r
end

H.test("recorder: coverage counts an ordinary span inclusively", function()
  -- Ticks 90..149 is 60 ticks, not 59: both ends were sampled.
  local n, expected = rec_with(90, 149, 60):coverage()
  eq(n, 60)
  eq(expected, 60)
end)

H.test("recorder: coverage handles the byte counter wrapping at 256", function()
  -- 250 -> 9 is 16 ticks forward, not -241. A recording that crosses the wrap
  -- is the normal case, not an edge case: the counter rolls over every ~4.3
  -- seconds at speed 0.
  local n, expected = rec_with(250, 9, 16):coverage()
  eq(n, 16)
  eq(expected, 16)
end)

H.test("recorder: a single sample spans one tick", function()
  local n, expected = rec_with(7, 7, 1):coverage()
  eq(n, 1)
  eq(expected, 1)
end)

H.test("recorder: coverage reports no expectation before anything was sampled", function()
  -- nil rather than 0: "nothing recorded yet" and "recorded nothing across a
  -- real span" are different states, and only the second is a failure.
  local n, expected = rec_with(nil, nil, 0):coverage()
  eq(n, 0)
  eq(expected, nil)
end)

H.test("recorder: a short recording is detectable", function()
  -- The failure the whole design exists to catch: the counter moved 85 ticks
  -- and only 64 samples exist. This is the shipped C++ recorder's measured
  -- behaviour at turbo, expressed as a test that would fail.
  local n, expected = rec_with(0, 84, 64):coverage()
  eq(n, 64)
  eq(expected, 85)
  H.assert.ok(n ~= expected, "64 samples over an 85-tick span is a coverage FAILURE")
end)
