--[[
  The sub-state battery, as DATA.

  Supersedes investigate_substate_battery.lua, which reports 0/6. Its scenario
  definitions and gates are ported here UNCHANGED -- they were always sound.
  What is gone is the machinery around them: the walk phase, the live contact
  detector (8 consecutive non-decreasing ticks; walk jitter of +/-1 reset it,
  so it logged "NO CONTACT after 241 ticks (gap 32)" when 32 WAS contact), and
  the per-scenario drive() closures.

  Approach is now MEASURED by a throwaway rollout and baked in as a tick count,
  so there is no detector left to mis-tune. Each scenario is one atomic
  spec.rollout, which means a failure is reproducible rather than a coin flip.

  Only a QUALIFYING recording emits EDGE lines for tools/substate_graph.py --
  a run that did not contain what it was named after must not feed the coverage
  graph.

    lemalta test --alongside --lua scripts/probes/wakeup/scenario_substate_battery.lua \
      --log scenario_substate_battery.log --marker SCENARIO_BATTERY_DONE \
      --timeout 200

  EXPECT: six checks on a clean run -- one per scenario, plus the control:

    * block       seen.blocked, i.e. Status 2 == 0x0C. NOT "left neutral": a
                  block and a hit both leave neutral, so the weaker gate
                  cannot tell them apart.
    * stand_hit   seen.left_neutral
    * crouch_hit  seen.left_neutral
    * sweep       seen.states[4] and seen.states[10].  THE CONTROL.
    * airhit      seen.hit_while_airborne. NOT "airborne at some point" --
                  that form passed on a 0 -> 4 -> 0 grounded hit with an
                  unrelated jump earlier in the take.
    * control: the sweep still reaches sub-state 10.

  THE NON-VACUITY CHECK IS THE SWEEP, and it is asserted twice. It is the one
  scenario whose path this repo already has (0 -> 4 -> 10 -> 0,
  docs/wakeup-decoded.md §4), so if it fails nothing else in the run is
  comparable to anything previously measured and the other four numbers should
  not be reported at all. Each scenario's own `expect` is likewise its own
  non-vacuity gate: a rollout where nothing connected comes back res.ok=false
  rather than as an empty path that reads like success, and only a qualifying
  run emits EDGE lines for tools/substate_graph.py.

  [MEASURED] docs/handoff-scenario-pipeline.md §1 item 4 (session of
  2026-07-31) records the battery going **0/6 -> 5/5** when this file replaced
  investigate_substate_battery.lua -- all five scenarios happened. That is a
  scenario count quoted in a handoff, not a SUMMARY line read off a run, so
  the figure to reproduce is the probe's own last line:

    # 5 of 5 scenarios happened

  and `SUMMARY: 6 passed, 0 failed` is derived from the check list above rather
  than observed. `[OPEN]` NO LOG IS COMMITTED BESIDE THIS PROBE
  (`scenario_substate_battery.log` does not exist here), so there is no
  measured summary to diff a fresh run against.

  FAIL LOOKS LIKE: `sweep: did NOT happen` -- stop there and fix the rig,
  because the run has no baseline. `block: did NOT happen` together with the
  SMALLEST min gap of any scenario is the known direction trap this header
  describes: the defender walked INTO the attack instead of away from it.
  `airhit: did NOT happen` with a logged path of 0 -> 4 -> 0 is an ordinary
  grounded hit, which the older weaker gate used to pass. And 5 of 5 reported
  while every logged path reads 0 -> 0 would mean Scenario.run's gates are not
  reading the defender at all -- the shape a vacuous pass takes here.
]]
local Dev = require 'scripts.dev.harness'
local Scenario = require 'scripts.dev.scenario'

local run = Dev.begin{
  title = "sub-state battery, driven by spec.rollout",
  log = "scenario_substate_battery.log", marker = "SCENARIO_BATTERY_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log

if type(spec) ~= "table" or type(spec.rollout) ~= "function" then
  Dev.check(run, false, "spec.rollout exists (fbneo-rr 6376908f or later)")
  Dev.finish(run) return
end

local row = Scenario.row

-- Ported verbatim in intent from investigate_substate_battery.lua. `t` is
-- 1-based and starts AFTER the approach, so the numbers mean the same thing
-- they did when they were relative to the old ENGAGE phase.
local SCENARIOS = {
  {
    name = "block", why = "defender holds away and blocks a standing HP",
    approach = { until_gap = 40 }, ticks = 90,
    inputs = function(t, dir)
      -- `dir` is the direction P1 WALKS to reach P2, so it already points from
      -- P1 toward P2 -- which means P2 holding the SAME direction moves away
      -- and blocks. Taking the opposite here (the intuitive-looking
      -- `dir == 6 and 4`) walks the defender INTO the attack and the gate
      -- reports blocked=false with a min gap SMALLER than every other
      -- scenario's. That is the trap investigate_substate_battery.lua warns
      -- about in its own comments, reproduced here first time out.
      return row{ p1 = { hp = t < 4 }, p2 = { dir = dir } }
    end,
    -- A block and a hit both leave neutral, so "left neutral" cannot tell them
    -- apart. Status 2 == 0x0C is the game's own proximity-block answer.
    expect = function(seen) return seen.blocked end,
  },
  {
    name = "stand_hit", why = "clean standing HP, no guard",
    approach = { until_gap = 40 }, ticks = 90,
    inputs = function(t) return row{ p1 = { hp = t < 4 } } end,
    expect = function(seen) return seen.left_neutral end,
  },
  {
    name = "crouch_hit", why = "crouching MK, a low that does not knock down",
    approach = { until_gap = 40 }, ticks = 90,
    inputs = function(t) return row{ p1 = { dir = t < 4 and 2 or 5, mk = t < 4 } } end,
    expect = function(seen) return seen.left_neutral end,
  },
  {
    name = "sweep", why = "2HK, the known knockdown, as the control",
    approach = { until_gap = 40 }, ticks = 120,
    inputs = function(t) return row{ p1 = { dir = t < 4 and 2 or 5, hk = t < 4 } } end,
    -- The control must reproduce the path we already have, or the rig has
    -- changed under us and nothing else in this run is comparable.
    expect = function(seen) return seen.states[4] and seen.states[10] end,
  },
  {
    name = "airhit", why = "defender JUMPS, then is hit -- tests that 10 is Air_Hit",
    approach = { until_gap = 40 }, ticks = 90,
    inputs = function(t)
      -- P2 leaves the ground first; P1 swings once they are up.
      return row{ p1 = { hp = t >= 12 and t < 16 },
                  p2 = { dir = t < 10 and 8 or 5 } }
    end,
    -- Gated on the defender being airborne AT THE MOMENT OF THE HIT. "airborne
    -- at some point" passed on a run whose path was 0 -> 4 -> 0, an ordinary
    -- grounded hit with a jump earlier in the take.
    expect = function(seen) return seen.hit_while_airborne end,
  },
}

local results = {}
for _, scn in ipairs(SCENARIOS) do
  local res = Scenario.run(scn, log)
  results[#results + 1] = res
  Dev.check(run, res.ok, ("%s: %s"):format(scn.name, res.ok and "happened"
    or ("did NOT happen (" .. tostring(res.reason) .. ")")))
  if res.ok then Scenario.emit_edges(res.path, log) end
  if res.restored == false then
    Dev.check(run, false, ("%s: the rollout restored the machine"):format(scn.name))
  end
end

-- The sweep is the control: it reproduces a path this project already has
-- (0 -> 4 -> 10 -> 0). If IT fails, nothing else in the run is comparable and
-- saying so is more useful than reporting four other numbers.
local sweep
for _, r in ipairs(results) do if r.name == "sweep" then sweep = r end end
if sweep and sweep.ok then
  local seq = {}
  for _, seg in ipairs(sweep.path) do seq[#seq + 1] = seg.sub end
  log(("# control: sweep path %s"):format(Scenario.path_string(sweep.path)))
  Dev.check(run, sweep.seen.states[10] ~= nil,
    "control: the sweep still reaches sub-state 10 (the airborne-hit state)")
end

local passed = 0
for _, r in ipairs(results) do if r.ok then passed = passed + 1 end end
log(("# %d of %d scenarios happened"):format(passed, #results))

Dev.finish(run)
