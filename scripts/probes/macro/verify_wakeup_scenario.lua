--[[
  THE SCENARIO FEATURE, LIVE -- and specifically: does the KEY-OWNERSHIP RULE
  hold against a running game?

  scripts/state/wakeup-scenario.lua chains three modules that had no production
  caller between them (macro-triggers, fill-policy, macro-oracle) into one
  capability: record until a knockdown ends, open the wakeup region, let a named
  policy answer for the defender there, judge it. The pure half -- which policy
  applies, who owns the shared key table, what the tab says, what the oracle
  asks -- is specced offline in scripts/tests/wakeup_scenario_spec.lua and
  scripts/tests/key_owner_spec.lua, with 40 cases and six perturbations
  confirmed to fail.

  This is the other half, and it exists because an offline spec passes perfectly
  while nothing is wired.

  ---------------------------------------------------------------------------
  THE THING WORTH THE RUN is cases 3 and 4, which point in OPPOSITE directions:

    3. DISPLACEMENT. A standing trainer (auto-guard) is armed on the defender.
       The policy must still write, and the displaced trainer must be NAMED AND
       COUNTED in the key-owner tally. A policy that silently clobbered it would
       pass every other check in this file.

    4. REFUSAL -- THE NEGATIVE CONTROL, and the one that makes 3 mean anything.
       MacroLua playback is declared live on the same frames. The policy must
       write NOTHING (fills stays 0) and the tally must carry a "deferred to"
       entry. Without an arbiter, fills would climb exactly as it does in case 3
       and the two cases would be indistinguishable.

  WHAT IS STUBBED, AND WHAT IS NOT. `globals` stands in for the MENU only:
  the policy choice, which side is the dummy, and the two config predicates the
  arbiter reads to know a trainer is armed. Everything else is real -- a real
  macro recording, a real knockdown detected from MOVE_SUBSTATE, a real
  macro.set_open, a real replay, real FillPolicy fills through a real key table
  and a real joypad.set, and a real WakeupCoach verdict. So case 3 asserts the
  ARBITRATION, not auto-guard's own behaviour: the arbiter's input is the config
  predicate, and that is exactly what it reads in hooks/register-before.lua.

  ---------------------------------------------------------------------------
  RUN IT (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside --lua scripts/probes/macro/verify_wakeup_scenario.lua \
      --log verify_wakeup_scenario.log --marker WAKEUP_SCENARIO_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves it beside this script,
  which is where FBNeo's chdir() puts it. The log lands at
  scripts/probes/macro/verify_wakeup_scenario.log.

  ---------------------------------------------------------------------------
  EXPECT: SUMMARY: 14 passed, 0 failed.

  The count is not the pass condition; these are, and each one is recognisable
  as WRONG rather than merely absent:

    * `# gap N after M ticks of walking` then `sweep landed: sub-states seen
      ... 4 ...` -- the defender entered the knockdown state. If 4 is missing
      the sweep whiffed and every line below is about a recording of nothing.
    * `# recorded R row(s); knockdown entered on row K` with 0 < K < R. K = 0
      would mean the entry row was never stamped and the region would cover the
      setup as well, so the replay would not reproduce the situation.
    * `# opened rows K..R-1 for P2: C changed` with C > 0. macro.set_open's own
      doc: 0 changed rows is a caller bug, not success.
    * `# case 2 (policy alone): F1 filled, tally uncontended` with F1 > 0.
      F1 = 0 is what a policy pressing nothing looks like and it passes every
      downstream reading by saying nothing.
    * `# case 3 (auto-guard armed): F2 filled, displaced auto-guard x D` with
      F2 > 0 AND D > 0. Both halves: the policy wrote, and the loser was named.
    * `# case 4 (MacroLua declared): F3 filled, deferred to MacroLua playback
      x R3` with F3 == 0 and R3 > 0. THIS IS THE NEGATIVE CONTROL. F3 > 0 here
      means the arbiter is not consulted and the feature ships the
      last-writer-wins defect it was built to avoid.
    * `# oracle: <line>` -- either a MacroOracle verdict (`EQUAL over ...` /
      `DIVERGE at step ...`) or an explicit `refused: <reason>`. A bare
      `requested` still sitting there after the pump means the oracle never ran
      and never said why.
    * `# triggers pending at exit: 0` -- a leftover armed recorder would run
      into whatever executes next.

  FAIL LOOKS LIKE, in the order it costs the most:

    * case 4 reporting F3 > 0 -- the arbiter is bypassed; nothing else in this
      file matters, because case 3's "displacement" is then just a clobber with
      a label on it.
    * case 3 reporting D == 0 with F2 > 0 -- the policy wrote and the loser is
      invisible, which is the exact defect one layer up from the C++ one.
    * `opened ... 0 changed` -- the region never opened, so every replay is the
      recording and every fill count below is measuring a closed row.
    * sub-state 4 absent -- a whiffed sweep. Not a bug in this feature.

  [OPEN 2026-08-06] Never run. Written alongside the wiring in a session that
  could not touch the emulator, so every number above is a PREDICTION derived
  from the code and from drive_knockdown_for_panel.lua's measured trace
  (0 -> 4 -> 10 -> 0), not a measurement. Treat a first run as the measurement
  and correct this header from it.
]]
local Dev       = require 'scripts.dev.harness'
local Situation = require 'scripts.dev.situation'
local MemoryMap = require 'scripts.state.memory-map'
local WS        = require 'scripts.state.wakeup-scenario'
local Triggers  = require 'scripts.dev.macro-triggers'

local run = Dev.begin{
  title = "the scenario chain fills an open wakeup region, and the arbiter holds",
  log = "verify_wakeup_scenario.log", marker = "WAKEUP_SCENARIO_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true, inputs = true },
}
if not run then return end
local log, k = run.log, run.keys

Dev.check(run, type(macro) == "table" and type(macro.set_open) == "function",
  "this build exposes macro.set_open -- the scenario is built on it")
if not (type(macro) == "table" and macro.set_open) then Dev.finish(run); return end

local P = MemoryMap.Player
local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE

-- ------------------------------------------------------------------ stubs --
-- The MENU, and nothing else. Every value here is one the module reads from
-- globals.config.options / globals.ui in the training stack; the rest of the
-- run is the real game.
globals = globals or {}
globals.config = globals.config or {}
globals.config.options = globals.config.options or {}
globals.ui = globals.ui or {}
globals.state = globals.state or {}
globals.config.options.wakeup_scenario_policy = 3   -- "roll toward"
globals.config.options.dummy_neutral = 1            -- stand: claims nothing
globals.config.options.guard = 1                    -- auto-guard off, for now
globals.config.options.throw_tech = false
globals.ui.controlling_p1 = true                    -- so the DEFENDER is P2
globals.ui.macroLua = { playing = false }
-- Facing, as the pipeline's dummy snapshot would carry it. Read once from the
-- real X positions rather than assumed, so "roll toward" rolls toward.
globals.state.dummy = {
  p2_toward_btn = (memory.readword(P2 + P.X_POS) <= memory.readword(P1 + P.X_POS))
                  and "P2 Right" or "P2 Left",
}

WS.attach()

-- The frame the pipeline would run: build a key table, let the scenario have
-- the last write, push it. Exactly hooks/register-before.lua's order.
local function pipeline_frame(human)
  local keys = human and human() or {}
  WS.step_frame(keys)
  pcall(joypad.set, keys)
  WS.frame()
  emu.frameadvance()
end

local function advance(n, human)
  for _ = 1, n do pipeline_frame(human) end
end

-- ------------------------------------------------------- case 1: record ----
Dev.check(run, WS.state.phase == "off", "nothing is armed before the run starts")

WS.arm()
Dev.check(run, WS.state.phase == "recording",
  ("arming starts a recording (phase %s, note %s)")
  :format(WS.state.phase, tostring(WS.state.note)))

local function gap()
  return math.abs(memory.readword(P1 + P.X_POS) - memory.readword(P2 + P.X_POS))
end
local function toward()
  return (memory.readword(P1 + P.X_POS) <= memory.readword(P2 + P.X_POS))
     and k.right or k.left
end

-- The shared spacing, not a magic number: Situation's point_blank_hit preset is
-- the minimum-pushbox distance that makes the earliest active frame connect.
local WANT_GAP = Situation.preset("point_blank_hit").spacing
local walked = 0
while gap() > WANT_GAP and walked < 240 do
  pipeline_frame(function() return { [toward()] = true } end)
  walked = walked + 1
end
log(("# gap %d after %d ticks of walking"):format(gap(), walked))
Dev.check(run, gap() <= WANT_GAP + 4,
  ("closed to sweeping range (gap %d, wanted <= %d) -- a sweep from out of "
   .. "range records a clean take of nothing happening")
  :format(gap(), WANT_GAP + 4))

-- 2HK: the known knockdown, and the trace this project already has documented
-- (0 -> 4 -> 10 -> 0).
for _ = 1, 6 do
  pipeline_frame(function() return { [k.down] = true, [k.hk] = true } end)
end

-- Let the trigger's stop edge arrive: sub-state 10 entered, then left.
local seen = {}
local settled = 0
while WS.state.phase == "recording" and settled < 400 do
  seen[memory.readbyte(P2 + P.MOVE_SUBSTATE)] = true
  pipeline_frame()
  settled = settled + 1
end
local vals = {}
for v in pairs(seen) do vals[#vals + 1] = v end
table.sort(vals)
log(("# sweep landed: sub-states seen %s"):format(table.concat(vals, " ")))
Dev.check(run, seen[4] ~= nil,
  "the defender actually entered the knockdown sub-state (4) -- without this a "
  .. "whiffed sweep would still produce a take and every check below would be "
  .. "about a recording of nothing")

log(("# recorded %d row(s); knockdown entered on row %s")
  :format(macro.row_count(), tostring(WS.state.entered_row)))
Dev.check(run, WS.state.phase ~= "recording",
  ("the trigger ended the recording (phase %s, note %s)")
  :format(WS.state.phase, tostring(WS.state.note)))
Dev.check(run, WS.state.region ~= nil and (WS.state.entered_row or 0) > 0,
  ("the knockdown row was stamped inside the take (entered_row %s) -- 0 or nil "
   .. "would open the SETUP as well and the replay would not reproduce the "
   .. "situation"):format(tostring(WS.state.entered_row)))
if not WS.state.region then Dev.finish(run); return end

log(("# opened rows %d..%d for P%d: %d changed")
  :format(WS.state.region.from, WS.state.region.to, WS.state.player + 1, WS.state.opened))
Dev.check(run, WS.state.opened > 0,
  ("the region really opened (%d row(s) changed) -- macro.set_open returning 0 "
   .. "is a caller bug, not success, and every replay below would just be the "
   .. "recording"):format(WS.state.opened))

-- ------------------------------------------- case 2: the policy alone ------
local function replay_once(label)
  local ok, why = WS.replay()
  if not ok then log(("# %s: replay refused -- %s"):format(label, tostring(why))) end
  local n = 0
  while (macro.is_playing() or WS.state.phase == "ready") and n < 400 do
    pipeline_frame(); n = n + 1
  end
  advance(3)   -- playback ends inside the hook on the frame AFTER the last row
  return WS.state.fills, WS.state.tally
end

local fills1, tally1 = replay_once("case 2")
local function tally_count(t, kind, name)
  local total = 0
  for _, key in ipairs(t.order) do
    local e = t.entries[key]
    if e.kind == kind and e.name == name then total = total + e.count end
  end
  return total
end
log(("# case 2 (policy alone): %d filled, tally %s")
  :format(fills1, #tally1.order == 0 and "uncontended" or "contended"))
Dev.check(run, fills1 > 0,
  ("the policy filled the open region (%d player-frame(s)) -- 0 is what a "
   .. "policy pressing nothing looks like, and it passes every reading below "
   .. "by saying nothing"):format(fills1))
Dev.check(run, #tally1.order == 0,
  ("with no trainer armed nothing was displaced (%d entr(ies)) -- an entry here "
   .. "means the claim enumeration is inventing writers"):format(#tally1.order))

local v = WS.state.coach and WS.state.coach.verdict
log(("# case 2 verdict: %s (policy %s)")
  :format(v and v.text or "none held", v and tostring(v.policy) or "-"))

-- --------------------------------- case 3: displacement (positive) ---------
globals.config.options.guard = 2         -- auto-guard: a STANDING claim on P2
local fills2, tally2 = replay_once("case 3")
local displaced = tally_count(tally2, "displaced", "auto-guard")
log(("# case 3 (auto-guard armed): %d filled, displaced auto-guard x %d")
  :format(fills2, displaced))
Dev.check(run, fills2 > 0,
  ("the policy still writes over a standing trainer (%d filled) -- an explicit "
   .. "per-frame declaration beats a menu default"):format(fills2))
Dev.check(run, displaced > 0,
  ("...and the displaced trainer is NAMED AND COUNTED (%d frame(s)) -- a "
   .. "silent clobber is the exact defect this arbiter exists to prevent")
  :format(displaced))
globals.config.options.guard = 1

-- ------------------------------- case 4: refusal (the negative control) -----
-- Without this, case 3 cannot be told apart from a policy with no arbiter at
-- all: both would report a healthy fill count.
globals.ui.macroLua.playing = true
local fills3, tally3 = replay_once("case 4")
local deferred = tally_count(tally3, "deferred to", "MacroLua playback")
globals.ui.macroLua.playing = false
log(("# case 4 (MacroLua declared): %d filled, deferred to MacroLua playback x %d")
  :format(fills3, deferred))
Dev.check(run, fills3 == 0,
  ("the policy wrote NOTHING against a deliberate in-flight writer (%d filled) "
   .. "-- anything above 0 means the arbiter is not consulted and this feature "
   .. "ships the last-writer-wins defect"):format(fills3))
Dev.check(run, deferred > 0,
  ("...and it said so rather than doing nothing quietly (%d frame(s) deferred)")
  :format(deferred))

-- ------------------------------------------------------------ the oracle ---
WS.ask_oracle()
local pumped = 0
while pumped < 240 do
  pipeline_frame(); pumped = pumped + 1
  local o = WS.state.oracle
  if o and not o:find("^requested") then break end
end
log(("# oracle: %s"):format(tostring(WS.state.oracle)))
Dev.check(run, type(WS.state.oracle) == "string"
             and not WS.state.oracle:find("^requested"),
  ("the oracle answered or refused with a reason (%s) -- a bare 'requested' "
   .. "means it never ran AND never said why")
  :format(tostring(WS.state.oracle)))

-- ------------------------------------------------------------------ exit ---
WS.disarm("probe finished")
log(("# triggers pending at exit: %d"):format(Triggers.pending()))
Dev.check(run, Triggers.pending() == 0,
  ("no trigger is left armed (%d pending) -- one that outlives this run fires "
   .. "into whatever executes next"):format(Triggers.pending()))

Dev.finish(run)
