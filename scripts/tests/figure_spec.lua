--[[
  Spec for scripts/state/figure.lua.

  The property worth pinning is not "does it subtract" but that the DISPLAYED
  frame count depends on WHERE IN THE FRAMESKIP CYCLE the figure starts. That
  is the whole claim -- if the cycle phase can be wrong and the answer stays
  the same, the module is a decoration over `ticks` and framedata.lua's fudge
  factors were right to exist.

  So the load-bearing case here is the one that FAILS when `at` is perturbed.
  It is written first and named so.

  Run: lua scripts/tests/run.lua
]]

local H = require("harness")
local F = require("scripts.state.figure")
local E = require("scripts.state.evidence")
local FS = require("scripts.state.frameskip")

-- ---------------------------------------------------------------- the claim

H.test("figure: the cycle phase changes the frame count -- perturb it and it moves", function()
  -- Speed 8 is 0x22222222: skip the tick where counter % 32 is 1, 5, 9, ...
  -- i.e. one in four. Over 8 ticks the number skipped depends entirely on
  -- which offset you start at.
  local a = F.of(8, 8, 0)
  local b = F.of(8, 8, 1)
  H.assert.eq(a.ticks, 8, "ticks is the input duration, unchanged by skipping")
  H.assert.eq(b.ticks, 8)

  -- Starting ON a skipped tick vs just after it must not produce the same
  -- picture. If this ever passes with a == b, the phase is being ignored.
  H.assert.ok(table.concat(a.skipped, ",") ~= table.concat(b.skipped, ","),
    "a different cycle phase must skip different ticks -- this is the module's "
    .. "entire reason to exist, and framedata's fudge factors are what you get "
    .. "without it. Got " .. table.concat(a.skipped, ",") .. " both times")
end)

H.test("figure: frames + skipped == ticks, always", function()
  for speed = 0, 15 do
    for at = 0, 31, 7 do
      local f = F.of(20, speed, at)
      H.assert.ok(f ~= nil, "speed " .. speed .. " has a known pattern")
      H.assert.eq(f.frames + #f.skipped, f.ticks,
        ("speed %d at %d: every tick is either drawn or skipped, never both "
         .. "and never neither"):format(speed, at))
    end
  end
end)

H.test("figure: speed 0 draws everything", function()
  local f = F.of(30, 0, 0)
  H.assert.eq(f.frames, 30, "no frameskip at speed 0")
  H.assert.eq(#f.skipped, 0)
  -- Cross-check against frameskip's own answer rather than restating it.
  H.assert.eq(FS.skips_per_cycle(0), 0)
end)

H.test("figure: speed 14 skips every other tick", function()
  local f = F.of(32, 14, 0)
  H.assert.eq(#f.skipped, 16, "0x55555555 is 16 of 32")
  H.assert.eq(f.frames, 16)
  H.assert.eq(FS.skips_per_cycle(14), 16, "and frameskip agrees independently")
end)

-- ------------------------------------------------------------- withholding

H.test("figure: refuses rather than estimating", function()
  H.assert.eq(F.of(nil, 8, 0), nil, "no tick count, no figure")
  H.assert.eq(F.of(-1, 8, 0), nil, "a negative duration is not a zero one")
  H.assert.eq(F.of(10, 8, nil), nil, "without the cycle phase the frame count "
    .. "is unknowable, and guessing it is the bug being fixed")
end)

H.test("figure: zero ticks is an answer, not a refusal", function()
  local f = F.of(0, 8, 0)
  H.assert.ok(f ~= nil, "nil means 'cannot say'; a zero-length figure can say")
  H.assert.eq(f.ticks, 0)
  H.assert.eq(f.frames, 0)
  H.assert.eq(#f.skipped, 0)
end)

-- ---------------------------------------------------------------- evidence

H.test("figure: a derived figure is ROM, not a guess", function()
  local f = F.of(10, 0, 0)
  H.assert.eq(f.evidence.level, E.ROM,
    "decoded from the duration byte and the frameskip pattern")
end)

H.test("figure: an agreeing live count does not promote ROM, and must not", function()
  local f = F.of(10, 0, 0)
  F.observe(f, 10)
  H.assert.eq(f.evidence.level, E.ROM, "ROM is not strengthened by watching")
  H.assert.eq(F.conflicted(f), false)
end)

H.test("figure: a DISAGREEING live count is recorded and the ROM claim stands", function()
  local f = F.of(10, 0, 0)
  F.observe(f, 12)
  H.assert.eq(f.evidence.level, E.ROM,
    "the program image is the authority -- a mismatch is a finding about the "
    .. "reader, not a reason to move the claim")
  H.assert.eq(f.evidence.conflicts, 1)
  H.assert.eq(F.conflicted(f), true,
    "and it is VISIBLE -- today this disagreement is lost by having two "
    .. "numbers on two surfaces")
end)

H.test("figure: a weaker figure does promote on repetition", function()
  local f = F.of(10, 0, 0, E.TENTATIVE)
  F.observe(f, 10)
  H.assert.eq(f.evidence.level, E.OBSERVED, "seen once")
  F.observe(f, 10)
  F.observe(f, 10)
  H.assert.eq(f.evidence.level, E.MEASURED,
    "three consistent sightings, which is Evidence.MEASURED_MIN")
end)

H.test("figure: agreement is exact -- 'close' is how a fudge factor is born", function()
  local f = F.of(10, 0, 0, E.TENTATIVE)
  F.observe(f, 11)
  H.assert.eq(f.evidence.sightings, 0, "off by one is not agreement")
  H.assert.eq(f.evidence.conflicts, 1)
end)

-- ------------------------------------------------------------- differences

H.test("figure: a difference carries the WEAKER evidence of its terms", function()
  local strong = F.of(20, 0, 0, E.ROM)
  local weak   = F.of(8,  0, 0, E.TENTATIVE)
  local d = F.minus(strong, weak)
  H.assert.eq(d.ticks, 12)
  H.assert.eq(d.frames, 12)
  H.assert.eq(d.evidence.level, E.TENTATIVE,
    "a difference is never better evidenced than its worst term")
end)

H.test("figure: a difference withholds if either side does", function()
  local f = F.of(20, 0, 0)
  H.assert.eq(F.minus(f, nil), nil)
  H.assert.eq(F.minus(nil, f), nil)
end)

H.test("figure: a difference claims no skip list", function()
  local d = F.minus(F.of(20, 8, 0), F.of(8, 8, 0))
  H.assert.eq(d.skipped, nil,
    "the difference of two intervals is not itself an interval on the cycle, "
    .. "and inventing one repeats the 'matching total is not a confirmed "
    .. "decomposition' mistake")
end)

-- ------------------------------------------------------------------ output

H.test("figure: describe names both clocks", function()
  local f = F.of(8, 8, 0)
  local s = F.describe(f)
  H.assert.ok(s:find("t/"), "ticks and frames both appear: " .. s)
  H.assert.ok(s:find("ROM"), "and the evidence level: " .. s)
  H.assert.eq(F.describe(nil), "withheld", "nil is not '0', it is 'cannot say'")
end)
