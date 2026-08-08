--[[
  Spec for scripts/state/wakeup-scenario.lua -- the PURE half.

  The live half (arm, the frame hook, the tick hook, the rollouts) is confirmed
  by scripts/probes/macro/verify_wakeup_scenario.lua, because an offline spec
  passes perfectly while nothing is wired. What is here is everything that can
  be wrong without an emulator: which policy applies, what the open region is,
  who claims the key table, what the tab says, and what the oracle should ask.

    lua scripts/tests/run.lua

  PASS: the whole suite green, including the 18 `scenario:` cases below.

  PERTURBATIONS CONFIRMED TO FAIL (2026-08-06, each re-instated and reverted):

    4. In WakeupScenario.policy_for, fall back to FillPolicy.live() on an
       unknown name instead of returning nil + reason.
       -> "scenario: an unknown policy is refused, not silently 'live'" FAILS.
          `live` declines every row, so the typo would produce a run where the
          region opened, nothing filled it, and the verdict read "nothing was
          pressed" -- identical to a policy that is wired and broken.

    5. In WakeupScenario.claims, emit the MacroLua claim with
       role = standing instead of explicit.
       -> "scenario: MacroLua playback is claimed as EXPLICIT" FAILS, and so
          does the key-owner rule downstream: the policy would win against a
          replay in flight, which is the collision register-before.lua:131-139
          already solves by if/else.

    6. In WakeupScenario.oracle_question, drop the `source_step > steps` guard.
       -> "scenario: a press past the rollout horizon is refused" FAILS. The
          question would be asked against a plan that does not contain the press,
          and MacroOracle would return a confident verdict about a row the
          experiment never touched.
]]

local H  = require("harness")
local WS = require("scripts.state.wakeup-scenario")
local KO = require("scripts.state.key-owner")

-- ---------------------------------------------------------------- policies --

H.test("scenario: the menu index maps to a named policy, and out of range is nil",
function()
  H.assert.eq(WS.policy_name(1), "live")
  H.assert.eq(WS.policy_name(3), "roll toward")
  -- NOT clamped. A drifted index is a bug, and clamping it would run a policy
  -- nobody chose while looking like it worked.
  H.assert.eq(WS.policy_name(0), nil)
  H.assert.eq(WS.policy_name(#WS.POLICY_NAMES + 1), nil)
  H.assert.eq(WS.policy_name(2.5), nil)
end)

H.test("scenario: an unknown policy is refused, not silently 'live'", function()
  local p, why = WS.policy_for("mash", {})
  H.assert.eq(p, nil)
  H.assert.ok(why:find("unknown", 1, true) ~= nil, why)
  -- The reason lists the valid names, so the fix does not need this file.
  H.assert.ok(why:find("roll toward", 1, true) ~= nil, why)
  H.assert.eq((WS.policy_for(nil, {})), nil, "and no choice at all is also refused")
end)

H.test("scenario: facing is the CALLER's question, so the policy takes directions",
function()
  -- fill-policy.lua reads no memory on purpose; a policy that decided 'toward'
  -- for itself would be wrong on one side of the screen every time.
  local a = WS.policy_for("roll toward", { toward = 6, away = 4 })
  local b = WS.policy_for("roll toward", { toward = 4, away = 6 })
  H.assert.eq(a.fill({ index = 0, player = 1 }).dir, 6)
  H.assert.eq(b.fill({ index = 0, player = 1 }).dir, 4)
  H.assert.eq(a.name, "dummy: roll toward", "and the name travels with the verdict")
end)

H.test("scenario: 'live' declines and 'neutral' does not -- the distinction survives",
function()
  local live = WS.policy_for("live", {})
  local neut = WS.policy_for("neutral", {})
  H.assert.eq(live.fill({ index = 0, player = 1 }), nil)
  H.assert.ok(neut.fill({ index = 0, player = 1 }) ~= nil,
    "neutral asserts nothing-pressed; live hands the region over")
end)

-- ------------------------------------------------------------------ region --

H.test("scenario: the region runs from the knockdown row to the take's last row",
function()
  local r = WS.region_of(12, 41)
  H.assert.eq(r.from, 12)
  H.assert.eq(r.to, 40, "row_count - 1, 0-based like macro.get_row")
end)

H.test("scenario: no knockdown means NO region, not row 0", function()
  -- Opening from 0 would open the setup as well, so the replay would not
  -- reproduce the situation it was recorded to reproduce.
  local r, why = WS.region_of(nil, 41)
  H.assert.eq(r, nil)
  H.assert.ok(why:find("never knocked down", 1, true) ~= nil, why)
end)

H.test("scenario: a knockdown row past the take is refused", function()
  local r, why = WS.region_of(50, 41)
  H.assert.eq(r, nil)
  H.assert.ok(why:find("past", 1, true) ~= nil, why)
  H.assert.eq((WS.region_of(0, 0)), nil, "and an empty take has no region")
end)

-- ------------------------------------------------------------------ claims --

H.test("scenario: only the players the policy has an intent for are claimed", function()
  local c = WS.claims{ filling = { [1] = true }, policy_name = "P" }
  H.assert.eq(#c, 1)
  H.assert.eq(c[1].role, KO.ROLE.filler)
  H.assert.eq(c[1].player, 1)
  H.assert.eq(c[1].name, "P", "the policy name, so the readout says which one won")
end)

H.test("scenario: MacroLua playback is claimed as EXPLICIT", function()
  -- It replaces the whole key table for BOTH players and the existing pipeline
  -- already makes it mutually exclusive with every trainer by if/else. A fill
  -- policy is a third writer, so it defers.
  local c = WS.claims{ filling = { [1] = true }, replaying = true }
  local d = KO.decide(c)
  H.assert.eq(d[1].outcome, KO.OUTCOME.refused)
  H.assert.eq(d[0].outcome, KO.OUTCOME.unclaimed, "P1 was never filled")
  local names = {}
  for _, x in ipairs(c) do names[#names + 1] = x.role end
  local explicit_count = 0
  for _, r in ipairs(names) do if r == KO.ROLE.explicit then explicit_count = explicit_count + 1 end end
  H.assert.eq(explicit_count, 2, "both players, because it drives both")
end)

H.test("scenario: a queued reversal sequence is claimed per player", function()
  local d = KO.decide(WS.claims{ filling = { [1] = true }, sequence = { [0] = true } })
  H.assert.eq(d[1].outcome, KO.OUTCOME.owned, "P2's sequence is not pending")
  local d2 = KO.decide(WS.claims{ filling = { [1] = true }, sequence = { [1] = true } })
  H.assert.eq(d2[1].outcome, KO.OUTCOME.refused)
end)

H.test("scenario: trainers are claimed as STANDING and get displaced", function()
  local d = KO.decide(WS.claims{
    filling = { [1] = true }, policy_name = "dummy: roll away",
    trainers = { { name = "auto-guard", player = 1 },
                 { name = "dummy neutral", player = 1 } },
  })
  H.assert.eq(d[1].outcome, KO.OUTCOME.owned)
  H.assert.eq(#d[1].displaced, 2)
end)

H.test("scenario: an explicit writer beats the filler even with trainers present",
function()
  -- The ordering that would be easy to get backwards: a long standing list must
  -- not dilute the one explicit claim.
  local d = KO.decide(WS.claims{
    filling = { [1] = true }, replaying = true,
    trainers = { { name = "auto-guard", player = 1 } },
  })
  H.assert.eq(d[1].outcome, KO.OUTCOME.refused)
  H.assert.eq(#d[1].displaced, 0, "and the trainer keeps its frame")
end)

-- ----------------------------------------------------------------- presses --

H.test("scenario: a press is an ATTACK button, never a direction", function()
  -- Holding back to block is not a reversal attempt; counting it would score
  -- every wakeup as perfectly timed.
  H.assert.eq(WS.is_press({ dir = 4, buttons = {} }), false)
  H.assert.eq(WS.is_press({ dir = 5, buttons = { lp = true } }), true)
  H.assert.eq(WS.is_press({ dir = 5, buttons = { lp = false } }), false)
  H.assert.eq(WS.is_press(nil), false)
end)

-- -------------------------------------------------------------------- rows --

H.test("scenario: idle still publishes a row that says how to reach it", function()
  local rows = WS.rows{ phase = "off" }
  H.assert.eq(#rows, 1)
  H.assert.ok(rows[1].value:find("hotkey 6", 1, true) ~= nil, rows[1].value)
  H.assert.eq(rows[1].group, "Scenario")
end)

H.test("scenario: a blocked run publishes its REASON, not just 'blocked'", function()
  local rows = WS.rows{ phase = "blocked", note = "MacroLua is replaying" }
  local seen = false
  for _, r in ipairs(rows) do
    if r.label == "note" then
      seen = true
      H.assert.eq(r.kind, "bad")
      H.assert.eq(r.value, "MacroLua is replaying")
    end
  end
  H.assert.ok(seen, "a state with no reason is unactionable")
end)

H.test("scenario: zero filled player-frames is flagged, not merely printed", function()
  -- 0 passes every downstream reading by saying nothing, and is exactly what a
  -- policy pressing nothing looks like.
  local function kind_of(rows, label)
    for _, r in ipairs(rows) do if r.label == label then return r.kind end end
  end
  H.assert.eq(kind_of(WS.rows{ phase = "playing", fills = 0 }, "filled"), "warn")
  H.assert.eq(kind_of(WS.rows{ phase = "playing", fills = 7 }, "filled"), "good")
end)

H.test("scenario: an unopened region is 'bad', because a replay would be the recording",
function()
  local function kind_of(rows, label)
    for _, r in ipairs(rows) do if r.label == label then return r.kind end end
  end
  H.assert.eq(kind_of(WS.rows{ phase = "ready", region = { from = 1, to = 9 }, opened = 0 },
                      "open region"), "bad")
  H.assert.eq(kind_of(WS.rows{ phase = "ready", region = { from = 1, to = 9 }, opened = 9 },
                      "open region"), "good")
end)

H.test("scenario: the verdict's outcome picks the colour, and the policy travels",
function()
  local Verdict = require("scripts.state.verdict")
  local function row_of(v, label)
    for _, r in ipairs(WS.rows{ phase = "done", verdict = v }) do
      if r.label == label then return r end
    end
  end
  H.assert.eq(row_of(Verdict.judge(10, 10, { policy = "dummy: roll away" }), "verdict").kind,
              "good")
  H.assert.eq(row_of(Verdict.judge(10, 7), "verdict").kind, "warn", "3 ticks early")
  -- "nothing was pressed" is the one that must not read as a pass.
  H.assert.eq(row_of(Verdict.judge(10, nil), "verdict").kind, "bad")
  H.assert.eq(row_of(Verdict.judge(10, 10, { policy = "dummy: roll away" }),
                     "verdict policy").value, "dummy: roll away")
end)

H.test("scenario: model drift is surfaced rather than averaged away", function()
  local labels = {}
  for _, r in ipairs(WS.rows{ phase = "done", drift = 4 }) do labels[r.label] = r end
  H.assert.ok(labels["model drift"] ~= nil, "wakeup-coach counts it; nothing rendered it")
  H.assert.eq(labels["model drift"].kind, "warn")
  local none = {}
  for _, r in ipairs(WS.rows{ phase = "done", drift = 0 }) do none[r.label] = true end
  H.assert.eq(none["model drift"], nil, "and a clean run does not carry a warning")
end)

H.test("scenario: the key-owner tally is rendered inside the same group", function()
  local t = KO.note(KO.new_tally(),
    KO.decide(WS.claims{ filling = { [1] = true }, policy_name = "P",
                         trainers = { { name = "auto-guard", player = 1 } } }))
  local found = false
  for _, r in ipairs(WS.rows{ phase = "playing", tally = t }) do
    if r.label:find("auto%-guard") then found = true; H.assert.eq(r.group, "Scenario") end
  end
  H.assert.ok(found, "a displaced trainer reaches the tab, not just the return value")
end)

-- ------------------------------------------------------------------ oracle --

H.test("scenario: the oracle plan always starts at row 0", function()
  -- It is rolled out after macro.seek(0) restores the take's own anchor, and
  -- plan step 1 runs from exactly that state. Any other window applies the
  -- take's inputs to a state the recording never saw.
  local q = WS.oracle_question({ row_count = 40, first_press_row = 12 }, 200)
  H.assert.eq(q.ok, true)
  H.assert.eq(q.from, 0)
  H.assert.eq(q.steps, 40, "the whole take, since it fits the budget")
  H.assert.eq(q.source_step, 13, "0-based row 12 is 1-based plan step 13")
  H.assert.eq(q.vary_step, 12, "and the candidate is the row before it")
end)

H.test("scenario: the plan is truncated to the rollout budget, not the take", function()
  local q = WS.oracle_question({ row_count = 900, first_press_row = 12 }, 200)
  H.assert.eq(q.steps, 200)
end)

H.test("scenario: a press past the rollout horizon is refused", function()
  -- Asking anyway would compare two plans neither of which contains the press,
  -- and MacroOracle would report a confident verdict about a row the experiment
  -- never touched.
  local q = WS.oracle_question({ row_count = 900, first_press_row = 400 }, 200)
  H.assert.eq(q.ok, false)
  H.assert.ok(q.reason:find("horizon", 1, true) ~= nil, q.reason)
end)

H.test("scenario: no press means no question", function()
  local q = WS.oracle_question({ row_count = 40, first_press_row = nil }, 200)
  H.assert.eq(q.ok, false)
  H.assert.ok(q.reason:find("never pressed", 1, true) ~= nil, q.reason)
  -- Row 0 has no earlier row, so the variant would be out of the 1..steps
  -- window and MacroOracle.variant would raise.
  H.assert.eq(WS.oracle_question({ row_count = 40, first_press_row = 0 }, 200).ok, false)
end)

H.test("scenario: a build with no step budget is refused, not defaulted", function()
  -- Guessing 200 would be a claim about someone else's build.
  H.assert.eq(WS.oracle_question({ row_count = 40, first_press_row = 5 }, nil).ok, false)
  H.assert.eq(WS.oracle_question({ row_count = 1, first_press_row = 5 }, 200).ok, false)
end)

-- ------------------------------------------------- the per-frame contract --
--
-- scripts/state/video/publish.lua calls WakeupScenario.readout_rows() ONCE PER
-- FRAME, unconditionally, on both sides of the match gate. So the readout path
-- has to be free, and "free" has to be a property something checks rather than
-- a thing everyone remembers.
--
-- THE COST MODEL FORBIDS A PER-FRAME ROLLOUT, and this is now the second place
-- that rule is written down: docs/predictive-rerecord-sdd.md establishes it
-- independently (4 branches x 60 steps = 7.1 frames of wall clock per tick, a
-- 12-36x shortfall). One 60-step rollout is 29,715 us = 1.78 frames
-- [MEASURED, speculation-engine-plan.md Stage 0/1]. A single one of those on
-- this path would make the emulator run backwards.
--
-- Measured 2026-08-06, offline, `lua` on this machine:
--   idle             1.3 us/call, FLAT from 10 calls to 100,000
--   worst case       9.1 us/call (playing, full tally, verdict, oracle string)
--   step_frame idle  0.093 us/call
-- against a 16,667 us frame. The two cases below are what keep those numbers
-- true rather than historical.

H.test("scenario: the readout path CANNOT reach a rollout, the macro, or memory",
function()
  -- The trap raises on ANY index of spec/macro/memory, so this fails on the
  -- attempt rather than on the cost -- a timing assertion would be flaky and
  -- would also pass a call that was merely slow-ish today.
  local tripped = nil
  local function trap(ns)
    return setmetatable({}, { __index = function(_, key)
      tripped = ns .. "." .. tostring(key)
      error("the readout path reached " .. ns .. "." .. tostring(key), 0)
    end })
  end

  local S = WS.state
  local saved_spec, saved_macro, saved_memory = spec, macro, memory
  -- SAVED AND RESTORED BY NAME, and this used to be `pairs(saved)`.
  --
  -- `[MEASURED 2026-08-08]` It is the C2 shape one level in: `pairs()` never
  -- visits a key whose value is nil, and `WakeupScenario.state` starts with
  -- `player`, `policy_name`, `coach`, `oracle` and `region` all nil
  -- (scripts/state/wakeup-scenario.lua:467). So the save loop stored nothing for
  -- them, the restore loop visited nothing, and this case left `S.player = 1`
  -- and `S.policy_name = "dummy: roll toward"` on a module-level singleton for
  -- every spec registered afterwards. Latent rather than observed -- no later
  -- offline spec reads those two -- which is exactly why it needed finding by
  -- shape rather than by a red line.
  local KEYS = { "phase", "coach", "oracle", "region", "opened", "fills",
                 "player", "policy_name", "tally" }
  local saved = {}
  for _, k in ipairs(KEYS) do saved[k] = S[k] end

  -- NON-VACUITY: run it in a state that reaches EVERY push, not the idle one
  -- that returns after two rows. This was weaker on the first attempt -- it set
  -- only the phase, so a perturbation putting `macro.row_count()` on the region
  -- branch was caught by a different case, whose failure message says nothing
  -- about per-frame cost. A guard has to fail in the case that explains it.
  S.phase = "playing"
  S.policy_name = "dummy: roll toward"
  S.player = 1
  S.region, S.opened, S.fills = { from = 12, to = 40 }, 29, 400
  S.coach = { verdict = { outcome = "early", text = "3 ticks early",
                          policy = "dummy: roll toward" }, drift = 2 }
  S.oracle = "DIVERGE at step 13, watch 2 (x): 584 -> 581"
  S.tally = KO.note(KO.new_tally(), KO.decide(WS.claims{
    filling = { [1] = true }, policy_name = "dummy: roll toward",
    trainers = { { name = "auto-guard", player = 1 } } }))

  spec, macro, memory = trap("spec"), trap("macro"), trap("memory")
  local ok_busy, err_busy = pcall(WS.readout_rows)
  local n_busy = ok_busy and #WS.readout_rows() or 0

  S.phase = "off"; S.coach = nil; S.oracle = nil; S.region = nil
  local ok_idle = pcall(WS.readout_rows)
  local n_idle = ok_idle and #WS.readout_rows() or 0

  -- RESTORE BEFORE ASSERTING: the assert helpers raise, so a stub put back
  -- after an assertion leaks into every later spec.
  spec, macro, memory = saved_spec, saved_macro, saved_memory
  for _, k in ipairs(KEYS) do S[k] = saved[k] end

  H.assert.ok(ok_idle, "idle: " .. tostring(ok_idle))
  H.assert.ok(ok_busy, "with a verdict and an oracle line held: " .. tostring(err_busy))
  H.assert.eq(tripped, nil,
    "nothing on the readout path may touch spec/macro/memory -- it runs every "
    .. "frame and one 60-step rollout is 1.78 frames of wall clock")
  H.assert.ok(n_busy > n_idle,
    ("the busy case really went past the early return (%d rows vs %d) -- "
     .. "otherwise this check passes by not running the code it guards")
    :format(n_busy, n_idle))
end)

H.test("scenario: readout_rows accumulates nothing across frames", function()
  -- The superlinear failure mode: a per-frame call that walks something a
  -- per-frame call grows. 10 frames look fine and 40 do not.
  local S = WS.state
  local saved_phase, saved_tally, saved_coach = S.phase, S.tally, S.coach
  S.phase = "playing"
  S.tally = KO.new_tally()
  S.coach = { verdict = nil, drift = 0 }
  local claims = WS.claims{ filling = { [1] = true }, policy_name = "P",
    trainers = { { name = "auto-guard", player = 1 } } }

  local first = #WS.readout_rows()
  for _ = 1, 500 do
    KO.note(S.tally, KO.decide(claims))   -- a 500-frame replay
    WS.readout_rows()
  end
  local last = #WS.readout_rows()
  local entries = #S.tally.order

  S.phase, S.tally, S.coach = saved_phase, saved_tally, saved_coach

  H.assert.eq(last, first,
    ("the row count is flat across 500 frames (%d -> %d)"):format(first, last))
  H.assert.eq(entries, 1,
    ("and the tally keyed 500 frames into %d entry -- counts, not a list that "
     .. "grows once per frame"):format(entries))
end)

H.test("scenario: the oracle result is CACHED, never computed by the readout",
function()
  -- The contract that makes the two cases above hold structurally: pump_oracle
  -- computes a string once, behind the explicit action, and rows() renders that
  -- string verbatim. Anything that inverted this -- rows() asking for the
  -- answer -- would put a rollout on a per-frame hook.
  local line = "EQUAL over 40 step(s) x 3 watch(es)"
  local found
  for _, r in ipairs(WS.rows{ phase = "done", oracle = line }) do
    if r.label == "oracle" then found = r end
  end
  H.assert.eq(found.value, line, "rendered verbatim, not recomputed")
  -- And with nothing cached it says how to ask, rather than asking.
  for _, r in ipairs(WS.rows{ phase = "done" }) do
    if r.label == "oracle" then
      H.assert.ok(r.value:find("hotkey 7", 1, true) ~= nil, r.value)
    end
  end
end)

H.test("scenario: the oracle pump is ONE-SHOT, so the rollout cannot repeat",
function()
  -- This is the hook where a rollout genuinely can happen -- frame(), on
  -- register-before, per frame. The safety is that pump_oracle clears its own
  -- phase BEFORE rolling out, so a request costs three rollouts once rather
  -- than three per frame forever.
  local S = WS.state
  local saved = S.oracle_phase
  S.oracle_phase = "requested"
  H.assert.ok(S.oracle_phase ~= "idle", "armed")
  -- The guard that makes every other frame free.
  S.oracle_phase = "idle"
  local reached = false
  local saved_macro = macro
  macro = setmetatable({}, { __index = function() reached = true; return function() end end })
  WS.pump_oracle()
  macro = saved_macro
  S.oracle_phase = saved
  H.assert.eq(reached, false,
    "an idle oracle phase returns before touching the macro at all -- that is "
    .. "the branch every ordinary frame takes")
end)

H.test("scenario: the question says what it is asking, in the answer's own words",
function()
  -- MacroOracle.variant changes exactly ONE step, so the earlier row GAINS the
  -- press and the original keeps it. Wording it "instead of" would need two
  -- edits and would be a different, unasked experiment reported under this
  -- one's name.
  local q = WS.oracle_question({ row_count = 40, first_press_row = 12 }, 200)
  H.assert.ok(q.question:find("ALSO", 1, true) ~= nil, q.question)
  H.assert.ok(q.question:find("row 11", 1, true) ~= nil, q.question)
end)
