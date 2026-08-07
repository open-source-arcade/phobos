-- Behavior spec for scripts/core/binding-contract.lua (pure module, no host deps).
--
-- WHAT THIS IS GUARDING. The contract's whole job is to REFUSE a wrong
-- candidate. A judge that accepts everything would pass a live probe silently
-- and turn a guess into a "verified" binding, which is the exact failure this
-- repo keeps paying for. So the cases below are weighted towards rejection,
-- and every rejection asserts the REASON, not just `ok == false` -- a judge
-- that rejects everything for the wrong reason is equally useless and would
-- otherwise pass this file.
--
-- RUN IT:   lua scripts/tests/run.lua
-- PASS:     every case below green; the suite total rises by 21.

local H = require("harness")
local eq = H.assert.eq
local Contract = require("scripts.core.binding-contract")

local function series(n, start, step, mod)
  local out, v = {}, start
  for _ = 1, n do
    out[#out + 1] = v % (mod or 256)
    v = v + step
  end
  return out
end

-- ---------------------------------------------------------------------
-- accepts a true counter
-- ---------------------------------------------------------------------

H.test("accepts a byte advancing +1 every step", function()
  local r = Contract.step_counter{ samples = series(200, 0, 1), min_samples = 120 }
  eq(r.ok, true)
  eq(r.reason, "accept")
  eq(r.rate, 1)
  eq(r.exceptions, 0)
end)

H.test("a byte counter's 0xFF -> 0x00 wrap is +1, not an exception", function()
  -- Starting at 200 with 200 samples crosses the wrap boundary several
  -- times. Without modular differencing each wrap reads as -255 and the
  -- counter is rejected as erratic roughly once every 256 samples -- a bug
  -- that only shows up in long captures, which is the worst kind.
  local r = Contract.step_counter{ samples = series(200, 200, 1), min_samples = 120 }
  eq(r.ok, true)
  eq(r.exceptions, 0)
  eq(r.rate, 1)
end)

H.test("accepts a counter advancing +2 every step and reports the rate", function()
  local r = Contract.step_counter{ samples = series(200, 0, 2), min_samples = 120 }
  eq(r.ok, true)
  eq(r.rate, 2)
end)

H.test("a word-width counter wraps at 65536, not 256", function()
  local r = Contract.step_counter{
    samples = series(200, 65500, 1, 65536), width = 2, min_samples = 120,
  }
  eq(r.ok, true)
  eq(r.exceptions, 0)
end)

-- ---------------------------------------------------------------------
-- refuses the plausible wrong answers
-- ---------------------------------------------------------------------

H.test("REFUSES a byte that increments on every step but one", function()
  -- The headline decoy. In a 30-sample capture this is indistinguishable
  -- from a real counter; over 200 it is not. One stall is a rejection.
  local s = series(200, 0, 1)
  for i = 150, #s do s[i] = (s[i] - 1) % 256 end   -- one stall at i=150
  local r = Contract.step_counter{ samples = s, min_samples = 120 }
  eq(r.ok, false)
  eq(r.reason, "erratic")
  eq(r.exceptions, 1)
  eq(r.rate, 1)          -- still reports the dominant delta, for diagnosis
end)

H.test("REFUSES a byte that stalls on 1 step in 4", function()
  local s, v = {}, 0
  for i = 1, 200 do
    s[i] = v % 256
    if i % 4 ~= 0 then v = v + 1 end
  end
  local r = Contract.step_counter{ samples = s, min_samples = 120 }
  eq(r.ok, false)
  eq(r.reason, "erratic")
end)

H.test("REFUSES a value that never changes", function()
  local s = {}
  for i = 1, 200 do s[i] = 7 end
  local r = Contract.step_counter{ samples = s, min_samples = 120 }
  eq(r.ok, false)
  eq(r.reason, "constant")
end)

H.test("REFUSES a value alternating between two numbers", function()
  -- Alternating 0,128,0,128... has a CONSTANT modular delta of 128, so a
  -- naive "is the difference always the same" test accepts it. max_rate is
  -- what refuses it, and this case is why max_rate exists.
  local s = {}
  for i = 1, 200 do s[i] = (i % 2 == 0) and 128 or 0 end
  local r = Contract.step_counter{ samples = s, min_samples = 120 }
  eq(r.ok, false)
  eq(r.reason, "too_fast")
end)

H.test("REFUSES a counter running backwards", function()
  -- Descending by 1 gives a modular delta of 255 -- constant, non-zero, and
  -- caught only by the rate bound.
  local r = Contract.step_counter{ samples = series(200, 200, -1), min_samples = 120 }
  eq(r.ok, false)
  eq(r.reason, "too_fast")
end)

H.test("REFUSES random noise", function()
  local s = {}
  local seed = 12345
  for i = 1, 200 do
    seed = (seed * 1103515245 + 12345) % 2147483648
    s[i] = seed % 256
  end
  local r = Contract.step_counter{ samples = s, min_samples = 120 }
  eq(r.ok, false)
  eq(r.reason, "erratic")
end)

-- ---------------------------------------------------------------------
-- non-vacuity: a short capture must not be able to pass
-- ---------------------------------------------------------------------

H.test("REFUSES a capture shorter than min_samples, even a perfect one", function()
  local r = Contract.step_counter{ samples = series(10, 0, 1), min_samples = 120 }
  eq(r.ok, false)
  eq(r.reason, "insufficient")
end)

H.test("REFUSES an empty capture", function()
  local r = Contract.step_counter{ samples = {}, min_samples = 120 }
  eq(r.ok, false)
  eq(r.reason, "insufficient")
end)

H.test("a single sample yields no deltas and is refused, not accepted", function()
  -- Regression: this crashed the judge (nil dominant delta) rather than
  -- rejecting, because N samples give N-1 deltas and min_samples=1 let a
  -- one-sample capture past the length guard.
  local r = Contract.step_counter{ samples = { 42 }, min_samples = 1 }
  eq(r.ok, false)
  eq(r.reason, "insufficient")
end)

-- ---------------------------------------------------------------------
-- expect_rate: separating two real counters that both pass the shape test
-- ---------------------------------------------------------------------

H.test("expect_rate refuses a genuine counter running at the wrong rate", function()
  -- VSAV has both a logic-tick counter and a drawn-frame counter. Both are
  -- real step counters; only the rate tells them apart.
  local r = Contract.step_counter{
    samples = series(200, 0, 2), min_samples = 120, expect_rate = 1,
  }
  eq(r.ok, false)
  eq(r.reason, "wrong_rate")
  eq(r.rate, 2)
end)

H.test("expect_rate accepts when the rate matches", function()
  local r = Contract.step_counter{
    samples = series(200, 0, 1), min_samples = 120, expect_rate = 1,
  }
  eq(r.ok, true)
end)

-- ---------------------------------------------------------------------
-- the registry
-- ---------------------------------------------------------------------

H.test("judge() routes frame_counter to the step_counter contract", function()
  local r = Contract.judge("frame_counter", { samples = series(200, 0, 1) })
  eq(r.ok, true)
  eq(r.capability, "frame_counter")
  eq(r.contract, "step_counter")
end)

H.test("judge() applies the capability's default min_samples", function()
  -- frame_counter defaults to 120; 60 perfect samples must still be refused
  -- rather than silently accepted under the module-level default of 32.
  local r = Contract.judge("frame_counter", { samples = series(60, 0, 1) })
  eq(r.ok, false)
  eq(r.reason, "insufficient")
end)

H.test("caller options override capability defaults", function()
  local r = Contract.judge("frame_counter", { samples = series(60, 0, 1), min_samples = 40 })
  eq(r.ok, true)
end)

H.test("judge() refuses an unknown capability rather than passing it", function()
  local r = Contract.judge("nonexistent_thing", { samples = series(200, 0, 1) })
  eq(r.ok, false)
  eq(r.reason, "unknown_capability")
end)

H.test("every registered capability names the probe that proved it", function()
  -- Guards the honesty field: a capability marked proven=true with no probe
  -- path is a claim with no evidence behind it.
  for name, cap in pairs(Contract.CAPABILITIES) do
    eq(type(cap.describes), "string")
    if cap.proven then
      eq(type(cap.probe), "string", name .. " is marked proven but names no probe")
    end
  end
end)

H.test("histogram_text is deterministic for equal counts", function()
  -- Two runs of the same probe must produce byte-identical output; a
  -- pairs()-ordered histogram would make them differ at random.
  local h = { [1] = 5, [2] = 5, [3] = 5 }
  eq(Contract.histogram_text(h), Contract.histogram_text(h))
  eq(Contract.histogram_text(h), "5x1 5x2 5x3")
end)
