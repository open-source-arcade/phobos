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

H.test("frameskip: the next N ticks can be asked which of them are drawn", function()
  -- The timeline needs this for the region RIGHT of the playhead: a projection
  -- runs over ticks that have not happened, and at turbo some of them will
  -- never be shown. A reversal window can open and close inside those.
  --
  -- It is a lookup, not a forecast -- the pattern is a fixed mask indexed by
  -- the counter -- so the answer for a future tick is exactly as good as the
  -- answer for this one.

  -- Speed 0 draws everything, so the list is EMPTY. Empty and nil must not be
  -- confused: empty claims "all of these are drawn", nil claims nothing.
  local none = FS.upcoming_skips(0, 0, 32)
  H.assert.eq(#none, 0, "speed 0 skips none of the next 32")
  H.assert.ok(none ~= nil, "and says so with a list, not with nil")

  -- Top speed skips half of them.
  H.assert.eq(#FS.upcoming_skips(14, 0, 32), 16, "speed 14 skips half")

  -- IT AGREES WITH will_skip TICK BY TICK. Two ways to ask one question; if
  -- they can disagree, one of them is decoration.
  for speed = 0, 15 do
    local list = FS.upcoming_skips(speed, 7, 32)
    local set = {}
    for _, off in ipairs(list) do set[off] = true end
    for i = 0, 31 do
      H.assert.eq(set[i] == true, FS.will_skip(speed, 7 + i),
        ("speed %d offset %d agrees with will_skip"):format(speed, i))
    end
  end

  -- OFFSETS ARE FROM NOW, not absolute counters. Starting the walk one tick
  -- later must shift the answers by one, or the shading lands on the wrong
  -- ticks -- which looks plausible and is off by a frame.
  local a = FS.upcoming_skips(14, 0, 8)
  local b = FS.upcoming_skips(14, 1, 8)
  local shifted = true
  for _, off in ipairs(b) do
    if not FS.will_skip(14, 1 + off) then shifted = false end
  end
  H.assert.ok(shifted, "offsets are relative to the counter passed in")
  H.assert.ok(#a > 0 and #b > 0, "and both windows had something to say")

  -- A window of zero is empty, not an error: the caller has nothing projected.
  H.assert.eq(#FS.upcoming_skips(14, 0, 0), 0, "a zero-length window is empty")
end)
