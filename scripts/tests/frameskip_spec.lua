--[[
  Spec for scripts/state/frameskip.lua -- VSAV's frameskip rule, decoded
  from ROM (see tools/frameskip_from_rom.py).

  The value of these tests is mostly in pinning the two things that were
  actually got wrong while working this out:

    * the cycle is MOD 32, not 31. The Ghidra annotation's prose says
      "% (length - 1)"; the instruction is ANDI.W #$001F. With mod 32 a
      pattern like 0x22222222 tiles exactly (every 4th tick); with 31 it
      drifts, and computing 8/31 = 0.258 instead of 8/32 = 0.250 is what
      made an earlier analysis fail to match the measurement.
    * per-tick and per-drawn-frame rates have DIFFERENT denominators.
      At "turbo 3" one tick in four is skipped (0.250), but one DRAWN
      frame in three follows a skipped tick (0.333). Comparing a
      measurement taken per drawn frame against a per-tick rate is what
      sent an earlier attempt looking for a decoding bug that was not
      there.
]]

local H = require("harness")
local FS = require("scripts.state.frameskip")

H.test("frameskip: turbo 3 is run-3-skip-1, on a 32-tick cycle", function()
  -- speed byte 8 is what the game actually holds at 0xFF8116 for the
  -- config's "turbo 3"; its pattern is every 4th bit.
  local skipped = FS.skipped_ticks(8)
  H.assert.same(skipped, { 1, 5, 9, 13, 17, 21, 25, 29 },
    "every 4th tick, tiling the 32-tick cycle exactly")
  H.assert.eq(FS.skips_per_cycle(8), 8, "8 of 32 ticks skipped")
end)

H.test("frameskip: per-tick and per-drawn-frame rates differ", function()
  local r = FS.rates(8)
  H.assert.eq(r.skips, 8, "8 skipped")
  H.assert.eq(r.drawn, 24, "24 drawn")
  H.assert.ok(math.abs(r.per_tick - 0.25) < 1e-9,
    "one tick in four is skipped")
  H.assert.ok(math.abs(r.per_drawn_frame - (1 / 3)) < 1e-9,
    "but one DRAWN frame in three follows a skip -- the rate a probe "
    .. "sampling once per drawn frame observes (measured live: 0.332)")
end)

H.test("frameskip: the cycle is mod 32, so patterns repeat exactly", function()
  -- If the modulus were 31 this would drift and tick 32 would not match
  -- tick 0.
  for t = 0, 31 do
    H.assert.eq(FS.will_skip(8, t), FS.will_skip(8, t + 32),
      ("tick %d repeats one cycle later"):format(t))
  end
end)

H.test("frameskip: speed 0 never skips, top speed skips every other", function()
  H.assert.eq(FS.skips_per_cycle(0), 0, "slowest setting draws every tick")
  for t = 0, 31 do
    H.assert.eq(FS.will_skip(0, t), false, ("tick %d not skipped"):format(t))
  end
  H.assert.eq(FS.skips_per_cycle(14), 16, "fastest skips half the ticks")
end)

H.test("frameskip: speed and counter wrap rather than erroring", function()
  -- The game masks both (ANDI.W #$000F / #$001F), so out-of-range input
  -- must fold rather than return nil and blow up a caller.
  H.assert.eq(FS.will_skip(8 + 16, 1), FS.will_skip(8, 1), "speed wraps at 16")
  H.assert.eq(FS.will_skip(8, 1 + 64), FS.will_skip(8, 1), "counter wraps at 32")
end)

H.test("frameskip: every table entry is a real 32-bit pattern", function()
  for speed = 0, 15 do
    local n = FS.skips_per_cycle(speed)
    H.assert.ok(n ~= nil and n >= 0 and n <= 32,
      ("speed %d has a usable pattern (%s)"):format(speed, tostring(n)))
  end
end)
