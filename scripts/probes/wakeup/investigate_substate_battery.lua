-- SUPERSEDED 2026-07-31 by scripts/probes/wakeup/scenario_substate_battery.lua.
--
-- This file reports 0/6 and the cause is its contact detector, not its
-- scenarios: it demanded 8 consecutive non-decreasing ticks and walk jitter of
-- +/-1 reset it, so it logged "NO CONTACT after 241 ticks (gap 32)" when 32
-- WAS contact. The scenario definitions and gates were always sound and have
-- been ported unchanged onto spec.rollout, where approach distance is MEASURED
-- by a throwaway rollout instead of detected live. The port passes 5/5.
--
-- Kept only as the record of what the old approach looked like. Do not fix it;
-- fix the port.

--[[
  PHASE 2: walk the +0x140 sub-state machine through several scenarios, not one.

  WHY. The machine has 29 handlers and all 28 even values 0..54 are written by
  an immediate somewhere, so every state is reachable. A Demitri sweep visits
  three of them (0 -> 4 -> 10 -> 0). Coverage is not a longer capture of the
  same interaction; it is different interactions.

  THE SCENARIO THAT MATTERS MOST is `airhit`. `+0x140 == 10` has exactly ONE
  writer in the whole ROM, `Air_Hit+0x8` (0x027D5A), yet in the sweep it was
  entered only after 73 ticks of state 4 -- which is why it got labelled the
  "rising/wakeup" phase on this project for a week. If 10 really is the
  airborne-hit state, hitting a defender who is ALREADY in the air should reach
  it early, and reaching it without passing through 4 at all would settle it.
  That is a prediction this run can falsify, which is the point of writing it
  down before running.

  EVERY SCENARIO GATES ITSELF. A capture with no sanity is not data: a whiffed
  attack still produces a tidy path, and merging that into the coverage graph
  would raise the number while lowering what we know. Each scenario declares
  what must be true for its recording to count, and only qualifying scenarios
  emit EDGE lines for tools/substate_graph.py.

    lemalta --target desktop test --alongside \
      --lua scripts/probes/wakeup/investigate_substate_battery.lua \
      --log investigate_substate_battery.log --marker SUBSTATE_BATTERY_DONE \
      --timeout 200

  EXPECT: `SUMMARY: 0 passed, 6 failed`, WITH `NO CONTACT after N ticks (gap G)`
  ON EVERY SCENARIO. That is not a wish, it is the recorded state of this file:
  the banner at the top of it is the diagnosis, and a re-run reproducing 0/6 is
  this probe working exactly as badly as it did on 2026-07-31. Six failures =
  one `produced a usable recording` per scenario, plus `at least 3 scenarios
  were usable (0)`.

  THE FAILURE IS IN THE CONTACT DETECTOR, NOT THE SCENARIOS. It required 8
  consecutive non-decreasing ticks and ±1 walk jitter reset the counter, so a
  gap of 32 -- which WAS contact -- was reported as none. Do not read a 0/6 here
  as "these scenarios do not work"; they were ported unchanged onto spec.rollout
  and the port passes 5/5.

  A RUN REPORTING ANYTHING OTHER THAN 0/6 IS THE SURPRISING RESULT and needs
  explaining before it is believed -- most likely a different savestate distance
  that happens to satisfy the 8-tick rule, not a fixed detector.

  RUN THE PORT INSTEAD. Its command is in its own header --
  scripts/probes/wakeup/scenario_substate_battery.lua, log
  `scenario_substate_battery.log`, marker `SCENARIO_BATTERY_DONE` -- and it is
  deliberately NOT repeated here as a pasteable line: a second command in this
  header naming a different file is the ambiguity `tools/probe_headers.py`
  exists to catch, and it does catch it.

  THE PREDICTION THIS FILE WAS WRITTEN TO FALSIFY IS STILL OPEN and belongs to
  the port now: `+0x140 == 10` has exactly one writer in the ROM,
  `Air_Hit+0x8` (0x027D5A), so an `airhit` scenario should reach 10 EARLY, and
  reaching it without passing through 4 at all would settle that 10 is the
  airborne-hit state rather than the "rising/wakeup" phase it was mislabelled as
  for a week. `[OPEN]`

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE
  (`investigate_substate_battery.log` does not exist here). The 0/6 and the
  `gap 32` figure come from the supersession banner above, recorded 2026-07-31
  when the run was made; there is no file on disk to re-read them from.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local SAVESTATE = "../dev-scripts/savestates/vsavj_p1_demitri.fs"

local run = Dev.begin{
  title = "+0x140 sub-state paths across several scenarios",
  log = "investigate_substate_battery.log",
  marker = "SUBSTATE_BATTERY_DONE",
  savestate = SAVESTATE,
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)
local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local DEF = P2                       -- P1 Demitri attacks, P2 Morrigan defends

local function rb(off) return memory.readbyte(DEF + off) end
local function x_of(b) return memory.readword(b + P.X_POS) end

-- DIRECTION FROM RELATIVE POSITION, not from a facing byte. memory-map.lua
-- (572-579) records two candidate facing addresses that have never been
-- reconciled - this repo's Player.FACING at +0x00B and peon2's +0x120 - and a
-- probe that guesses wrong drives the defender INTO the attack while calling it
-- a block. That is not hypothetical: the first run of this file did exactly
-- that, and the gate could not tell a block from a hit. Relative X cannot be
-- ambiguous.
local function toward(me, foe)
  return (x_of(me) < x_of(foe)) and "right" or "left"
end
local function away(me, foe)
  return (x_of(me) < x_of(foe)) and "left" or "right"
end
local function gap() 
  local d = x_of(P1) - x_of(P2)
  return d < 0 and -d or d
end

-- `drive(t)` returns the input table for tick t of the ENGAGE phase, so each
-- scenario is a little program rather than a pile of flags. `valid(seen)` is the
-- scenario's own sanity gate, given what its recording contained.
local SCENARIOS = {
  {
    name = "block", why = "defender holds away and blocks a standing HP",
    drive = function(t, dir)
      local s = { [keys2[dir.p2_away]] = true }
      if t < 4 then s[keys1.hp] = true end
      return s
    end,
    -- A block and a hit both leave neutral, so "left neutral" cannot tell them
    -- apart. Status 2 == 0x0C is the game's own proximity-block answer.
    valid = function(seen) return seen.blocked end,
  },
  {
    name = "stand_hit", why = "clean standing HP, no guard",
    drive = function(t, dir)
      local s = {}
      if t < 4 then s[keys1.hp] = true end
      return s
    end,
    valid = function(seen) return seen.left_neutral end,
  },
  {
    name = "crouch_hit", why = "crouching MK, a low that does not knock down",
    drive = function(t, dir)
      local s = {}
      if t < 4 then s[keys1.down] = true; s[keys1.mk] = true end
      return s
    end,
    valid = function(seen) return seen.left_neutral end,
  },
  {
    name = "sweep", why = "2HK - the known knockdown, as the control",
    drive = function(t, dir)
      local s = {}
      if t < 4 then s[keys1.down] = true; s[keys1.hk] = true end
      return s
    end,
    -- The control must reproduce the path we already have, or the rig has
    -- changed under us and nothing else in this run is comparable.
    valid = function(seen) return seen.states[4] and seen.states[10] end,
  },
  {
    name = "airhit", why = "defender JUMPS, then is hit - tests that 10 is Air_Hit",
    drive = function(t, dir)
      local s = {}
      -- P2 leaves the ground first; P1 swings once they are up.
      if t < 10 then s[keys2.up] = true end
      if t >= 12 and t < 16 then s[keys1.hp] = true end
      return s
    end,
    -- Gated on the defender ACTUALLY being airborne at some point, or this
    -- scenario is just another standing hit wearing a different name.
    -- "airborne at SOME point" is not the claim - the defender has to have been
    -- airborne at the moment they were hit, or this is a grounded hit with a
    -- jump earlier in the recording. That weaker gate passed on a run whose
    -- path was 0 -> 4 -> 0, i.e. an ordinary grounded hit.
    valid = function(seen) return seen.hit_while_airborne end,
  },
}

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local si, phase, reload_wait = 1, "settling", 3
local tick, rel, done = 0, 0, false
local MAX = 260
local rows, results = {}, {}

-- Contact detection. CONTACT_TICKS is deliberately > 1: a single tick of "not
-- closing" happens during normal walk animation, so one tick would call contact
-- halfway across the screen.
local CONTACT_TICKS = 8
local CLOSE_BUDGET  = 240
local last_gap, still, closing, contact_gap = nil, 0, 0, nil
local dir = { p2_away = "left" }

local function start_scenario()
  Dev.load_state(SAVESTATE)
  reload_wait, phase, rel = 3, "settling", tick
  rows = {}
  last_gap, still, closing, contact_gap = nil, 0, 0, nil
  local s = SCENARIOS[si]
  log(("# --- %s : %s ---"):format(s.name, s.why))
end

local function finish_scenario()
  local s = SCENARIOS[si]
  -- What did this recording actually contain? The gate reads this, not the
  -- other way round.
  local seen = { states = {}, left_neutral = false, def_airborne = false,
                 blocked = false, hit_while_airborne = false }
  local prev_st1 = nil
  for _, r in ipairs(rows) do
    seen.states[r.sub] = (seen.states[r.sub] or 0) + 1
    if r.st1 ~= 0 then seen.left_neutral = true end
    if r.air ~= 0 then seen.def_airborne = true end
    if r.st2 == 0x0C then seen.blocked = true end
    -- The TRANSITION into hurt-or-block is the moment of the hit; sample
    -- airborne there rather than anywhere in the recording.
    if prev_st1 == 0 and r.st1 ~= 0 and r.air ~= 0 then
      seen.hit_while_airborne = true
    end
    prev_st1 = r.st1
  end

  -- The path, in order, in TICKS.
  local path, prev = {}, nil
  for _, r in ipairs(rows) do
    if prev == nil or r.sub ~= prev then
      path[#path + 1] = { sub = r.sub, ticks = 1, st1 = r.st1, landed = r.landed }
      prev = r.sub
    else
      path[#path].ticks = path[#path].ticks + 1
    end
  end

  -- No contact means no scenario, whatever else the recording contains.
  local ok = (contact_gap ~= nil and contact_gap >= 0) and s.valid(seen) or false
  results[#results + 1] = { name = s.name, ok = ok, path = path,
                            airborne = seen.def_airborne }

  local parts = {}
  for _, seg in ipairs(path) do
    parts[#parts + 1] = ("%d(%dt)"):format(seg.sub, seg.ticks)
  end
  log(("#   path: %s"):format(table.concat(parts, " -> ")))
  log(("#   defender airborne at some point: %s   left neutral: %s")
    :format(tostring(seen.def_airborne), tostring(seen.left_neutral)))

  if ok then
    -- ONLY a qualifying recording contributes to the coverage graph.
    for i = 2, #path do
      log(("EDGE %d %d %d %d %d"):format(
        path[i - 1].sub, path[i].sub, path[i - 1].ticks,
        path[i].st1, path[i].landed))
    end
    if #path > 0 then
      log(("EDGE_TERMINAL %d %d %d %d"):format(
        path[#path].sub, path[#path].ticks, path[#path].st1, path[#path].landed))
    end
  else
    log("#   REJECTED - this recording did not contain what the scenario is for")
  end
  Dev.check(run, ok, ("%s produced a usable recording"):format(s.name))
end

start_scenario()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  tick = tick + 1
  local s = SCENARIOS[si]

  if phase ~= "settling" then
    rows[#rows + 1] = {
      sub    = rb(0x140),
      st1    = rb(P.BLOCKING_OR_HIT_FLAG),
      st2    = rb(P.ACTION_SUB_STATE),
      landed = rb(P.LANDED_STATE),
      air    = rb(P.AIR_STATE),
    }
  end

  if (tick - rel) > MAX then
    finish_scenario()
    si = si + 1
    if si > #SCENARIOS then
      done = true
      log("# --- summary ---")
      local good = 0
      for _, r in ipairs(results) do
        good = good + (r.ok and 1 or 0)
        local parts = {}
        for _, seg in ipairs(r.path) do parts[#parts + 1] = tostring(seg.sub) end
        log(("#   %-11s %-8s %s"):format(r.name, r.ok and "usable" or "REJECTED",
                                         table.concat(parts, " -> ")))
      end

      -- THE PREDICTION, stated in the header and checked here rather than
      -- eyeballed: if 10 is the airborne-hit state, an air hit reaches it
      -- without first spending time in 4.
      local air = nil
      for _, r in ipairs(results) do if r.name == "airhit" then air = r end end
      if air and air.ok then
        local first10, first4 = nil, nil
        for i, seg in ipairs(air.path) do
          if seg.sub == 10 and not first10 then first10 = i end
          if seg.sub == 4 and not first4 then first4 = i end
        end
        log(("#   airhit: state 10 first at segment %s, state 4 first at %s")
          :format(tostring(first10), tostring(first4)))
        Dev.check(run, first10 ~= nil,
          "an AIR hit reaches +0x140 == 10 (its only ROM writer is Air_Hit)")
        if first10 and first4 then
          Dev.check(run, first10 < first4,
            "...and reaches it BEFORE state 4 - so 10 is not a 'rising' phase")
        end
      end
      Dev.check(run, good >= 3, ("at least 3 scenarios were usable (%d)"):format(good))
      Dev.finish(run)
      return
    end
    start_scenario()
    return
  end

  local set = {}
  if phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close" end
  elseif phase == "close" then
    -- WALK UNTIL THE GAME REFUSES TO LET THEM CLOSER. A fixed threshold is a
    -- guess about reach, and the first run of this file guessed 40 - outside
    -- standing-HP range, so three of five scenarios swung at air for their
    -- whole budget and recorded a tidy, meaningless "state 0 throughout".
    --
    -- Pushboxes in contact IS the gap refusing to shrink, so let the game
    -- answer it: both walk toward each other until the distance stops changing
    -- for CONTACT_TICKS in a row. Self-calibrating across characters, stances
    -- and starting positions, and it needs no box table.
    set[keys1[toward(P1, P2)]] = true
    set[keys2[toward(P2, P1)]] = true
    local d = gap()
    if last_gap ~= nil and d >= last_gap then
      still = still + 1
    else
      still = 0
    end
    last_gap = d
    closing = closing + 1
    if still >= CONTACT_TICKS then
      contact_gap = d
      -- Resolved AT contact, not at load: they may have crossed over.
      dir.p2_away = away(P2, P1)
      log(("#   contact after %d tick(s), gap %d; P2 blocks by holding %s")
        :format(closing, d, dir.p2_away))
      phase = "engage"; rel = tick
    elseif closing > CLOSE_BUDGET then
      -- Say so rather than engaging from wherever we happen to be: a scenario
      -- that never reached contact is not the scenario.
      contact_gap = -1
      log(("#   NO CONTACT after %d ticks (gap %d) - scenario will be rejected")
        :format(closing, d))
      phase = "engage"; rel = tick
    end
  elseif phase == "engage" then
    set = s.drive(tick - rel, dir) or {}
  end
  joypad.set(set)
end)
