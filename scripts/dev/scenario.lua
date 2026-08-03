--[[
  A scenario is DATA, not code.

  This is build step 4 of docs/handoff-scenario-pipeline.md, and it exists to
  delete a specific class of bug rather than to add a feature.

  WHAT IT REPLACES. investigate_substate_battery.lua drove each scenario with a
  walk phase, a live contact detector and a per-scenario `drive()` closure. The
  detector demanded 8 consecutive non-decreasing ticks; walk jitter of +/-1
  reset it, so a run logged "NO CONTACT after 241 ticks (gap 32)" -- and 32 WAS
  contact. It reports 0/6. The scenario definitions and their gates were always
  sound; the machinery around them was not.

  WHAT REPLACES IT. spec.rollout: the emulator saves, steps forward under input
  we choose, collects memory each step, and restores. Two consequences:

    * Setup stops being a live negotiation. Approach distance is MEASURED by a
      throwaway rollout, then baked into the real one as a tick count. There is
      no detector to mis-tune, because nothing is being detected any more.
    * A scenario that fails is reproducible. Same anchor plus same input plan
      gives byte-identical rows, so a disagreement is a real change rather than
      frameskip phase noise.

  THE ONE THING THIS CANNOT DO, stated up front because it shapes every
  scenario written against it: a rollout has NO closed-loop control. The whole
  input plan is fixed before the first step, so input cannot react to what it
  sees. That is the price of a rollout being atomic. Anything reactive becomes
  two rollouts -- measure, then act -- which is exactly what `approach` does.

  A scenario:

    {
      name    = "sweep",
      why     = "2HK, the known knockdown, as the control",
      approach = { until_gap = 40 },   -- optional; omit if already in range
      ticks   = 90,
      inputs  = function(t) ... end,   -- t is 1-based, AFTER the approach
      expect  = function(seen) ... end,
    }

  `inputs` returns a row in Scenario.row's shape. `expect` reads `seen`, which
  is derived from the recording rather than from what the scenario intended --
  the gate must be able to say "this run did not contain what it was named
  after", which is the whole reason the old battery's gates were worth keeping.
]]
local MemoryMap = require 'scripts.state.memory-map'

local Scenario = {}

local P  = MemoryMap.Player
local P1 = MemoryMap.P1_BASE
local P2 = MemoryMap.P2_BASE

-- P1 attacks, P2 defends -- the same assignment the battery used, kept so the
-- scenario definitions port across unchanged.
local ATK, DEF = P1, P2

-- The watch set every scenario records. Fixed rather than per-scenario because
-- the gates below read it by name: a scenario that quietly watched something
-- else would produce a `seen` that the gates silently misread.
--
-- Order is the contract -- spec.rollout returns rows as arrays in watch order,
-- and Scenario.rows() turns them back into names.
local WATCH_SPEC = {
  { key = "sub",    addr = DEF + P.MOVE_SUBSTATE,        size = 1 },
  { key = "st1",    addr = DEF + P.BLOCKING_OR_HIT_FLAG, size = 1 },
  { key = "st2",    addr = DEF + P.ACTION_SUB_STATE,     size = 1 },
  { key = "landed", addr = DEF + P.LANDED_STATE,         size = 1 },
  { key = "air",    addr = DEF + P.AIR_STATE,            size = 1 },
  { key = "def_x",  addr = DEF + P.X_POS,                size = 2 },
  { key = "atk_x",  addr = ATK + P.X_POS,                size = 2 },
  { key = "atk_air",addr = ATK + P.AIR_STATE,            size = 1 },
}

local function watch_arg()
  local w = {}
  for i, s in ipairs(WATCH_SPEC) do w[i] = { addr = s.addr, size = s.size } end
  return w
end

-- spec.rollout hands back arrays; give them their names back immediately so
-- nothing downstream indexes by number.
local function named_rows(r)
  local out = {}
  for s = 1, #r.rows do
    local row = {}
    for i, spec_ in ipairs(WATCH_SPEC) do row[spec_.key] = r.rows[s][i] end
    out[s] = row
  end
  return out
end

-- Button order in a MacroRow is LP MP HP LK MK HK.
local BUTTONS = { "lp", "mp", "hp", "lk", "mk", "hk" }

-- Turn {dir = 6, hp = true} into the row shape macro.set_row / spec.rollout
-- take. Written out rather than passed through so a scenario reads like the
-- thing a human would do.
function Scenario.row(t)
  local out = {}
  for _, side in ipairs({ "p1", "p2" }) do
    local s = t[side]
    if s then
      local btn = {}
      for i, name in ipairs(BUTTONS) do btn[i] = s[name] and true or false end
      out[side] = { dir = s.dir or 5, buttons = btn }
    end
  end
  return out
end

-- Which numpad direction walks the attacker TOWARD the defender.
--
-- From relative position, never from a facing byte: memory-map records two
-- candidate facing addresses that have never been confirmed, and a probe that
-- guesses wrong drives the defender INTO the attack while calling it a block.
function Scenario.toward()
  return (memory.readword(ATK + P.X_POS) <= memory.readword(DEF + P.X_POS)) and 6 or 4
end

-- WHICH SIDE ENDS UP ON THE FLOOR, for the wakeup probes.
--
-- TWO CONVENTIONS LIVE IN THIS REPO AND THEY DISAGREE ON PURPOSE. The battery
-- scenarios above use ATK = P1 / DEF = P2, kept so their definitions port
-- across unchanged. The WAKEUP probes do the opposite: they drive P2 as the
-- attacker so the knocked-down side is P1, which is the side a savestate's
-- filename names and the side Dev.begin derives its character precondition
-- from. Neither is wrong; naming them is what stops the next reader assuming
-- one.
--
-- VSAV_DOWNED picks which side the wakeup probes put on the floor.
--
-- DEFAULT p1, DELIBERATELY UNCHANGED. Several probes have numbers pinned to
-- live measurements -- verify_actionable_total asserts per tick against
-- `finish - i`, and wakeup_model_spec pins 38 and 57. Moving what they record
-- by default would move those numbers, and the specs would then be "fixed" to
-- agree, which is how a measurement quietly becomes a tautology.
--
-- The savestates are MIRROR MATCHES (P1 and P2 are the same character), which
-- is why either side can be studied without a new state and without the
-- filename-derived precondition becoming a lie.
function Scenario.sides()
  local want = (os.getenv("VSAV_DOWNED") or "p1"):lower()
  local downed_p1 = (want ~= "p2")
  return {
    downed       = downed_p1 and P1 or P2,
    attacker     = downed_p1 and P2 or P1,
    downed_key   = downed_p1 and "p1" or "p2",
    attacker_key = downed_p1 and "p2" or "p1",
    -- For log and artifact names. A recording of the other side that lands on
    -- the same filename destroys the evidence it was meant to add -- this
    -- project has already lost captures twice that way, once to a missing
    -- character and once to a missing mode.
    label        = downed_p1 and "p1" or "p2",
  }
end

-- Which numpad direction walks the ATTACKER toward the DOWNED side, for a
-- sides() assignment rather than the battery's fixed one.
--
-- Reversing the roles without reversing this is the failure worth naming: the
-- attacker walks AWAY, nothing connects, and the run reports a clean pass
-- having measured a knockdown that never happened.
function Scenario.toward_downed(s)
  return (memory.readword(s.attacker + P.X_POS)
          <= memory.readword(s.downed + P.X_POS)) and 6 or 4
end

local function gap_of(row) return math.abs(row.atk_x - row.def_x) end

-- Everything a gate is allowed to read, derived from the RECORDING.
function Scenario.seen(rows)
  local seen = { states = {}, left_neutral = false, def_airborne = false,
                 blocked = false, hit_while_airborne = false, min_gap = nil }
  local prev_st1 = nil
  for _, r in ipairs(rows) do
    seen.states[r.sub] = (seen.states[r.sub] or 0) + 1
    if r.st1 ~= 0 then seen.left_neutral = true end
    if r.air ~= 0 then seen.def_airborne = true end
    if r.st2 == 0x0C then seen.blocked = true end
    -- The TRANSITION into hurt-or-block is the moment of the hit; sample
    -- airborne there rather than anywhere in the recording. A weaker gate
    -- ("airborne at some point") passed on a run whose path was 0 -> 4 -> 0,
    -- i.e. an ordinary grounded hit with a jump earlier in the take.
    if prev_st1 == 0 and r.st1 ~= 0 and r.air ~= 0 then seen.hit_while_airborne = true end
    prev_st1 = r.st1
    local g = gap_of(r)
    if not seen.min_gap or g < seen.min_gap then seen.min_gap = g end
  end
  return seen
end

-- The sub-state path, run-length encoded, in ticks.
function Scenario.path(rows)
  local path, prev = {}, nil
  for _, r in ipairs(rows) do
    if prev == nil or r.sub ~= prev then
      path[#path + 1] = { sub = r.sub, ticks = 1, st1 = r.st1, landed = r.landed }
      prev = r.sub
    else
      path[#path].ticks = path[#path].ticks + 1
    end
  end
  return path
end

function Scenario.path_string(path)
  local parts = {}
  for _, seg in ipairs(path) do parts[#parts + 1] = ("%d(%dt)"):format(seg.sub, seg.ticks) end
  return table.concat(parts, " -> ")
end

-- tools/substate_graph.py parses these exact lines out of the harness log, and
-- refuses a run whose SUMMARY reports failures. Only a QUALIFYING recording
-- should emit them, or the coverage graph accumulates runs that did not
-- contain what they claim.
function Scenario.emit_edges(path, log)
  for i = 2, #path do
    log(("EDGE %d %d %d %d %d"):format(
      path[i - 1].sub, path[i].sub, path[i - 1].ticks, path[i].st1, path[i].landed))
  end
  if #path > 0 then
    log(("EDGE_TERMINAL %d %d %d %d"):format(
      path[#path].sub, path[#path].ticks, path[#path].st1, path[#path].landed))
  end
end

-- Measure how many ticks of walking it takes to close to `until_gap`.
--
-- This is the piece that replaces contact detection, and the difference is
-- that it MEASURES rather than infers: the rollout is thrown away, so walking
-- into the opponent here costs nothing and cannot disturb the real take.
-- Returns nil when the gap never closes, which is a real answer (out of
-- range, wrong direction, a wall) rather than a timeout.
function Scenario.measure_approach(until_gap, max_ticks, log)
  local dir = Scenario.toward()
  local plan = {}
  for i = 1, max_ticks do plan[i] = Scenario.row{ p1 = { dir = dir } } end
  local r = spec.rollout{ steps = max_ticks, watch = watch_arg(), inputs = plan }
  local rows = named_rows(r)
  local start_gap = rows[1] and gap_of(rows[1]) or nil
  for i, row in ipairs(rows) do
    if gap_of(row) <= until_gap then
      if log then
        log(("#   approach: gap %d -> %d in %d ticks (dir %d)")
          :format(start_gap or -1, gap_of(row), i, dir))
      end
      return i, dir, rows
    end
  end
  if log then
    log(("#   approach: gap never reached %d in %d ticks (start %s, best %s, dir %d)")
      :format(until_gap, max_ticks, tostring(start_gap),
              tostring(Scenario.seen(rows).min_gap), dir))
  end
  return nil, dir, rows
end

-- Run one scenario. Returns a result table; never throws for a scenario that
-- simply did not happen -- that is data.
function Scenario.run(scn, log)
  log(("# scenario %s -- %s"):format(scn.name, scn.why or ""))

  local approach_ticks, dir = 0, Scenario.toward()
  if scn.approach then
    local n, d = Scenario.measure_approach(
      scn.approach.until_gap or 40, scn.approach.max or 120, log)
    dir = d
    if not n then
      return { name = scn.name, ok = false, reason = "never closed to range",
               path = {}, rows = {} }
    end
    approach_ticks = n
  end

  local total = approach_ticks + scn.ticks
  local cap = spec.max_steps()
  if total > cap then
    -- Say so rather than silently truncating: a short recording that still
    -- produces a plausible path is the failure mode this whole file exists to
    -- avoid.
    return { name = scn.name, ok = false,
             reason = ("needs %d ticks, spec.max_steps() is %d"):format(total, cap),
             path = {}, rows = {} }
  end

  local plan = {}
  for i = 1, approach_ticks do plan[i] = Scenario.row{ p1 = { dir = dir } } end
  for i = 1, scn.ticks do plan[approach_ticks + i] = scn.inputs(i, dir) end

  local r = spec.rollout{ steps = total, watch = watch_arg(), inputs = plan }
  -- Drop the approach from the recording: it is setup, and leaving it in would
  -- put a walk's worth of sub-state 0 at the head of every path.
  local all = named_rows(r)
  local rows = {}
  for i = approach_ticks + 1, #all do rows[#rows + 1] = all[i] end

  local seen = Scenario.seen(rows)
  local path = Scenario.path(rows)
  local ok = scn.expect(seen) and true or false

  log(("#   path: %s"):format(Scenario.path_string(path)))
  log(("#   min gap %s   left neutral: %s   defender airborne: %s   blocked: %s")
    :format(tostring(seen.min_gap), tostring(seen.left_neutral),
            tostring(seen.def_airborne), tostring(seen.blocked)))
  if not r.restored then
    log("#   WARNING: the rollout did not restore the machine")
  end

  return { name = scn.name, ok = ok, path = path, rows = rows, seen = seen,
           restored = r.restored, approach_ticks = approach_ticks,
           reason = ok and nil or "gate said no" }
end

return Scenario
