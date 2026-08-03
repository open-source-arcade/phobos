--[[
  Spec for scripts/state/verdict.lua.

  The verdict is the one number a trainer exists to produce, so the cases that
  matter are the ones where a plausible-looking answer is worse than none.
]]

local H = require("harness")
local V = require("scripts.state.verdict")

H.test("verdict: exact, early and late are counted from the actionable tick", function()
  H.assert.eq(V.judge(100, 100).outcome, V.OUTCOME.exact)
  H.assert.eq(V.judge(100, 100).delta, 0)

  local early = V.judge(100, 97)
  H.assert.eq(early.outcome, V.OUTCOME.early)
  H.assert.eq(early.delta, -3)
  H.assert.ok(early.text:find("3 ticks early", 1, true), early.text)

  local late = V.judge(100, 105)
  H.assert.eq(late.outcome, V.OUTCOME.late)
  H.assert.eq(late.delta, 5)
  H.assert.ok(late.text:find("5 ticks late", 1, true), late.text)
end)

H.test("verdict: one tick is singular", function()
  -- Trivial, and it is the number a trainer prints most often.
  H.assert.ok(V.judge(100, 99).text:find("1 tick early", 1, true))
  H.assert.ok(not V.judge(100, 99).text:find("ticks", 1, true))
  H.assert.ok(V.judge(100, 101).text:find("1 tick late", 1, true))
end)

H.test("verdict: an unknown boundary produces NO verdict, not a zero", function()
  -- THE ONE THAT MATTERS. The model withholds its actionable figure whenever it
  -- cannot honestly give one -- before a roll is chosen, for an undecoded
  -- handler. Judging against that would print "on the first actionable tick",
  -- which reads as a pass and is the most misleading thing this could say.
  local v = V.judge(nil, 100)
  H.assert.eq(v.outcome, V.OUTCOME.unknown)
  H.assert.eq(v.delta, nil, "and no number is offered")
  H.assert.ok(v.text:find("no verdict", 1, true), v.text)
end)

H.test("verdict: pressing nothing is its own outcome", function()
  -- Not "infinitely late". A player who did not press is a different thing from
  -- one who pressed late, and a trainer that conflates them cannot tell you
  -- which mistake you made.
  local v = V.judge(100, nil)
  H.assert.eq(v.outcome, V.OUTCOME.none)
  H.assert.eq(v.delta, nil)
end)

H.test("verdict: whether the move came out is only claimed when observed", function()
  -- nil means nobody looked, which is not the same as observed-false. VSAV's
  -- reversal input buffer is not decoded here, so "3 ticks early" cannot be
  -- turned into "it will not come out" by reasoning.
  H.assert.ok(not V.judge(100, 97).text:find("come out", 1, true),
    "unobserved says nothing about it")
  H.assert.ok(V.judge(100, 97, { landed = true }).text:find("and it came out", 1, true))
  H.assert.ok(V.judge(100, 97, { landed = false }).text:find("did not come out", 1, true))
end)

-- ---------------------------------------------------------------------
-- first_press: the input side of the comparison
-- ---------------------------------------------------------------------

local function rows(spec)
  -- spec: list of { tick, "......" } where a non-dot marks a pressed button
  local out = {}
  for i, e in ipairs(spec) do
    local b = {}
    for j = 1, 6 do b[j] = e[2]:sub(j, j) ~= "." end
    out[i] = { tick = e[1], buttons = b }
  end
  return out
end

H.test("verdict: first_press finds the tick a button goes down", function()
  local r = rows{ {10, "......"}, {11, "......"}, {12, "X....."}, {13, "X....."} }
  H.assert.eq(V.first_press(r), 12)
end)

H.test("verdict: a button HELD from before the window does not count", function()
  -- THE HABIT A TRAINER EXISTS TO EXPOSE. Mashing from before wakeup would
  -- otherwise register on the window's first tick and score a perfect reversal
  -- -- rewarding exactly the thing the player should stop doing.
  local r = rows{ {10, "X....."}, {11, "X....."}, {12, "X....."} }
  H.assert.eq(V.first_press(r, 11), nil, "a held button is not a press")

  -- ...but releasing and pressing again IS a new press.
  local r2 = rows{ {10, "X....."}, {11, "......"}, {12, "X....."} }
  H.assert.eq(V.first_press(r2, 11), 12)
end)

H.test("verdict: presses before the window are ignored, not counted", function()
  local r = rows{ {10, "......"}, {11, "X....."}, {12, "......"}, {13, ".X...."} }
  H.assert.eq(V.first_press(r, 13), 13, "the one inside the window")
  H.assert.eq(V.first_press(r, 11), 11, "and the earlier one when asked for it")
end)

H.test("verdict: any of the six buttons counts, not just the first", function()
  for b = 1, 6 do
    local mask = ("."):rep(b - 1) .. "X" .. ("."):rep(6 - b)
    local r = rows{ {10, "......"}, {11, mask} }
    H.assert.eq(V.first_press(r), 11, ("button %d registers"):format(b))
  end
end)

H.test("verdict: nothing pressed returns nil, and junk does not throw", function()
  H.assert.eq(V.first_press(rows{ {10, "......"}, {11, "......"} }), nil)
  H.assert.eq(V.first_press({}), nil, "an empty recording")
  H.assert.eq(V.first_press(nil), nil, "and no recording at all")
end)

H.test("verdict: the two halves compose into the answer a trainer prints", function()
  -- End to end on literals: the model said actionable at tick 100, the player
  -- pressed at 97.
  local r = rows{ {95, "......"}, {96, "......"}, {97, "X....."}, {98, "X....."} }
  local pressed = V.first_press(r, 95)
  local v = V.judge(100, pressed)
  H.assert.eq(pressed, 97)
  H.assert.eq(v.text, "3 ticks early")
end)

H.test("verdict: the fill policy travels with the verdict", function()
  -- A run has to be readable afterwards, which means knowing what supplied the
  -- input in the open region -- a human, the dummy, another take. Implying it
  -- from whatever was configured at the time is how a saved result becomes
  -- unreadable a week later.
  local v = V.judge(100, 97, { policy = V.POLICY.live })
  H.assert.eq(v.policy, "live")
  -- Unset stays unset rather than defaulting to the implemented one, which
  -- would label every unattributed result as a human's.
  H.assert.eq(V.judge(100, 97).policy, nil)
end)

H.test("verdict: the policy travels on the REFUSALS too", function()
  -- It was dropped on both early returns, which is backwards: "nothing was
  -- pressed" matters more when a policy was supposed to be pressing, and an
  -- unattributed "no verdict" cannot be told from a human who did nothing.
  H.assert.eq(V.judge(100, nil, { policy = "dummy" }).policy, "dummy",
    "nothing pressed")
  H.assert.eq(V.judge(nil, 100, { policy = "take" }).policy, "take",
    "no boundary to judge against")
end)
