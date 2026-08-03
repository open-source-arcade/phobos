--[[
  Spec for scripts/state/wakeup-coach.lua -- the live judging loop.

  The cases that matter are the ones where a plausible machine scores the player
  on something they were not doing: a held button, a countdown they never saw,
  or a knockdown that never ended.
]]

local H = require("harness")
local C = require("scripts.state.wakeup-coach")

-- Feed a script of events and hand back the state. Each entry is
-- { downed, actionable, pressed }.
local function run(script, s)
  s = s or C.new()
  for _, ev in ipairs(script) do C.step(s, ev) end
  return s
end

local function idle(n)
  local t = {}
  for i = 1, n do t[i] = { downed = false } end
  return t
end

H.test("coach: nothing happens outside a knockdown", function()
  local s = run(idle(10))
  H.assert.eq(s.phase, "idle")
  H.assert.eq(s.verdict, nil, "and no judgement is invented")
end)

H.test("coach: an on-time press is judged exact", function()
  -- Actionable in 3 at the first downed tick, and the player presses on the
  -- tick it lands.
  local s = run({
    { downed = true, actionable = 3 },     -- tick 1, actionable at tick 4
    { downed = true, actionable = 2 },
    { downed = true, actionable = 1 },
    { downed = true, actionable = 0, pressed = true },   -- tick 4
    { downed = false },
  })
  H.assert.eq(s.phase, "verdict")
  H.assert.eq(s.verdict.outcome, "exact", s.verdict.text)
  H.assert.eq(s.verdict.delta, 0)
end)

H.test("coach: pressing early is counted from the actionable tick", function()
  local s = run({
    { downed = true, actionable = 5 },                   -- actionable at tick 6
    { downed = true, actionable = 4, pressed = true },   -- pressed at tick 2
    { downed = true, actionable = 3 },
    { downed = false },
  })
  H.assert.eq(s.verdict.outcome, "early")
  H.assert.eq(s.verdict.delta, -4, s.verdict.text)
end)

H.test("coach: ONLY the first press counts", function()
  -- A mashing player presses many times; the question is when they COMMITTED.
  -- Taking the last press would score a masher on their luckiest input.
  local s = run({
    { downed = true, actionable = 5 },
    { downed = true, actionable = 4, pressed = true },   -- tick 2, the commit
    { downed = true, actionable = 3, pressed = true },
    { downed = true, actionable = 2, pressed = true },
    { downed = false },
  })
  H.assert.eq(s.input_tick, 2)
  H.assert.eq(s.verdict.delta, -4)
end)

H.test("coach: pressing nothing is its own outcome, not a late one", function()
  local s = run({
    { downed = true, actionable = 2 },
    { downed = true, actionable = 1 },
    { downed = false },
  })
  H.assert.eq(s.verdict.outcome, "none", s.verdict.text)
  H.assert.eq(s.verdict.delta, nil)
end)

H.test("coach: a knockdown the model never explains gets NO verdict", function()
  -- The model withholds whenever it cannot honestly answer -- an undecoded
  -- handler, or before a roll is chosen. Judging anyway would print a number
  -- against a boundary nobody knows.
  local s = run({
    { downed = true, pressed = true },
    { downed = true },
    { downed = false },
  })
  H.assert.eq(s.verdict.outcome, "unknown", s.verdict.text)
  H.assert.eq(s.verdict.delta, nil)
end)

H.test("coach: the actionable tick is PINNED when first known", function()
  -- The model starts withholding and begins answering partway through. The
  -- absolute tick it implies is the same each time, so pinning changes no
  -- arithmetic -- it changes what happens when the model disagrees with itself.
  local s = run({
    { downed = true },                     -- tick 1, withheld
    { downed = true },                     -- tick 2, withheld
    { downed = true, actionable = 3 },     -- tick 3 -> actionable at tick 6
    { downed = true, actionable = 2 },     -- tick 4 -> also 6. agrees.
    { downed = true, actionable = 1 },
    { downed = true, actionable = 0, pressed = true },   -- tick 6
    { downed = false },
  })
  H.assert.eq(s.actionable_tick, 6)
  H.assert.eq(s.verdict.outcome, "exact", s.verdict.text)
  H.assert.eq(s.drift, 0, "and the model agreed with itself throughout")
end)

H.test("coach: a model that moves its own answer is COUNTED, not averaged", function()
  -- Keeping the first is the honest choice: it is the figure the player was
  -- shown, and judging against one they never saw would score them on a
  -- countdown that changed underneath them. But a disagreement is a defect
  -- somewhere, so it is recorded rather than absorbed.
  local s = run({
    { downed = true, actionable = 5 },     -- tick 1 -> actionable at 6
    { downed = true, actionable = 9 },     -- tick 2 -> claims 11. disagrees.
    { downed = false },
  })
  H.assert.eq(s.actionable_tick, 6, "the first answer stands")
  H.assert.eq(s.drift, 1, "and the disagreement is counted")
end)

H.test("coach: the verdict is HELD, then released", function()
  local s = run({ { downed = true, actionable = 1 }, { downed = false } })
  H.assert.eq(s.phase, "verdict")
  local held = s.verdict
  for _ = 1, C.HOLD_TICKS - 1 do C.step(s, { downed = false }) end
  H.assert.eq(s.verdict, held, "still on screen")
  C.step(s, { downed = false })
  H.assert.eq(s.phase, "idle", "and then released")
end)

H.test("coach: a NEW knockdown drops a stale verdict immediately", function()
  -- The player has moved on. Holding an old judgement over a live knockdown is
  -- worse than dropping it early -- they would read it as being about this one.
  local s = run({ { downed = true, actionable = 1 }, { downed = false } })
  H.assert.eq(s.phase, "verdict")
  C.step(s, { downed = true, actionable = 4 })
  H.assert.eq(s.verdict, nil, "the stale judgement is gone")
  H.assert.eq(s.phase, "armed", "and the new knockdown is being watched")
end)

H.test("coach: back-to-back knockdowns are judged independently", function()
  local s = C.new()
  run({ { downed = true, actionable = 2 },
        { downed = true, actionable = 1, pressed = true },
        { downed = false } }, s)
  H.assert.eq(s.verdict.outcome, "early")

  -- Straight into another, with a different answer.
  run({ { downed = true, actionable = 2 },
        { downed = true, actionable = 1 },
        { downed = true, actionable = 0, pressed = true },
        { downed = false } }, s)
  H.assert.eq(s.verdict.outcome, "exact", s.verdict.text)
  H.assert.eq(s.input_tick ~= nil, true)
end)

H.test("coach: a press BEFORE the knockdown does not carry into it", function()
  -- Arming resets. Without it, a button pressed while standing would be
  -- attributed to the knockdown that follows.
  local s = C.new()
  run({ { downed = false, pressed = true }, { downed = false, pressed = true } }, s)
  run({ { downed = true, actionable = 3 },
        { downed = true, actionable = 2 },
        { downed = true, actionable = 1 },
        { downed = false } }, s)
  H.assert.eq(s.input_tick, nil, "nothing was pressed during the knockdown")
  H.assert.eq(s.verdict.outcome, "none")
end)

H.test("coach: the fill policy travels into the verdict", function()
  local s = run({
    { downed = true, actionable = 1, policy = "dummy" },
    { downed = false, policy = "dummy" },
  })
  H.assert.eq(s.verdict.policy, "dummy")
end)
