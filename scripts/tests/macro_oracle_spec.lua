--[[
  Spec for scripts/state/macro-oracle.lua.

    lua scripts/tests/run.lua

  PASS: every `oracle:` case green inside the full suite. There is no summary
  number to trust here -- each case is named for the specific way a plausible
  implementation quietly does the wrong thing, so a failing line names the
  defect rather than an assertion.

  THE THREE THINGS THAT WOULD MAKE THIS DECORATION, and are therefore tested
  directly rather than assumed:

    * a plan shorter than the step budget. The C++ stages nothing past the end
      of `inputs`, so the tail of a short plan is LIVE input -- not neutral.
      A padder that pads to the document's length instead of the budget's
      passes any test that only counts rows it recognises.
    * a variant that writes through to the baseline. Sharing row tables is the
      obvious implementation and it is wrong in a way nothing downstream can
      see: the "baseline" run would be the variant.
    * a comparison of nothing. An empty loop returns "no differences found",
      which reads as "the input made no difference" -- a real-sounding finding
      produced by comparing zero steps.

  PERTURB IT TO TRUST IT. A check that cannot fail reads exactly like a passing
  one, so six deliberate breakages were applied to macro-oracle.lua and each was
  confirmed to turn these cases red [MEASURED 2026-08-06]. If you change the
  module, break one of these on purpose first.

    perturbation                                          cases that went red
    1  plan() stops at the document's end, no padding      3
    2  variant() shares row tables instead of copying      1
    3  the zero-steps guard removed                        1
    3b BOTH vacuity guards removed -- this is the real     3, and the log line
       failure mode: "EQUAL over 0 step(s) x 0 watch(es)"     reads as a finding
    4  runs of different lengths prefix-compared           1
    5  normalize() defaults `drawn` to false               2
]]

local H  = require("harness")
local MO = require("scripts.state.macro-oracle")

-- A fake macro document in macro.get_row's shape: 0-BASED, nil past the end.
-- Same seam scripts/tests/fill_policy_spec.lua uses for the same reason.
local function doc(rows)
  return {
    get_row = function(i) return rows[i + 1] end,
    row_count = function() return #rows end,
  }
end

local function btn(...)
  local t, args = {}, { ... }
  for i = 1, 6 do t[i] = args[i] and true or false end
  return t
end

-- A press of LP on P1, as a row.
local function lp_row(dir)
  return { p1 = { dir = dir or 5, buttons = btn(true) } }
end

-- ------------------------------------------------------- the row contract --

H.test("oracle: normalize reproduces readRow's defaults exactly", function()
  -- These four defaults are not opinions -- they are what lua_macro.cpp's
  -- readRow() does with a missing field, and a module that disagreed would
  -- describe a row differently from the machine that injects it.
  local r = MO.normalize(nil)
  H.assert.eq(r.p1.dir, 5, "dir defaults to numpad neutral, not 0")
  H.assert.eq(r.p2.dir, 5)
  H.assert.eq(r.p1.buttons[1], false, "buttons default unpressed")
  H.assert.eq(#r.p1.buttons, 6, "all six buttons are spelled out")
  H.assert.eq(r.p1.open, false, "a row answers for its players unless it says otherwise")
  H.assert.eq(r.drawn, true, "drawn defaults TRUE -- a nil-to-false coercion is wrong here")
end)

H.test("oracle: normalize keeps an explicit drawn = false", function()
  -- The failure this guards: `(row.drawn == nil) and true or row.drawn` reads
  -- naturally and returns nil for an explicit false.
  H.assert.eq(MO.normalize({ drawn = false }).drawn, false)
  H.assert.eq(MO.normalize({ drawn = true }).drawn, true)
end)

H.test("oracle: rows_equal compares a partial row against its explicit form", function()
  -- They inject identically, so they must compare equal -- otherwise the
  -- `changed` flag disagrees with the machine.
  H.assert.ok(MO.rows_equal({ p1 = { dir = 6 } },
                            { p1 = { dir = 6, buttons = btn(), open = false },
                              p2 = { dir = 5, buttons = btn(), open = false },
                              drawn = true }),
    "a partial row and its explicit equivalent are the same input")
  H.assert.ok(not MO.rows_equal({ p1 = { dir = 6 } }, { p1 = { dir = 4 } }),
    "and a different direction is not")
  H.assert.ok(not MO.rows_equal(lp_row(), MO.neutral_row()),
    "nor is a press against nothing")
  H.assert.ok(not MO.rows_equal({ p1 = { open = true } }, { p1 = { open = false } }),
    "open is part of the input: it decides whether the row answers at all")
end)

-- ------------------------------------------------------- the plan builder --

H.test("oracle: a plan is exactly `steps` rows, whatever the document's length", function()
  local p = MO.plan(doc({ lp_row(), lp_row(), lp_row() }), { steps = 6 })
  H.assert.eq(p.steps, 6)
  H.assert.eq(#p.rows, 6, "one row per step -- see header: a short plan means "
    .. "LIVE input for the tail, not neutral")
  H.assert.eq(p.taken, 3, "three came from the document")
  H.assert.eq(p.padded, 3, "and three are padding, counted rather than implied")
end)

H.test("oracle: the padding is neutral and CLOSED, so the tail is reproducible", function()
  local p = MO.plan(doc({ lp_row() }), { steps = 3 })
  for s = 2, 3 do
    H.assert.eq(p.rows[s].p1.dir, 5)
    H.assert.eq(p.rows[s].p1.buttons[1], false)
    -- An OPEN padding row would hand the tail back to live input, which is the
    -- exact failure padding exists to prevent.
    H.assert.eq(p.rows[s].p1.open, false, "padding answers for the player")
    H.assert.eq(p.rows[s].p2.open, false)
  end
end)

H.test("oracle: a document longer than the budget is TRUNCATED and says so", function()
  local rows = {}
  for i = 1, 10 do rows[i] = lp_row() end
  local p = MO.plan(doc(rows), { steps = 4 })
  H.assert.eq(#p.rows, 4)
  H.assert.eq(p.taken, 4)
  H.assert.eq(p.padded, 0)
  H.assert.eq(p.truncated, 6, "six document rows the budget did not reach")
end)

H.test("oracle: truncated is nil, not 0, when the document cannot say its length", function()
  -- "nothing was dropped" and "cannot tell" are different answers, and one of
  -- them must not read as reassurance.
  local d = { get_row = function(i) return i < 2 and lp_row() or nil end }
  local p = MO.plan(d, { steps = 4 })
  H.assert.eq(p.truncated, nil)
  H.assert.eq(p.taken, 2)
end)

H.test("oracle: `from` starts the plan at a macro row, 0-based", function()
  local rows = { lp_row(1), lp_row(2), lp_row(3), lp_row(4) }
  local p = MO.plan(doc(rows), { steps = 2, from = 2 })
  H.assert.eq(p.rows[1].p1.dir, 3, "row index 2 is the THIRD row")
  H.assert.eq(p.rows[2].p1.dir, 4)
  H.assert.eq(p.truncated, 0, "from=2 leaves 2 reachable rows, and both fit")
end)

H.test("oracle: `from` past the end gives an all-padding plan with taken = 0", function()
  -- taken == 0 is the non-vacuity number. The rollout would still run, still
  -- restore, and report a future no recording contributed to.
  local p = MO.plan(doc({ lp_row() }), { steps = 3, from = 50 })
  H.assert.eq(p.taken, 0, "nothing came from the document")
  H.assert.eq(p.padded, 3)
  H.assert.eq(p.truncated, 0, "and nothing was dropped either -- there was nothing there")
end)

H.test("oracle: open rows are CLOSED by default, and counted", function()
  -- injectRow skips an open player, so an open row replayed in a rollout takes
  -- live input for that player -- unreproducible, and invisible in the plan.
  local rows = {
    { p1 = { dir = 6, open = true }, p2 = { dir = 5, open = true } },
    { p1 = { dir = 6, open = false } },
  }
  local p = MO.plan(doc(rows), { steps = 2 })
  H.assert.eq(p.rows[1].p1.open, false)
  H.assert.eq(p.rows[1].p2.open, false)
  H.assert.eq(p.closed, 2, "two player-slots were closed, and the plan says so")
  H.assert.eq(p.rows[1].p1.dir, 6, "closing does not disturb what was recorded")
end)

H.test("oracle: close_open = false leaves the pass-through alone", function()
  local rows = { { p1 = { dir = 6, open = true } } }
  local p = MO.plan(doc(rows), { steps = 1, close_open = false })
  H.assert.eq(p.rows[1].p1.open, true)
  H.assert.eq(p.closed, 0)
end)

H.test("oracle: plan refuses a step budget that is not a positive integer", function()
  local d = doc({ lp_row() })
  for _, bad in ipairs({ 0, -1, 2.5 }) do
    H.assert.ok(not pcall(MO.plan, d, { steps = bad }),
      "steps = " .. tostring(bad) .. " must raise")
  end
  H.assert.ok(not pcall(MO.plan, d, {}), "a missing steps must raise")
  H.assert.ok(not pcall(MO.plan, {}, { steps = 1 }), "a doc with no get_row must raise")
  H.assert.ok(not pcall(MO.plan, d, { steps = 1, from = -1 }), "a negative from must raise")
end)

-- ------------------------------------------------------- 0-based/1-based --

H.test("oracle: step_of converts a 0-based macro row to a 1-based plan step", function()
  local p = MO.plan(doc({ lp_row(), lp_row(), lp_row(), lp_row() }),
                    { steps = 3, from = 1 })
  H.assert.eq(MO.step_of(p, 1), 1, "the window's first row is step 1")
  H.assert.eq(MO.step_of(p, 3), 3)
  H.assert.eq(MO.step_of(p, 0), nil, "before the window: no step")
  H.assert.eq(MO.step_of(p, 4), nil, "past the window: no step")
end)

-- --------------------------------------------------- the variant applier --

H.test("oracle: a variant does NOT write through to the baseline", function()
  -- The property this whole feature rests on: baseline and variant must both
  -- be runnable. Sharing row tables is the obvious implementation, and under
  -- it the "baseline" run IS the variant, silently.
  local base = MO.plan(doc({ lp_row(), lp_row(), lp_row() }), { steps = 3 })
  local var  = MO.variant(base, 2, { p1 = { dir = 2, buttons = btn(false, false, true) } })

  H.assert.eq(var.rows[2].p1.dir, 2, "the variant took the change")
  H.assert.eq(var.rows[2].p1.buttons[3], true)
  H.assert.eq(base.rows[2].p1.dir, 5, "the baseline's row is untouched")
  H.assert.eq(base.rows[2].p1.buttons[1], true, "including its buttons")
  H.assert.eq(base.rows[2].p1.buttons[3], false)

  -- And no ALIASING anywhere else either: mutating an untouched variant row
  -- must not reach the baseline.
  var.rows[1].p1.dir = 9
  H.assert.eq(base.rows[1].p1.dir, 5, "untouched rows are copies too, not shared")
  H.assert.ok(base.rows ~= var.rows, "and the arrays are distinct objects")
end)

H.test("oracle: a variant reports what it replaced, by plan step and macro row", function()
  local base = MO.plan(doc({ lp_row(), lp_row(), lp_row(), lp_row() }),
                       { steps = 2, from = 2 })
  local var  = MO.variant(base, 2, { p1 = { dir = 4 } })
  H.assert.eq(var.variant.step, 2, "the plan step")
  H.assert.eq(var.variant.row_index, 3, "and the macro row it corresponds to (from + step - 1)")
  H.assert.eq(var.variant.before.p1.buttons[1], true, "what was there")
  H.assert.eq(var.variant.after.p1.dir, 4, "and what replaced it")
  H.assert.eq(var.variant.changed, true)
end)

H.test("oracle: an identity variant is a VALID CONTROL, flagged changed = false", function()
  -- DESIGN DECISION 2. Making this an error would delete the only check that
  -- can detect a non-deterministic rollout, in exchange for catching a typo.
  local base = MO.plan(doc({ lp_row() }), { steps = 2 })
  local var  = MO.variant(base, 1, base.rows[1])
  H.assert.eq(var.variant.changed, false, "it changed nothing, and says so")
  H.assert.ok(MO.rows_equal(var.rows[1], base.rows[1]), "the row is the same input")
  H.assert.eq(#var.rows, base.steps, "and it is still a complete, runnable plan")
end)

H.test("oracle: a variant OUTSIDE the plan's window raises", function()
  -- The other half of DESIGN DECISION 2's asymmetry: an out-of-range variant
  -- changes nothing AND cannot say so meaningfully, so the comparison would
  -- report a confident "equal" for an experiment that never ran.
  local base = MO.plan(doc({ lp_row() }), { steps = 3 })
  H.assert.ok(not pcall(MO.variant, base, 0, lp_row()), "step 0 must raise")
  H.assert.ok(not pcall(MO.variant, base, 4, lp_row()), "past the last step must raise")
  H.assert.ok(not pcall(MO.variant, base, 1.5, lp_row()), "a fractional step must raise")
  H.assert.ok(not pcall(MO.variant, {}, 1, lp_row()), "a non-plan must raise")
  -- The boundaries themselves are IN range -- an off-by-one in the guard would
  -- reject the first or last row, which are the two most interesting ones.
  H.assert.ok(pcall(MO.variant, base, 1, lp_row()), "step 1 is inside")
  H.assert.ok(pcall(MO.variant, base, 3, lp_row()), "and so is the last step")
end)

-- -------------------------------------------------------- the comparison --

-- Rollout results are per-step arrays in watch order. Two watches here.
local function result(steps) return { rows = steps } end

H.test("oracle: two identical runs are ok and EQUAL", function()
  local a = result({ { 1, 10 }, { 1, 11 }, { 2, 12 } })
  local b = result({ { 1, 10 }, { 1, 11 }, { 2, 12 } })
  local v = MO.diverge(a, b, { names = { "atk", "x" } })
  H.assert.eq(v.ok, true)
  H.assert.eq(v.equal, true)
  H.assert.eq(v.steps, 3)
  H.assert.eq(v.watches, 2)
  H.assert.eq(v.first, nil)
  H.assert.eq(v.differing_steps, 0)
end)

H.test("oracle: the FIRST divergence is reported, by step and by watch", function()
  local a = result({ { 1, 10 }, { 1, 11 }, { 2, 12 }, { 2, 13 } })
  local b = result({ { 1, 10 }, { 1, 11 }, { 2, 99 }, { 5, 99 } })
  local v = MO.diverge(a, b, { names = { "atk", "x" } })
  H.assert.eq(v.ok, true)
  H.assert.eq(v.equal, false)
  H.assert.eq(v.first.step, 3, "step 3 is where they part")
  H.assert.eq(v.first.watch, 2, "and it is the second watch that moved first")
  H.assert.eq(v.first.name, "x", "reported by name, not by index")
  H.assert.eq(v.first.a, 12)
  H.assert.eq(v.first.b, 99)
  H.assert.eq(v.differing_steps, 2, "two of four steps differ somewhere")
end)

H.test("oracle: within one step, the LOWEST watch index wins the tie", function()
  -- Both watches change on the same step; `first` must be deterministic, or
  -- two runs of the same comparison report different answers.
  local a = result({ { 1, 1 }, { 1, 1 } })
  local b = result({ { 1, 1 }, { 2, 2 } })
  local v = MO.diverge(a, b, { names = { "atk", "x" } })
  H.assert.eq(v.first.watch, 1)
  H.assert.eq(v.first.name, "atk")
end)

H.test("oracle: per_watch gives the first divergence for EACH address", function()
  -- One address moving is a different finding from all of them moving, and the
  -- first-overall alone cannot tell them apart.
  local a = result({ { 1, 1, 1 }, { 1, 1, 1 }, { 1, 1, 1 } })
  local b = result({ { 1, 1, 1 }, { 1, 2, 1 }, { 3, 2, 1 } })
  local v = MO.diverge(a, b, { names = { "atk", "x", "sub" } })
  H.assert.eq(v.per_watch[1].step, 3, "watch 1 first differs at step 3")
  H.assert.eq(v.per_watch[2].step, 2, "watch 2 at step 2")
  H.assert.eq(v.per_watch[3], nil, "and watch 3 never differs at all")
  H.assert.eq(v.first.step, 2, "the first overall is watch 2's")
end)

H.test("oracle: comparing ZERO steps is NOT 'equal' -- it is uncomparable", function()
  -- The failure this exists to stop: an empty loop finds no differences, which
  -- reads as "the input made no difference". A real-sounding finding produced
  -- by comparing nothing.
  local v = MO.diverge(result({}), result({}))
  H.assert.eq(v.ok, false)
  H.assert.eq(v.equal, nil, "not true, and not false either -- there is no answer")
  H.assert.ok(v.reason and v.reason:find("zero steps"), "and it says why: " .. tostring(v.reason))
end)

H.test("oracle: zero WATCHED ADDRESSES is uncomparable too", function()
  -- Same vacuity one level down: every step agrees by having nothing to
  -- disagree about.
  local v = MO.diverge(result({ {}, {} }), result({ {}, {} }))
  H.assert.eq(v.ok, false)
  H.assert.eq(v.equal, nil)
  H.assert.ok(v.reason and v.reason:find("zero watched"), tostring(v.reason))
end)

H.test("oracle: runs of different lengths are REFUSED, not prefix-compared", function()
  -- "They first differ at step 41" computed from a 60-step run and a 40-step
  -- run is fabricated: step 41 of the shorter run does not exist.
  local v = MO.diverge(result({ { 1 }, { 1 }, { 1 } }), result({ { 1 }, { 1 } }))
  H.assert.eq(v.ok, false)
  H.assert.eq(v.equal, nil)
  H.assert.ok(v.reason and v.reason:find("step count differs"), tostring(v.reason))
end)

H.test("oracle: a ragged watch count is a defect, not a divergence", function()
  local v = MO.diverge(result({ { 1, 2 }, { 1 } }), result({ { 1, 2 }, { 1, 2 } }))
  H.assert.eq(v.ok, false)
  H.assert.ok(v.reason and v.reason:find("ragged"), tostring(v.reason))
end)

H.test("oracle: a missing result is uncomparable and names which side", function()
  H.assert.eq(MO.diverge(nil, result({ { 1 } })).ok, false)
  H.assert.ok(MO.diverge(nil, result({ { 1 } })).reason:find("baseline"))
  H.assert.ok(MO.diverge(result({ { 1 } }), nil).reason:find("variant"))
end)

H.test("oracle: a bare array of steps compares the same as a rollout result", function()
  -- So a spec (or a reducer over a saved .ndjson) can compare literals without
  -- fabricating a rollout result around them.
  local v = MO.diverge({ { 1 }, { 2 } }, { { 1 }, { 3 } }, { names = { "sub" } })
  H.assert.eq(v.ok, true)
  H.assert.eq(v.first.step, 2)
  H.assert.eq(v.first.name, "sub")
end)

-- ------------------------------------------------------------- the watch --

H.test("oracle: watch keeps names in the SAME ORDER as the addresses", function()
  -- Order is the contract: spec.rollout returns each step in watch order, so a
  -- names array out of step reports every divergence under the wrong address.
  local arg, names = MO.watch({
    { key = "atk", addr = 0xFF8000, size = 1 },
    { key = "x",   addr = 0xFF8010, size = 2 },
  })
  H.assert.eq(#arg, 2)
  H.assert.eq(arg[1].addr, 0xFF8000)
  H.assert.eq(arg[1].size, 1)
  H.assert.eq(arg[2].size, 2)
  H.assert.same(names, { "atk", "x" })
end)

H.test("oracle: watch defaults size to 1 and names an unnamed address", function()
  local arg, names = MO.watch({ { addr = 0xFF8000 } })
  H.assert.eq(arg[1].size, 1)
  H.assert.eq(names[1], "w1", "an unnamed watch still reports under something")
end)

-- ------------------------------------------------------------- rendering --

H.test("oracle: describe renders each of the three verdict kinds distinguishably", function()
  local eq = MO.describe(MO.diverge(result({ { 1 } }), result({ { 1 } })))
  H.assert.ok(eq:find("EQUAL"), eq)
  H.assert.ok(eq:find("1 step"), eq)

  local diff = MO.describe(MO.diverge(result({ { 1 }, { 1 } }), result({ { 1 }, { 4 } }),
                                      { names = { "sub" } }))
  H.assert.ok(diff:find("DIVERGE at step 2"), diff)
  H.assert.ok(diff:find("sub"), diff)
  H.assert.ok(diff:find("1 %-> 4"), diff)

  local bad = MO.describe(MO.diverge(result({}), result({})))
  H.assert.ok(bad:find("UNCOMPARABLE"), bad)
  -- The three must not be confusable by a grep over a log.
  H.assert.ok(not eq:find("DIVERGE") and not diff:find("EQUAL"),
    "an EQUAL line and a DIVERGE line share no keyword")
end)

H.test("oracle: describe survives a verdict it was not given", function()
  H.assert.ok(MO.describe(nil):find("UNCOMPARABLE"))
end)

-- ------------------------------------------------- end to end, still pure --

H.test("oracle: plan -> variant -> diverge, the whole flow with no emulator", function()
  -- The shape verify_macro_oracle.lua runs live, with the rollout faked by a
  -- function of the plan. It exists so the WIRING is checked offline: a probe
  -- that mis-wires these three is a probe whose failure needs a game to see.
  local rows = { lp_row(), lp_row(), lp_row(), lp_row() }
  local base = MO.plan(doc(rows), { steps = 4 })

  -- A stand-in for the machine: watch 1 is "was HP pressed", watch 2 is a
  -- counter that starts moving one step after it was.
  local function fake_rollout(plan)
    local out, latched = {}, false
    for s = 1, plan.steps do
      local hp = plan.rows[s].p1.buttons[3]
      out[s] = { hp and 1 or 0, latched and 7 or 0 }
      if hp then latched = true end
    end
    return { rows = out }
  end

  local a = fake_rollout(base)

  -- THE CONTROL FIRST. An identity variant must produce an EQUAL verdict; if
  -- it does not, nothing below means anything.
  local same_v = MO.diverge(a, fake_rollout(MO.variant(base, 3, base.rows[3])),
                            { names = { "hp", "n" } })
  H.assert.eq(same_v.ok, true)
  H.assert.eq(same_v.equal, true, "the identity control agrees -- the null hypothesis holds")

  -- THEN THE COUNTERFACTUAL.
  local var = MO.variant(base, 3, { p1 = { dir = 5, buttons = btn(false, false, true) } })
  H.assert.eq(var.variant.changed, true, "non-vacuity: the variant really differs")
  local v = MO.diverge(a, fake_rollout(var), { names = { "hp", "n" } })
  H.assert.eq(v.ok, true)
  H.assert.eq(v.equal, false)
  H.assert.eq(v.first.step, 3, "the press itself shows at step 3")
  H.assert.eq(v.first.name, "hp")
  H.assert.eq(v.per_watch[2].step, 4, "and its consequence one step later")
  H.assert.eq(MO.step_of(base, v.first.step - 1 + base.from), 3,
    "the divergence step maps back to a macro row the caller can name")
end)
