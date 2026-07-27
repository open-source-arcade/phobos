--[[
  Spec for scripts/dev/sync-probe.lua -- the maths behind the hitbox
  display-lag measurement.

  Worth testing rather than eyeballing on screen, because the whole point
  of the instrument is to settle a question that has been argued about,
  and an instrument that quietly reports a plausible wrong number is
  worse than none. The two failure modes that would do that are byte
  counter wraparound (a raw subtraction goes hugely negative once every
  256 frames) and silently accepting a stale stamp as a huge lag.

  Pure module: no emulator globals.
]]

local H = require("harness")
local SyncProbe = require("scripts.dev.sync-probe")

local function live(logic, anim, skip, emu)
  return { logic = logic, anim = anim, skip = skip, emu = emu }
end
local function stamp(logic, anim, emu, dd)
  return { logic = logic, anim = anim, emu = emu, draw_delay = dd or 2,
           active = true }
end

H.test("sync probe: measures lag against the game's own counters", function()
  local p = SyncProbe.new()
  local s = p:observe(live(100, 50, 0, 1000), stamp(98, 48, 997))
  H.assert.eq(s.logic_lag, 2, "two logic frames behind")
  H.assert.eq(s.anim_lag, 2, "two animation frames behind")
  H.assert.eq(s.emu_lag, 3, "three emulator frames behind (the frameskip gap)")
end)

H.test("sync probe: byte counters wrapping at 256 do not corrupt the lag", function()
  -- The counters are single bytes. Without modular arithmetic this reads
  -- as -254 and the whole distribution is poisoned once every 256 frames.
  H.assert.eq(SyncProbe.byte_delta(1, 255), 2, "1 is two frames after 255")
  H.assert.eq(SyncProbe.byte_delta(0, 254), 2, "0 is two frames after 254")
  local p = SyncProbe.new()
  local s = p:observe(live(1, 1, 0, 10), stamp(255, 255, 8))
  H.assert.eq(s.logic_lag, 2, "lag across the wrap is still 2")
end)

H.test("sync probe: rejects implausible lags instead of reporting them", function()
  local p = SyncProbe.new()
  local s, why = p:observe(live(200, 200, 0, 500), stamp(10, 10, 400))
  H.assert.eq(s, nil, "a 190-frame lag is not a measurement")
  H.assert.ok(why ~= nil, "and it says why")
  H.assert.eq(p:distribution().skipped, 1, "rejections are counted, not hidden")
end)

H.test("sync probe: no reading when the hitbox pipeline is inactive", function()
  local p = SyncProbe.new()
  local s1, why1 = p:observe(live(10, 10, 0, 10), nil)
  H.assert.eq(s1, nil, "no stamp means no sample")
  H.assert.ok(why1 ~= nil, "explains that the buffer is unpopulated")
  local inactive = stamp(9, 9, 9); inactive.active = false
  local s2, why2 = p:observe(live(10, 10, 0, 10), inactive)
  H.assert.eq(s2, nil, "an inactive pipeline is not a zero lag")
  H.assert.ok(why2 ~= nil, "and says so")
end)

H.test("sync probe: a constant lag reports as stable", function()
  local p = SyncProbe.new()
  for i = 1, 100 do
    p:observe(live(i + 2, i + 2, i % 4, 1000 + i), stamp(i, i, 997 + i))
  end
  local d = p:distribution()
  H.assert.eq(d.stable, true, "one distinct lag value")
  H.assert.eq(d.mode, 2, "mode is the constant")
  H.assert.eq(d.min, 2, "min matches")
  H.assert.eq(d.max, 2, "max matches")
  H.assert.eq(p:varies_by_cycle(), false, "and it does not depend on cycle")
end)

H.test("sync probe: detects lag that depends on frameskip cycle", function()
  -- The finding that would matter: if the lag is a function of where in
  -- the cycle the draw landed, no single DRAW_DELAY constant is correct
  -- for all of them. This must not read as "stable".
  local p = SyncProbe.new()
  for i = 1, 100 do
    local cycle = i % 4
    local lag = (cycle == 2) and 4 or 1     -- the skipped tick lags more
    p:observe(live(i + lag, i + lag, cycle, 1000 + i), stamp(i, i, 998 + i))
  end
  local d = p:distribution()
  H.assert.eq(d.stable, false, "more than one lag value observed")
  H.assert.eq(p:varies_by_cycle(), true, "and it tracks the frameskip cycle")

  local by = p:cycle_table()
  local means = {}
  for _, r in ipairs(by) do means[r.cycle] = r.mean end
  H.assert.eq(means[2], 4, "the skipped tick's mean lag is the higher one")
  H.assert.eq(means[0], 1, "the others are the lower one")
end)

H.test("sync probe: distribution percentages sum to the whole", function()
  local p = SyncProbe.new()
  for i = 1, 50 do
    local lag = (i <= 30) and 2 or 3
    p:observe(live(i + lag, i + lag, i % 4, 1000 + i), stamp(i, i, 998 + i))
  end
  local d = p:distribution()
  local sum = 0
  for _, r in ipairs(d.rows) do sum = sum + r.pct end
  H.assert.ok(math.abs(sum - 100) < 0.01, ("percentages sum to 100 (got %.2f)"):format(sum))
  H.assert.eq(d.total, 50, "all samples counted")
end)
