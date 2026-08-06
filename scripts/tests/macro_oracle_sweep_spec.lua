--[[
  Spec for the SEARCH half of scripts/state/macro-oracle.lua -- sweep,
  outcome, answer. The plan/variant/diverge half is macro_oracle_spec.lua.

    lua scripts/tests/run.lua

  PASS: every `sweep:` case green inside the full suite. As with the sibling
  spec there is no summary number worth trusting -- each case is named for the
  specific way a plausible implementation quietly returns a real-sounding
  wrong answer, so a red line names the defect.

  WHAT THIS HALF IS FOR. `diverge` answers "did this edit change the future".
  The question asked was "WHICH BUTTON would have made it LAND", and neither
  word is a divergence: `which` needs a candidate set at one step, and `land`
  needs an outcome predicate. A candidate that changes the future and whiffs
  reports DIVERGE in the same words as one that hits.

  THE FIVE WAYS AN IMPLEMENTATION OF THIS PASSES WHILE MEASURING NOTHING, all
  tested directly rather than assumed:

    * the sweep ranks by DIVERGENCE. "Most different future" puts a
      spectacular whiff above a hit on the first available frame.
    * the outcome predicate is evaluated from step 1. Anything already true of
      the baseline is then "landed" by every candidate at the same early step,
      which reads as a clean unanimous result.
    * an empty candidate list. The loop finds no winner and emits "no button
      worked" -- the most plausible-sounding wrong answer here.
    * a candidate with no `row`. normalize() makes nil into full neutral, so a
      typo'd field becomes a silent "they pressed nothing" arm.
    * every candidate producing the same signature. That is what injection
      failing for the varied player looks like (macro.drives), and without a
      distinct-signature count it reads as unanimity.

  PERTURB IT TO TRUST IT. Six deliberate breakages were applied to
  macro-oracle.lua and the cases each turned red were COUNTED, not predicted
  [MEASURED 2026-08-06]. Two of the counts are higher than the guess written
  here first, which is the reason they are measured:

    perturbation                                           cases that went red
    1  outcome()'s `from` causality scan removed            2
    2  answer() ranks best by diverge_step, not step        1
    3  sweep() accepts an empty candidate list              1
    4  answer()'s signature ignores diverge_step            2
    5  with_button() REPLACES the row instead of adding     2
    6  answer() never reports vacuous                       1

  Reproduce one in about ten seconds: edit the named line, run
  `lua scripts/tests/run.lua`, and `grep "FAIL sweep:"`.
]]

local H  = require("harness")
local MO = require("scripts.state.macro-oracle")

local function doc(rows)
  return {
    get_row = function(i) return rows[i + 1] end,
    row_count = function() return #rows end,
  }
end

-- Walking forward, nothing pressed -- the shape a take has before the button
-- being searched for is added to it.
local function walk_row() return { p1 = { dir = 6 } } end

local function base_plan(n)
  local rows = {}
  for i = 1, (n or 6) do rows[i] = walk_row() end
  return MO.plan(doc(rows), { steps = n or 6 })
end

local function pressed(row, player)
  local out = {}
  for i, name in ipairs(MO.BUTTONS) do
    if row[player].buttons[i] then out[#out + 1] = name end
  end
  return table.concat(out, "+")
end

-- ------------------------------------------------------ candidate rows ----

H.test("sweep: with_button ADDS a button and keeps the stick", function()
  -- Replacing the row is the obvious implementation and it is wrong: "HP while
  -- holding forward" and "HP from neutral" are different moves in this game,
  -- so a sweep that neutralised the stick would be comparing the wrong six
  -- things and reporting them under the right six names.
  local r = MO.with_button(walk_row(), "p1", "HP")
  H.assert.eq(r.p1.dir, 6, "the direction the take was holding survives")
  H.assert.eq(pressed(r, "p1"), "HP")
  H.assert.eq(pressed(r, "p2"), "", "the other player is untouched")
end)

H.test("sweep: with_button keeps buttons the row already held", function()
  local held = { p1 = { dir = 6, buttons = { true, false, false, false, false, false } } }
  H.assert.eq(pressed(MO.with_button(held, "p1", "HK"), "p1"), "LP+HK")
end)

H.test("sweep: with_button does not mutate the row it was given", function()
  -- Sharing is cheaper and it makes the baseline mutable through the
  -- candidate -- the same defect variant() is specced against one level up.
  local src = walk_row()
  MO.with_button(src, "p1", "HP")
  H.assert.eq(src.p1.buttons, nil, "the caller's literal is untouched")
  local norm = MO.normalize(walk_row())
  MO.with_button(norm, "p1", "HP")
  H.assert.eq(pressed(norm, "p1"), "", "and neither is a normalized one")
end)

H.test("sweep: an unknown button name RAISES", function()
  -- Returning the row unchanged would put the identity variant into the sweep
  -- wearing a button's label, and report "LP changed nothing" about a press
  -- that was never made.
  H.assert.ok(not pcall(MO.with_button, walk_row(), "p1", "HPP"), "typo must raise")
  H.assert.ok(not pcall(MO.with_button, walk_row(), "p1", "lp"), "case matters")
  H.assert.ok(not pcall(MO.with_button, walk_row(), "p3", "LP"), "so does the player")
  H.assert.ok(pcall(MO.with_button, walk_row(), "p2", "MK"), "p2 is legal")
end)

H.test("sweep: without_buttons clears only that player, keeping the stick", function()
  local both = { p1 = { dir = 6, buttons = { true, true, false, false, false, false } },
                 p2 = { dir = 4, buttons = { false, false, false, true, false, false } } }
  local r = MO.without_buttons(both, "p1")
  H.assert.eq(pressed(r, "p1"), "")
  H.assert.eq(r.p1.dir, 6, "the stick is not part of the control arm")
  H.assert.eq(pressed(r, "p2"), "LK", "p2 is untouched")
end)

H.test("sweep: button_candidates is the control arm plus all six buttons", function()
  local c = MO.button_candidates(walk_row(), "p1")
  H.assert.eq(#c, 7, "none + 6 buttons")
  H.assert.eq(c[1].label, "none", "the control arm is FIRST and it is a control")
  local labels = {}
  for i = 2, 7 do labels[#labels + 1] = c[i].label end
  H.assert.eq(table.concat(labels, ","), "LP,MP,HP,LK,MK,HK",
    "in pushRow's button order, so a log line means what the machine means")
  H.assert.eq(pressed(c[4].row, "p1"), "HP")
end)

H.test("sweep: dropping the control arm is possible and is not the default", function()
  -- Without `none` a sweep cannot tell "every button works" from "the
  -- predicate was already true of the baseline".
  H.assert.eq(#MO.button_candidates(walk_row(), "p1", { include_none = false }), 6)
  H.assert.eq(#MO.button_candidates(walk_row(), "p1", {}), 7,
    "an options table that says nothing keeps the control")
end)

-- ------------------------------------------------------------ the sweep ----

H.test("sweep: one variant plan per candidate, all at the same step", function()
  local base = base_plan(6)
  local s = MO.sweep(base, 3, MO.button_candidates(base.rows[3], "p1"))
  H.assert.eq(#s, 7)
  for _, e in ipairs(s) do
    H.assert.eq(e.plan.steps, 6, "every arm is a complete, runnable plan")
    H.assert.eq(#e.plan.rows, 6)
    H.assert.eq(e.plan.variant.step, 3, "and they all vary the SAME step")
  end
  H.assert.eq(pressed(s[4].plan.rows[3], "p1"), "HP")
  H.assert.eq(pressed(s[4].plan.rows[2], "p1"), "", "only that step is touched")
end)

H.test("sweep: the control arm reports changed = false, the buttons true", function()
  local base = base_plan(6)
  local s = MO.sweep(base, 3, MO.button_candidates(base.rows[3], "p1"))
  H.assert.eq(s[1].label, "none")
  H.assert.eq(s[1].changed, false,
    "on a take that pressed nothing there, `none` IS the identity variant")
  for i = 2, 7 do
    H.assert.eq(s[i].changed, true, s[i].label .. " really differs from the take")
  end
end)

H.test("sweep: the arms do not share row tables with the base or each other", function()
  local base = base_plan(4)
  local s = MO.sweep(base, 2, MO.button_candidates(base.rows[2], "p1"))
  H.assert.eq(pressed(base.rows[2], "p1"), "",
    "the baseline plan is untouched -- otherwise the 'baseline' run is a variant")
  H.assert.eq(pressed(s[2].plan.rows[2], "p1"), "LP")
  H.assert.eq(pressed(s[3].plan.rows[2], "p1"), "MP",
    "and one arm's edit did not reach the next")
end)

H.test("sweep: an EMPTY candidate list raises", function()
  local base = base_plan(4)
  H.assert.ok(not pcall(MO.sweep, base, 2, {}),
    "a sweep of nothing would report 'no candidate worked' -- a finding it "
    .. "never measured")
  H.assert.ok(not pcall(MO.sweep, base, 2, nil), "and so does a missing list")
  H.assert.ok(not pcall(MO.sweep, {}, 2, MO.button_candidates(walk_row(), "p1")),
    "a non-plan base raises")
end)

H.test("sweep: a DUPLICATE label raises", function()
  local base = base_plan(4)
  local cands = { { label = "HP", row = MO.with_button(walk_row(), "p1", "HP") },
                  { label = "HP", row = MO.with_button(walk_row(), "p1", "HK") } }
  H.assert.ok(not pcall(MO.sweep, base, 2, cands),
    "two rows under one name -- the second silently wins any label-keyed reducer")
end)

H.test("sweep: a candidate with no row raises", function()
  local base = base_plan(4)
  H.assert.ok(not pcall(MO.sweep, base, 2, { { label = "HP", rows = walk_row() } }),
    "a nil row normalizes to full neutral, so the typo becomes a silent "
    .. "'they pressed nothing' arm")
  H.assert.ok(not pcall(MO.sweep, base, 2, { { row = walk_row() } }),
    "and an unlabelled candidate cannot be reported at all")
end)

H.test("sweep: an out-of-window step still raises, through variant", function()
  local base = base_plan(4)
  local c = MO.button_candidates(walk_row(), "p1")
  H.assert.ok(not pcall(MO.sweep, base, 5, c), "past the horizon")
  H.assert.ok(pcall(MO.sweep, base, 4, c), "the last step is inside")
end)

-- ---------------------------------------------------------- the outcome ----

-- Rollout results are per-step arrays in watch order. Two watches: atk, x.
local NAMES = { "atk", "x" }
local function result(steps) return { rows = steps } end

H.test("sweep: outcome reports the first step the predicate held on", function()
  local r = result({ { 0, 10 }, { 0, 11 }, { 1, 12 }, { 1, 13 } })
  local o = MO.outcome(r, { names = NAMES, key = "atk",
                            test = MO.becomes_nonzero, from = 2 })
  H.assert.eq(o.ok, true)
  H.assert.eq(o.landed, true)
  H.assert.eq(o.step, 3, "the FIRST step, not the last one that still held")
  H.assert.eq(o.value, 1)
end)

H.test("sweep: a predicate that never holds is landed = false, not a refusal", function()
  -- "it never happened" is a real answer. Conflating it with "it could not be
  -- evaluated" is what makes a broken watch set read as a finding.
  local o = MO.outcome(result({ { 0, 1 }, { 0, 2 } }),
                       { names = NAMES, key = "atk", test = MO.becomes_nonzero })
  H.assert.eq(o.ok, true, "the comparison was possible")
  H.assert.eq(o.landed, false, "and the answer is no")
  H.assert.eq(o.step, nil)
end)

H.test("sweep: a hit BEFORE the varied step is REFUSED, with the step named", function()
  -- The load-bearing guard. Nothing at step 1 can be caused by input placed at
  -- step 3; if the predicate is already true there, every candidate 'lands' at
  -- step 1 and the sweep is measuring the take rather than the candidates.
  local r = result({ { 1, 10 }, { 0, 11 }, { 1, 12 } })
  local o = MO.outcome(r, { names = NAMES, key = "atk",
                            test = MO.becomes_nonzero, from = 3 })
  H.assert.eq(o.ok, false, "refused rather than reported as a landing")
  H.assert.eq(o.landed, nil, "and there is no answer, not a false one")
  H.assert.eq(o.before, 1, "the offending step is named so the caller can fix it")
end)

H.test("sweep: the guard is strictly BEFORE -- a hit ON the varied step counts", function()
  -- An off-by-one here rejects exactly the fastest, most interesting result:
  -- a button whose effect is visible on the step it was pressed.
  local o = MO.outcome(result({ { 0, 1 }, { 1, 2 }, { 1, 3 } }),
                       { names = NAMES, key = "atk",
                         test = MO.becomes_nonzero, from = 2 })
  H.assert.eq(o.ok, true)
  H.assert.eq(o.step, 2, "the varied step itself is a legal landing")
end)

H.test("sweep: outcome refuses a key no watch is named", function()
  local o = MO.outcome(result({ { 0, 1 } }),
                       { names = NAMES, key = "hp", test = MO.becomes_nonzero })
  H.assert.eq(o.ok, false, "reading an unasked-for column silently is the defect")
  H.assert.eq(o.landed, nil)
end)

H.test("sweep: outcome refuses zero steps and a missing predicate", function()
  H.assert.eq(MO.outcome(result({}), { names = NAMES, key = "atk",
                                       test = MO.becomes_nonzero }).ok, false)
  H.assert.eq(MO.outcome(result({ { 0, 1 } }), { names = NAMES, key = "atk" }).ok,
    false, "no test means no predicate, not a predicate that is never true")
  H.assert.eq(MO.outcome(nil, { names = NAMES, key = "atk",
                                test = MO.becomes_nonzero }).ok, false)
end)

H.test("sweep: outcome takes a bare per-step array, like diverge does", function()
  local o = MO.outcome({ { 0, 1 }, { 3, 2 } },
                       { names = NAMES, key = "atk", test = MO.becomes_nonzero })
  H.assert.eq(o.step, 2, "so a spec can compare literals without a fake result")
end)

H.test("sweep: the predicate sees the step, and is asked about EVERY step", function()
  -- The step argument makes "held for N in a row" expressible. And the scan
  -- starts at 1, not at `from`: the causality guard has to evaluate the earlier
  -- steps to find out whether the predicate was already true there. Skipping
  -- them to save a few calls is precisely how that guard stops working.
  local seen = {}
  MO.outcome(result({ { 0, 1 }, { 0, 2 }, { 0, 3 } }),
             { names = NAMES, key = "atk", from = 2,
               test = function(_, s) seen[#seen + 1] = s; return false end })
  H.assert.eq(table.concat(seen, ","), "1,2,3",
    "step 1 is the guard's scan; 2 and 3 are the search")
end)

H.test("sweep: becomes_nonzero is false for nil, not an error", function()
  -- A ragged watch row would otherwise raise inside the predicate and take the
  -- whole sweep down rather than reporting one arm as not landing.
  H.assert.eq(MO.becomes_nonzero(nil), false)
  H.assert.eq(MO.becomes_nonzero(0), false)
  H.assert.eq(MO.becomes_nonzero(1), true)
end)

-- ----------------------------------------------------------- the answer ----

local function entry(label, landed, step, div)
  return { label = label, ok = true, landed = landed, step = step,
           diverge_step = div }
end

H.test("sweep: the answer is the EARLIEST landing, not the biggest divergence", function()
  -- Perturbation 2. Ranking by divergence puts a spectacular whiff above a hit
  -- on the first frame it could have happened.
  local a = MO.answer{
    entry("none", false, nil, nil),
    entry("LP",   true,  9,  8),     -- lands late, futures split early
    entry("HP",   true,  5,  20),    -- lands EARLY, futures split late
  }
  H.assert.eq(a.ok, true)
  H.assert.eq(a.best.label, "HP")
  H.assert.eq(a.best.step, 5)
  H.assert.eq(table.concat(a.landed, ","), "LP,HP", "in candidate order")
  H.assert.eq(table.concat(a.missed, ","), "none")
end)

H.test("sweep: ties are REPORTED, not broken", function()
  -- Six normals with equal startup landing on one step is the ordinary result.
  -- Naming one of them "the" answer invents a distinction the run cannot support.
  local a = MO.answer{
    entry("none", false, nil, nil),
    entry("LP",   true,  6, 6),
    entry("MP",   true,  6, 7),
    entry("HP",   true,  8, 9),
  }
  H.assert.eq(table.concat(a.tied, ","), "LP,MP")
  H.assert.eq(a.best.step, 6)
  H.assert.ok(MO.describe_answer(a):find("tied", 1, true) ~= nil,
    "and the one-line form says so rather than picking a winner")
end)

H.test("sweep: nothing landing is an answer, and it says NONE", function()
  -- The arms DID change the future -- they split from the baseline at different
  -- steps -- and none of them produced the outcome. That is a real negative
  -- result and it must not be reported as vacuous: out of range is exactly the
  -- shape of "none of the six reach from here".
  local a = MO.answer{ entry("none", false, nil, nil),
                       entry("LP", false, nil, 7),
                       entry("HP", false, nil, 9) }
  H.assert.eq(a.ok, true, "the sweep ran; the answer is just negative")
  H.assert.eq(a.best, nil)
  H.assert.eq(#a.missed, 3)
  H.assert.eq(a.vacuous, false, "three distinct signatures: it distinguished them")
  H.assert.ok(MO.describe_answer(a):find("NONE", 1, true) ~= nil)
end)

H.test("sweep: NO entries is refused, not reported as 'nothing worked'", function()
  local a = MO.answer{}
  H.assert.eq(a.ok, false)
  H.assert.eq(a.best, nil)
  H.assert.ok(MO.describe_answer(a):find("NO ANSWER", 1, true) ~= nil)
  H.assert.eq(MO.answer(nil).ok, false)
end)

H.test("sweep: refused outcomes are counted separately from misses", function()
  -- A candidate whose outcome could not be evaluated did not "not land". Rolling
  -- the two together turns a broken watch set into a clean negative result.
  local a = MO.answer{
    { label = "none", ok = false, reason = "the predicate already held at step 1" },
    entry("LP", true, 7, 7),
  }
  H.assert.eq(table.concat(a.refused, ","), "none")
  H.assert.eq(#a.missed, 0)
  H.assert.eq(a.best.label, "LP")
end)

H.test("sweep: EVERY outcome refused is a refusal, not 'LP won'", function()
  local a = MO.answer{
    { label = "none", ok = false, reason = "the predicate already held at step 1" },
    { label = "LP",   ok = false, reason = "the predicate already held at step 1" },
  }
  H.assert.eq(a.ok, false)
  H.assert.ok(tostring(a.reason):find("already held", 1, true) ~= nil,
    "and it carries the reason forward rather than inventing one")
end)

H.test("sweep: one distinct signature across many candidates is VACUOUS", function()
  -- Perturbation 6, and the check the whole search half needs. This is what
  -- injection failing for the varied player looks like (macro.drives(0) false):
  -- every arm is byte-identical to the baseline, so every arm agrees, and
  -- without this count it reads as a clean unanimous result.
  local a = MO.answer{ entry("none", false, nil, nil),
                       entry("LP", false, nil, nil),
                       entry("HP", false, nil, nil) }
  H.assert.eq(a.signatures, 1)
  H.assert.eq(a.vacuous, true)
  H.assert.ok(MO.describe_answer(a):find("VACUOUS", 1, true) ~= nil,
    "and the log line leads with it, not with 'NONE landed'")
end)

H.test("sweep: a SINGLE candidate is not vacuous for being alone", function()
  -- One arm trivially has one signature. Calling that vacuous would fire on
  -- every deliberate single-candidate question and train the reader to ignore it.
  local a = MO.answer{ entry("HP", true, 5, 5) }
  H.assert.eq(a.signatures, 1)
  H.assert.eq(a.vacuous, false)
end)

H.test("sweep: candidates landing on one step but splitting differently are NOT vacuous", function()
  -- Perturbation 4. Six buttons with identical startup but different animations
  -- is a real unanimous result, and a signature over the outcome alone would
  -- call it vacuous and hide it.
  local a = MO.answer{ entry("LP", true, 6, 6), entry("HP", true, 6, 9) }
  H.assert.eq(a.signatures, 2)
  H.assert.eq(a.vacuous, false)
end)

H.test("sweep: a landing with no step is refused rather than ranked", function()
  local a = MO.answer{ { label = "HP", ok = true, landed = true } }
  H.assert.eq(a.ok, false, "a landing without a step cannot be ranked, and "
    .. "defaulting it to 1 would make it win every sweep")
end)

H.test("sweep: an unlabelled entry is refused", function()
  H.assert.eq(MO.answer{ { ok = true, landed = false } }.ok, false)
  H.assert.eq(MO.answer{ { label = "", ok = true, landed = false } }.ok, false)
end)

H.test("sweep: describe_answer names the winner, the step and the tallies", function()
  local line = MO.describe_answer(MO.answer{
    entry("none", false, nil, nil), entry("LP", true, 9, 9), entry("HP", true, 5, 6) })
  H.assert.ok(line:find("HP", 1, true) ~= nil, "the winner")
  H.assert.ok(line:find("step 5", 1, true) ~= nil, "the step it landed on")
  H.assert.ok(line:find("landed 2", 1, true) ~= nil, "and the tallies")
  H.assert.eq(MO.describe_answer(nil), "NO ANSWER: not a verdict")
end)
