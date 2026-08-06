--[[
  THE SCENARIO FEATURE, END TO END: record a knockdown, open the wakeup region,
  let a named policy fill it, judge the result, and -- as an explicit action --
  ask the oracle what would have worked.

  Three modules were built, specced and left with no production caller. They are
  not three features; they are one, and this is the caller that makes it one:

    scripts/dev/macro-triggers.lua   decides WHEN to record and when to stop
    scripts/state/fill-policy.lua    decides WHAT fills the open region
    scripts/state/macro-oracle.lua   answers the counterfactual, bit-exactly

  plus two that already had callers and are reused rather than reimplemented:
  scripts/state/wakeup-coach.lua (the judgement state machine) and
  scripts/state/verdict.lua (the wording).

  ---------------------------------------------------------------------------
  HOW A USER REACHES IT

    hotkey 6   arm / advance. First press records; a second press while the
               take is READY replays it immediately instead of waiting for the
               situation to settle; a press at any other time disarms.
    hotkey 7   ask the oracle (see THE ORACLE below).

  Everything it is doing shows in the "VSAV Readout" tab (Alt+L opens the second
  window; find the tab by NAME -- the docks are rearrangeable), under the group
  "Scenario". It publishes a row even when idle, because a feature you cannot
  see is not reachable.

  ---------------------------------------------------------------------------
  THE CYCLE, AND WHAT EACH STEP IS GATED ON

    off        nothing armed.
    recording  macro.record() is running. macro-triggers stops it on the RISING
               EDGE of "the defender's downed machine has ended" -- sub-state 10
               having been entered and then left. Bounded: if no knockdown
               happens the trigger ends with reason "bound" and SAYS SO, which
               is the whole reason that module makes `max` mandatory.
    ready      the region rows entered-downed..last are OPEN for the defender.
               macro.set_open's return is checked: 0 changed rows is a caller
               bug, not success, and it blocks rather than proceeding.
    playing    the take replays; the policy fills the open rows; a private
               WakeupCoach judges the policy's own presses.
    done       the verdict is held and published. Re-arm to go again.
    blocked    something refused. The reason is published, not printed once and
               lost.

  SUB-STATE 10, NOT 4, and the reason is wakeup-coach.lua's: 4 is the knockdown
  REACTION and spans the airborne launch, where the model's actionable figure
  does not decrement one per tick. 10 is the downed/get-up machine, which is the
  window a wakeup trainer is actually about.

  ---------------------------------------------------------------------------
  TWO CLOCKS, AND WHICH SIDE OF THE FRAME EACH LIVES ON

  The fill runs on the FRAME clock (hooks/register-before.lua, before the single
  joypad.set), because that is where the shared key table is and because
  FillPolicy.step's one-row LEAD is calibrated against joypad.set landing on the
  NEXT frame. The coach runs on the TICK clock (frameskip-service), because a
  verdict counted in frames is a different answer at a different speed.

  So a press is LATCHED by the frame hook and CONSUMED by the next tick. The
  order is fixed and not a race: register-before runs before the frame is
  stepped, and the tick hook is a memory.registerexec inside it. Above
  game_speed 0 a frame is one or two ticks and the press is attributed to the
  first of them -- which is correct, because the input applies at the top of the
  next frame either way.

  ---------------------------------------------------------------------------
  THE COACH IS A PRIVATE ONE, deliberately. WakeupCoach.attach() already runs a
  pair in hooks/register-start.lua, and those read joypad.getdown() -- the
  PHYSICAL pad. A policy's press is not on the physical pad; it is a value this
  module computed and wrote into the key table. Judging the policy against
  getdown() would report "nothing was pressed" on every run and look exactly
  like a policy that is not wired. So this steps its own WakeupCoach state with
  `pressed` taken from the intent the policy actually produced, and the shared
  pair keep doing their job for the human.

  ---------------------------------------------------------------------------
  THE ORACLE IS AN EXPLICIT ACTION, NOT A PER-FRAME SURFACE, and that is a
  measurement about the tool rather than a preference:

    * a rollout is capped at spec.max_steps() (200), about 3.3s at speed 0;
    * it has NO closed-loop control -- the whole input plan is fixed before the
      first step (docs/handoff-scenario-pipeline.md Sec 9);
    * the question is only well-posed from the take's OWN anchor, which
      macro.seek(0) restores -- and seek is DEFERRED to a frame boundary, so
      asking takes two frames and visibly moves the machine.

  A surface that did that every frame would be a rollout storm and a game that
  never advanced. So: hotkey 7 requests it, the frame hook performs it when the
  machine is at rest (not recording, not replaying), and the answer is published
  as a row. This mirrors verify_macro_oracle.lua's proven arrangement exactly --
  seek to the anchor, then baseline / identity control / candidate -- rather
  than inventing a rollout-during-playback path that nothing has measured.

  [OPEN] Rolling out WHILE macro playback is in flight is untested. The probe
  that proved the oracle stops playback first (verify_macro_oracle.lua:202,
  `settle(macro.stop)`), so this does too.

  ---------------------------------------------------------------------------
  THE PER-FRAME CONTRACT -- READ THIS BEFORE ADDING A ROW.

  scripts/state/video/publish.lua calls WakeupScenario.readout_rows() ONCE PER
  FRAME, unconditionally, on both sides of the match gate. So:

    NOTHING ON THE READOUT PATH MAY CALL spec.*, macro.*, OR memory.*.

  readout_rows -> view() -> rows() builds display rows out of fields this module
  already holds, and that is all it may ever do. Anything expensive belongs
  behind the explicit action, computed ONCE and cached, with the readout reading
  the cached value -- which is exactly how the oracle works: pump_oracle
  computes a string, view() hands that string over, rows() renders it verbatim.

  WHY THIS IS A HARD RULE AND NOT A PREFERENCE. One 60-step rollout is
  29,715 us = 1.78 FRAMES of wall clock [MEASURED, speculation-engine-plan.md
  Stage 0/1: advance 494.8 us, save 13.7 us, load 13.0 us]. One of those per
  frame makes the emulator run backwards.
  docs/predictive-rerecord-sdd.md reaches the same conclusion independently from
  the other end -- 4 branches x 60 steps is 7.1 frames per tick, a 12-36x
  shortfall -- so the cost model forbidding per-tick rollouts is now written in
  two places and they agree.

  The second failure mode is subtler and is the one that looks fine in testing:
  ACCUMULATION. A per-frame call that walks something a per-frame call grows is
  superlinear, so ten frames look healthy and forty do not. KeyOwner's tally
  keys by writer, not by frame, for exactly this reason -- 500 replay frames
  produce ONE entry with count 500, never 500 entries.

  Both are asserted, in scripts/tests/wakeup_scenario_spec.lua:
    * "the readout path CANNOT reach a rollout, the macro, or memory" traps any
      index of spec/macro/memory and fails on the ATTEMPT, in a state that
      reaches every push (an idle-only check would pass vacuously);
    * "readout_rows accumulates nothing across frames" runs 500 frames and
      requires the row count to be flat.

  Measured offline 2026-08-06: idle 1.3 us/call and FLAT from 10 calls to
  100,000; worst case (playing, full tally, verdict, oracle line) 9.1 us/call;
  step_frame idle 0.093 us/call -- against a 16,667 us frame.

  ---------------------------------------------------------------------------
  PURE / LIVE SPLIT. Everything above the "live" divider is a pure function of
  its arguments -- which policy applies, who owns the key table, what the region
  is, what the rows say, what the oracle should ask. All of it is specced in
  scripts/tests/wakeup_scenario_spec.lua with no emulator. The live half below
  reads memory and drives the macro, and is the part a probe has to confirm:
  scripts/probes/macro/verify_wakeup_scenario.lua.
]]

local FillPolicy  = require 'scripts.state.fill-policy'
local KeyOwner    = require 'scripts.state.key-owner'
local WakeupCoach = require 'scripts.state.wakeup-coach'
local MacroOracle = require 'scripts.state.macro-oracle'
local Verdict     = require 'scripts.state.verdict'

local WakeupScenario = {}

WakeupScenario.PHASE = {
  off = "off", recording = "recording", ready = "ready",
  playing = "playing", done = "done", blocked = "blocked",
}

-- How long macro-triggers waits for each edge before giving up WITH A REASON.
-- In ticks; the bound is mandatory on both, which is the point of that module.
WakeupScenario.RECORD_MAX_TICKS = 900   -- ~15s at speed 0: a knockdown, or none
WakeupScenario.PLAY_ARM_TICKS   = 600   -- the situation returning to idle

-- The defender's downed/get-up machine. wakeup-coach.lua measured why this is
-- 10 and not 4; the constant is named here so nothing restates the digit.
WakeupScenario.DOWNED_SUBSTATE = 10
WakeupScenario.IDLE_SUBSTATE   = 0

-- ============================================================== pure ========

-- ---------------------------------------------------------------- policies --

-- The named policies, in menu order. A list, not a set, because a menu item is
-- an index and the mapping has to be stable and testable.
WakeupScenario.POLICY_NAMES = {
  "live", "neutral", "roll toward", "roll away", "hold back",
}

-- Numpad directions are relative to which way the defender is FACING, and
-- facing is live state -- fill-policy.lua reads no memory on purpose. So the
-- caller supplies them and these stay pure.
local BUILD = {
  ["live"]        = function() return FillPolicy.live() end,
  ["neutral"]     = function() return FillPolicy.neutral() end,
  ["roll toward"] = function(o) return FillPolicy.roll(o.toward or 6, "dummy: roll toward") end,
  ["roll away"]   = function(o) return FillPolicy.roll(o.away   or 4, "dummy: roll away") end,
  ["hold back"]   = function(o) return FillPolicy.hold(o.away   or 4, "dummy: hold back") end,
}

-- index -> name. nil outside the list, rather than clamping: a menu index that
-- has drifted out of range is a bug, and clamping it would silently run a
-- policy nobody chose.
function WakeupScenario.policy_name(index)
  if type(index) ~= "number" or index % 1 ~= 0 then return nil end
  return WakeupScenario.POLICY_NAMES[index]
end

-- name (or menu index) -> a FillPolicy policy, or nil + reason.
--
-- AN UNKNOWN NAME IS AN ERROR, NOT A FALL-BACK TO `live`. `live` declines every
-- row, so a typo would produce a run in which the region opened, nothing filled
-- it, and every verdict read "nothing was pressed" -- indistinguishable from a
-- policy that is wired and silent. The one failure this whole capability is
-- arranged to make impossible.
function WakeupScenario.policy_for(name, opts)
  opts = opts or {}
  if type(name) == "number" then name = WakeupScenario.policy_name(name) end
  if type(name) ~= "string" then
    return nil, "no policy chosen"
  end
  local build = BUILD[name]
  if not build then
    return nil, ("unknown fill policy %q -- choose one of: %s")
                :format(name, table.concat(WakeupScenario.POLICY_NAMES, ", "))
  end
  return build(opts)
end

-- ------------------------------------------------------------------ region --

-- The rows to open: from the row the defender ENTERED the downed machine on,
-- through the last row of the take.
--
-- Both ends are OBSERVED, not counted: `entered` is stamped on the tick
-- sub-state became 10, and `last` is macro.row_count() - 1. "Open the last N
-- rows" would be a different region at every speed and on every knockdown.
function WakeupScenario.region_of(entered_row, row_count)
  if type(entered_row) ~= "number" or entered_row < 0 then
    return nil, "the defender was never knocked down in this take"
  end
  if type(row_count) ~= "number" or row_count < 1 then
    return nil, "the take has no rows"
  end
  local last = row_count - 1
  if entered_row > last then
    return nil, ("the knockdown row %d is past the take's last row %d")
                :format(entered_row, last)
  end
  return { from = entered_row, to = last }
end

-- ------------------------------------------------------------------ claims --

-- WHO IS WRITING THE SHARED KEY TABLE THIS FRAME, as a claim list for
-- KeyOwner.decide. The rule lives in key-owner.lua; this is the enumeration,
-- and it is separate so the enumeration can be checked against
-- hooks/register-before.lua by reading, and the rule can be checked by a spec.
--
-- `env` is a plain table so this is pure:
--   { filling      = { [player] = true },   -- rows the policy has intents for
--     policy_name  = "dummy: roll toward",
--     replaying    = <MacroLua playback is on>            (both players)
--     sequence     = { [player] = true },   -- a queued reversal is executing
--     trainers     = { { name = "auto-guard", player = 0|1 }, ... } }
--
-- THE TRAINER LIST IS DATA, not a scan. Each entry is one writer named in
-- register-before.lua's dummy branch, with the config predicate it is gated on
-- evaluated by the caller. Getting this list wrong under-reports displacement,
-- which is the failure mode -- so it is one table, in one place, next to the
-- comment saying where to check it.
function WakeupScenario.claims(env)
  env = env or {}
  local out = {}
  local pname = env.policy_name or "fill policy"

  for _, player in ipairs(KeyOwner.PLAYERS) do
    if env.filling and env.filling[player] then
      out[#out + 1] = { role = KeyOwner.ROLE.filler, name = pname, player = player }
    end
    -- MacroLua (scripts/vendor/macro.lua) replaces the whole key table for
    -- both players at register-before.lua:131-133, and the existing code
    -- already makes it mutually exclusive with every dummy trainer by if/else.
    -- That is the prior art for this collision; a fill policy is a third
    -- writer, so it defers rather than joining the fight.
    if env.replaying then
      out[#out + 1] = { role = KeyOwner.ROLE.explicit,
                        name = "MacroLua playback", player = player }
    end
    -- controller.process_pending_input_sequence runs AFTER the trainer branch
    -- and clears every key for its player before writing the queued move. It is
    -- the reversal list executing: a deliberate in-flight action, not a default.
    if env.sequence and env.sequence[player] then
      out[#out + 1] = { role = KeyOwner.ROLE.explicit,
                        name = "queued reversal sequence", player = player }
    end
  end

  for _, t in ipairs(env.trainers or {}) do
    if t and (t.player == 0 or t.player == 1) then
      out[#out + 1] = { role = KeyOwner.ROLE.standing,
                        name = t.name or "trainer", player = t.player }
    end
  end

  return out
end

-- ------------------------------------------------------------------ presses --

-- Did the policy press an ATTACK button in this intent? Directions are excluded
-- for wakeup-coach.lua's reason: holding back to block is not a reversal
-- attempt, and counting it would score every wakeup as perfectly timed.
function WakeupScenario.is_press(intent)
  if type(intent) ~= "table" or type(intent.buttons) ~= "table" then return false end
  for _, b in ipairs(FillPolicy.BUTTONS) do
    if intent.buttons[b] then return true end
  end
  return false
end

-- ------------------------------------------------------------------- rows ---

local OUTCOME_KIND = {
  [Verdict.OUTCOME.exact]   = "good",
  [Verdict.OUTCOME.early]   = "warn",
  [Verdict.OUTCOME.late]    = "warn",
  [Verdict.OUTCOME.none]    = "bad",
  [Verdict.OUTCOME.unknown] = "warn",
}

local PHASE_KIND = {
  off = "info", recording = "good", ready = "good",
  playing = "good", done = "info", blocked = "bad",
}

-- What the tab shows. Pure function of a plain view table, for
-- PhaseStrip.advantage_text's reason: a wording or width bug found offline
-- costs nothing and one found in a log costs a run.
--
--   view = { phase, policy_name, note, player, region = {from,to}, opened,
--            fills, verdict = <Verdict.judge result>, drift,
--            oracle = <string>, tally = <KeyOwner tally> }
function WakeupScenario.rows(view)
  view = view or {}
  local G = "Scenario"
  local rows = {}
  local function push(label, value, kind)
    rows[#rows + 1] = { group = G, label = label, value = value, kind = kind or "info" }
  end

  local phase = view.phase or WakeupScenario.PHASE.off
  local state_text = phase
  if phase == WakeupScenario.PHASE.off then
    state_text = "off -- hotkey 6 arms it"
  end
  push("state", state_text, PHASE_KIND[phase] or "info")

  -- The note is the REASON anything refused, and it must survive the frame it
  -- happened on. A one-shot print lands in bprintf output, which is in no file
  -- anyone can grep.
  if view.note and view.note ~= "" then
    push("note", view.note, phase == WakeupScenario.PHASE.blocked and "bad" or "info")
  end

  if phase == WakeupScenario.PHASE.off then return rows end

  push("policy", view.policy_name or "none chosen",
       view.policy_name and "info" or "warn")

  if view.player == 0 or view.player == 1 then
    push("defender", ("P%d"):format(view.player + 1))
  end

  if view.region then
    push("open region",
         ("rows %d..%d (%d changed)")
         :format(view.region.from, view.region.to, view.opened or 0),
         (view.opened or 0) > 0 and "good" or "bad")
  end

  -- NON-VACUITY, on screen. 0 filled player-frames passes every downstream
  -- reading by saying nothing, and is exactly what a policy pressing nothing
  -- looks like.
  if phase ~= WakeupScenario.PHASE.recording then
    push("filled", ("%d player-frame(s)"):format(view.fills or 0),
         (view.fills or 0) > 0 and "good" or "warn")
  end

  local v = view.verdict
  if v then
    push("verdict", v.text or "?", OUTCOME_KIND[v.outcome] or "info")
    if v.policy then push("verdict policy", v.policy) end
  end

  -- The model disagreeing with itself is a bug worth surfacing rather than
  -- averaging away -- wakeup-coach.lua counts it and nothing rendered it.
  if (view.drift or 0) > 0 then
    push("model drift", ("%d tick(s) the model moved its own answer"):format(view.drift),
         "warn")
  end

  for _, r in ipairs(KeyOwner.rows(view.tally, G)) do rows[#rows + 1] = r end

  push("oracle", view.oracle or "idle -- hotkey 7 asks",
       (view.oracle and view.oracle:match("^UNCOMPARABLE") or
        view.oracle and view.oracle:match("^refused")) and "warn" or "info")

  return rows
end

-- ----------------------------------------------------------------- oracle ---

-- WHAT TO ASK, as a plan window and one variant. Pure; the live half runs it.
--
--   view     = { region = {from,to}, row_count = n, first_press_row = r }
--   max_steps = spec.max_steps(), 200 today
--
-- Returns { ok, reason, from, steps, vary_step, source_step, question }.
--
-- THE QUESTION IS "WOULD THE PRESS ALSO LANDING ONE ROW EARLIER HAVE CHANGED
-- THE OUTCOME", and it is worded that way because MacroOracle.variant changes
-- exactly ONE step: the earlier row gains the press, the original keeps it. That
-- is the input-buffer question -- the one thing verdict.lua explicitly refuses
-- to answer from theory, because this project has not decoded VSAV's buffer.
-- Phrasing it as "instead of" would need two edits and would be a different,
-- unasked experiment reported under this one's name.
--
-- `from` IS ALWAYS 0. The plan is rolled out after macro.seek(0) restores the
-- take's own anchor, and plan step 1 runs from exactly that state. A window
-- starting anywhere else would apply the take's inputs to a state the recording
-- never saw -- verify_macro_oracle.lua:243 pays for that lesson explicitly.
function WakeupScenario.oracle_question(view, max_steps)
  view = view or {}
  local function no(reason) return { ok = false, reason = reason } end

  if type(max_steps) ~= "number" or max_steps < 1 then
    return no("this build does not report a rollout step budget")
  end
  local n = view.row_count
  if type(n) ~= "number" or n < 2 then
    return no("there is no take to ask about")
  end
  local press = view.first_press_row
  if type(press) ~= "number" then
    return no("the policy never pressed, so there is no press to move")
  end
  if press < 1 then
    return no("the press is on row 0 -- there is no earlier row to move it to")
  end

  local steps = n < max_steps and n or max_steps
  local source_step = press + 1          -- rows are 0-based, plan steps 1-based
  if source_step > steps then
    return no(("the press is on row %d, past the %d-step rollout horizon")
              :format(press, steps))
  end

  return {
    ok = true,
    from = 0, steps = steps,
    vary_step = source_step - 1,
    source_step = source_step,
    question = ("would the press on row %d ALSO landing on row %d have changed "
                .. "the outcome?"):format(press, press - 1),
  }
end

-- ============================================================== live ========
--
-- Everything below reads memory or drives the macro. None of it is specced;
-- scripts/probes/macro/verify_wakeup_scenario.lua is what confirms it.

local S = {
  phase = WakeupScenario.PHASE.off,
  note = nil,
  policy = nil, policy_name = nil,
  player = nil,
  region = nil, opened = 0,
  entered_row = nil,
  coach = nil, pressed_latch = false,
  fills = 0, first_press_row = nil,
  filled = {},
  tally = KeyOwner.new_tally(),
  oracle = nil, oracle_phase = "idle",
  trigger = nil,
  was_playing = false,
}

WakeupScenario.state = S

local function reset_run()
  S.region, S.opened, S.entered_row = nil, 0, nil
  S.coach = WakeupCoach.new()
  S.pressed_latch = false
  S.fills, S.first_press_row, S.filled = 0, nil, {}
  S.tally = KeyOwner.new_tally()
  S.oracle, S.oracle_phase = nil, "idle"
end

local function block(msg)
  S.phase = WakeupScenario.PHASE.blocked
  S.note = msg
end

local function have_macro()
  return type(macro) == "table" and type(macro.record) == "function"
     and type(macro.set_open) == "function"
end

local MemoryMap = nil
local function defender_substate()
  MemoryMap = MemoryMap or require 'scripts.state.memory-map'
  local base = (S.player == 0) and MemoryMap.P1_BASE or MemoryMap.P2_BASE
  return memory.readbyte(base + MemoryMap.Player.MOVE_SUBSTATE)
end

-- The row the frame in flight belongs to, per macro.base_frame()'s own doc:
-- `macro.frame() - macro.base_frame()`. NOT emu.framecount(), which subtracts
-- the replay start frame and is silently offset during one.
local function current_row()
  if not (macro.frame and macro.base_frame) then return nil end
  local base = macro.base_frame()
  if not base or base < 0 then return nil end
  return macro.frame() - base
end

-- Facing, as numpad directions for the defender. Read from the dummy snapshot
-- the pipeline already builds rather than re-deriving it -- and it is a numpad
-- direction here because fill-policy deals in what the player is DOING.
local function facing_dirs()
  local n = (S.player or 1) + 1
  local d = globals and globals.state and globals.state.dummy
  local toward, away = 6, 4
  if d then
    -- The snapshot names the KEY, e.g. "P2 Left". Turn it back into a numpad
    -- direction; anything unrecognised leaves the neutral default, which is
    -- visible as a policy that rolls the wrong way rather than one that errors.
    local t = d[("p%d_toward_btn"):format(n)]
    if type(t) == "string" then
      if t:match("Left$") then toward, away = 4, 6
      elseif t:match("Right$") then toward, away = 6, 4 end
    end
  end
  return toward, away
end

-- ------------------------------------------------------------------- arm ----

function WakeupScenario.arm()
  if not have_macro() then
    return block("this build has no macro.* bindings -- the scenario needs them")
  end
  if globals and globals.ui and globals.ui.macroLua and globals.ui.macroLua.playing then
    return block("MacroLua is replaying. Two deliberate input drivers on one "
                 .. "frame is a configuration error, not something to arbitrate "
                 .. "-- stop the recording playback first")
  end

  -- ONE KEY, ONE VERB: "go". Off or blocked -> record a new take. Ready or
  -- done -> replay the one already recorded, which is the repetition a training
  -- loop is for. Mid-recording or mid-replay -> disarm.
  --
  -- So a fresh take from a finished one is press-to-stop, press-to-record. That
  -- is one press more than making `done` re-record, and it buys the thing a
  -- trainer actually wants: the same situation again, immediately, without
  -- having to reproduce the knockdown by hand.
  if S.phase == WakeupScenario.PHASE.ready or S.phase == WakeupScenario.PHASE.done then
    local ok, why = WakeupScenario.replay()
    if not ok then return block(why) end
    return
  end
  if S.phase ~= WakeupScenario.PHASE.off
     and S.phase ~= WakeupScenario.PHASE.blocked then
    return WakeupScenario.disarm("disarmed")
  end

  local PlayerRoles = require 'scripts.state.player-roles'
  S.player = PlayerRoles.dummy_num() - 1

  local toward, away = facing_dirs()
  local index = (globals and globals.config and globals.config.options
                 and globals.config.options.wakeup_scenario_policy) or 3
  local policy, why = WakeupScenario.policy_for(index, { toward = toward, away = away })
  if not policy then return block(why) end
  S.policy, S.policy_name = policy, policy.name

  reset_run()
  S.phase, S.note = WakeupScenario.PHASE.recording, "recording until a knockdown ends"

  local Triggers = require 'scripts.dev.macro-triggers'
  local seen_downed = false
  S.trigger = Triggers.record_until{
    name = "wakeup-scenario",
    max = WakeupScenario.RECORD_MAX_TICKS,
    -- THE STOP EDGE: sub-state 10 having been entered and then left. Level-
    -- testing "not downed" would be true from the first tick and stop the take
    -- immediately; macro-triggers is edge-triggered, which is what makes this
    -- expressible at all.
    when = function()
      local sub = defender_substate()
      if sub == WakeupScenario.DOWNED_SUBSTATE then
        seen_downed = true
        if S.entered_row == nil and macro.is_recording and macro.is_recording() then
          S.entered_row = current_row()
        end
        return false
      end
      return seen_downed
    end,
    on_end = function(res) WakeupScenario._recorded(res) end,
  }
end

-- Replay the take already recorded, WITHOUT re-recording.
--
-- Public because two callers need it -- the hotkey's "go again" branch and the
-- probe -- and reaching into `phase` from outside is how a state machine stops
-- being one. Every per-run counter is reset here, so a second replay's fill
-- count and key-owner tally describe THAT replay rather than the sum of both.
function WakeupScenario.replay()
  if not have_macro() then return false, "this build has no macro.* bindings" end
  if not (S.region and S.opened > 0) then
    return false, "no open region to replay -- record a knockdown first"
  end
  S.fills, S.first_press_row, S.filled = 0, nil, {}
  S.tally = KeyOwner.new_tally()
  S.coach = WakeupCoach.new()
  S.pressed_latch = false
  S.phase, S.note = WakeupScenario.PHASE.ready, "replaying"
  macro.play(false)
  return true
end

function WakeupScenario.disarm(note)
  if type(macro) == "table" then
    if macro.is_recording and macro.is_recording() then macro.stop() end
    if macro.is_playing and macro.is_playing() then macro.stop() end
  end
  if S.trigger then
    local Triggers = require 'scripts.dev.macro-triggers'
    Triggers.cancel(S.trigger)
    S.trigger = nil
  end
  S.phase, S.note = WakeupScenario.PHASE.off, note
  S.policy, S.policy_name = nil, nil
  reset_run()
end

-- Called from macro-triggers' on_end, which runs inside the tick exec hook.
-- Reads memory and mutates the macro document; starts no rollout and advances
-- no frames, which is the one rule that hook imposes.
function WakeupScenario._recorded(res)
  S.trigger = nil
  if res.reason == "bound" then
    return block(("no knockdown in %d tick(s) -- the take was stopped by its "
                  .. "bound, not by the situation"):format(res.ticks or 0))
  end

  local region, why = WakeupScenario.region_of(S.entered_row, res.rows or 0)
  if not region then return block(why) end
  S.region = region

  local changed = macro.set_open(region.from, region.to, S.player, true)
  S.opened = changed or 0
  -- macro.set_open's own doc: "0 means the range meant nothing, which is a
  -- caller bug rather than success".
  if S.opened <= 0 then
    return block(("opening rows %d..%d for P%d changed nothing -- the region is "
                  .. "not open and a replay would just be the recording")
                 :format(region.from, region.to, S.player + 1))
  end

  S.phase = WakeupScenario.PHASE.ready
  S.note  = "ready -- replays when the situation returns to idle, or press "
            .. "hotkey 6 to go now"

  local Triggers = require 'scripts.dev.macro-triggers'
  S.trigger = Triggers.play_when{
    name = "wakeup-scenario-play",
    max = WakeupScenario.PLAY_ARM_TICKS,
    when = function()
      return defender_substate() == WakeupScenario.IDLE_SUBSTATE
    end,
    on_end = function(r)
      S.trigger = nil
      if r.reason == "bound" then
        S.note = ("the situation did not return to idle in %d tick(s) -- press "
                  .. "hotkey 6 to replay anyway"):format(r.ticks or 0)
      end
    end,
  }
end

-- ------------------------------------------------------------- frame hook ---

-- Called from hooks/register-before.lua with the shared key table, AFTER every
-- other writer, and before the single joypad.set. Physically last so that the
-- arbiter's verdict is the one that actually holds -- a rule the pipeline can
-- override by ordering is not a rule.
--
-- Silent (and cheap: two comparisons) whenever nothing is armed.
function WakeupScenario.step_frame(keys)
  if S.phase ~= WakeupScenario.PHASE.playing
     and S.phase ~= WakeupScenario.PHASE.ready then
    return 0
  end
  if not (have_macro() and macro.is_playing and macro.is_playing()) then return 0 end
  if S.phase == WakeupScenario.PHASE.ready then
    S.phase, S.note = WakeupScenario.PHASE.playing, "replaying; the policy is filling"
  end

  -- COLLECT FIRST, WRITE SECOND. FillPolicy.step decides which players the row
  -- leaves open; the arbiter then decides whether we may write them. Applying
  -- inside the callback would make the arbitration decorative -- the bits would
  -- already be in the table by the time it ran.
  local intents = {}
  local row = current_row()
  FillPolicy.step(S.policy, function(player, intent) intents[player] = intent end)

  local filling = {}
  for player in pairs(intents) do filling[player] = true end
  if next(filling) == nil then return 0 end

  local sequence = {}
  for i = 1, 2 do
    local po = player_objects and player_objects[i]
    if po and po.pending_input_sequence ~= nil then sequence[i - 1] = true end
  end

  local opts = (globals and globals.config and globals.config.options) or {}
  local dummy_player = S.player
  local trainers = {}
  local function trainer(on, name)
    if on then trainers[#trainers + 1] = { name = name, player = dummy_player } end
  end
  -- Each of these is one writer in hooks/register-before.lua's dummy branch,
  -- with the option it is gated on. Check this list against that branch when it
  -- changes; an unnamed writer is a silent loser again.
  trainer(opts.dummy_neutral and opts.dummy_neutral ~= 1, "dummy neutral")
  trainer(opts.guard == 2 or opts.guard == 4, "auto-guard")
  trainer(opts.throw_tech == true, "throw tech")

  local decision = KeyOwner.decide(WakeupScenario.claims{
    filling = filling, policy_name = S.policy_name,
    replaying = globals and globals.ui and globals.ui.macroLua
                and globals.ui.macroLua.playing or false,
    sequence = sequence, trainers = trainers,
  })
  KeyOwner.note(S.tally, decision)

  local wrote = 0
  for player, intent in pairs(intents) do
    if KeyOwner.owns(decision, player) then
      FillPolicy.apply_to_keys(keys, player, intent)
      wrote = wrote + 1
      S.fills = S.fills + 1
      if row then S.filled[row] = intent end
      if WakeupScenario.is_press(intent) then
        S.pressed_latch = true
        if S.first_press_row == nil then S.first_press_row = row end
      end
    end
  end
  return wrote
end

-- -------------------------------------------------------------- tick hook ---

-- One logic tick. Judges the POLICY's press, not the pad's -- see the header.
function WakeupScenario.step_tick()
  if S.phase ~= WakeupScenario.PHASE.playing or not S.coach then return end
  local ok, ev = pcall(WakeupCoach.observe, S.player)
  if not ok or type(ev) ~= "table" then return end
  ev.pressed = S.pressed_latch
  ev.policy  = S.policy_name
  S.pressed_latch = false
  WakeupCoach.step(S.coach, ev)
end

-- ------------------------------------------------------------------ oracle --

function WakeupScenario.ask_oracle()
  if S.phase == WakeupScenario.PHASE.off then
    S.oracle = "refused: nothing has been recorded yet"
    return
  end
  if type(spec) ~= "table" or type(spec.rollout) ~= "function" then
    S.oracle = "refused: this build has no spec.rollout"
    return
  end
  S.oracle_phase = "requested"
  S.oracle = "requested -- performing at the next rest point"
end

-- Performed from the frame hook when the machine is at rest. Two frames: seek
-- (deferred to a frame boundary), then roll out.
local ORACLE_WATCH = nil
local function oracle_watch()
  if ORACLE_WATCH then return ORACLE_WATCH end
  MemoryMap = MemoryMap or require 'scripts.state.memory-map'
  local base = (S.player == 0) and MemoryMap.P1_BASE or MemoryMap.P2_BASE
  local P = MemoryMap.Player
  ORACLE_WATCH = {
    { key = "sub", addr = base + P.MOVE_SUBSTATE, size = 1 },
    { key = "x",   addr = base + P.X_POS,         size = 2 },
    { key = "y",   addr = base + P.Y_POS,         size = 2 },
  }
  return ORACLE_WATCH
end

function WakeupScenario.pump_oracle()
  if S.oracle_phase == "idle" then return end
  if macro.is_recording and macro.is_recording() then return end
  if macro.is_playing and macro.is_playing() then return end

  if S.oracle_phase == "requested" then
    -- macro.seek is DEFERRED to a frame boundary, so the rollout cannot happen
    -- on this frame. Asking on the same frame would roll out from wherever the
    -- machine happens to be, which is the exact mistake
    -- verify_macro_oracle.lua:243 names.
    local err = macro.seek and macro.seek(0)
    if err ~= nil and err ~= "" then
      S.oracle, S.oracle_phase = ("refused: macro.seek(0) said %s"):format(tostring(err)), "idle"
      return
    end
    S.oracle_phase = "seeking"
    return
  end

  if S.oracle_phase ~= "seeking" then return end
  S.oracle_phase = "idle"

  local max_steps = (type(spec.max_steps) == "function") and spec.max_steps() or nil
  local q = WakeupScenario.oracle_question(
    { row_count = macro.row_count and macro.row_count() or 0,
      first_press_row = S.first_press_row, region = S.region },
    max_steps)
  if not q.ok then S.oracle = "refused: " .. q.reason; return end

  -- CLOSE THE OPEN ROWS IN THE PLAN. An open row is skipped at inject time per
  -- player, so a plan that left them open would take LIVE input across exactly
  -- the region being asked about -- macro-oracle.lua header note 2, and the
  -- reason plan() closes them by default.
  local doc = { get_row = macro.get_row, row_count = macro.row_count }
  local base = MacroOracle.plan(doc, { steps = q.steps, from = q.from })
  if base.taken == 0 then
    S.oracle = "refused: the plan is entirely padding -- no recording reached it"
    return
  end

  local arg, names = MacroOracle.watch(oracle_watch())
  local function roll(plan)
    return spec.rollout{ steps = plan.steps, watch = arg, inputs = plan.rows }
  end

  -- CONTROL FIRST. Two runs of the identical plan from one anchor. If they
  -- disagree, every answer below is noise wearing a step number, and reporting
  -- one would be worse than reporting nothing.
  local a = roll(base)
  local control = MacroOracle.diverge(a, roll(base), { names = names })
  if not (control.ok and control.equal == true) then
    S.oracle = "UNCOMPARABLE: the rollout is not deterministic from this anchor ("
               .. MacroOracle.describe(control) .. ")"
    return
  end

  local cand = MacroOracle.variant(base, q.vary_step, base.rows[q.source_step])
  if not cand.variant.changed then
    S.oracle = ("vacuous: row %d already holds the same input as row %d, so the "
                .. "question changes nothing")
               :format(q.vary_step - 1, q.source_step - 1)
    return
  end

  local v = MacroOracle.diverge(a, roll(cand), { names = names })
  S.oracle = q.question .. "  " .. MacroOracle.describe(v)
end

-- ------------------------------------------------------------------- view ---

function WakeupScenario.view()
  local coach = S.coach
  return {
    phase = S.phase, note = S.note,
    policy_name = S.policy_name, player = S.player,
    region = S.region, opened = S.opened,
    fills = S.fills,
    verdict = coach and (coach.verdict or (S.phase == WakeupScenario.PHASE.done
                                           and coach.verdict)) or nil,
    drift = coach and coach.drift or 0,
    oracle = S.oracle,
    tally = S.tally,
  }
end

-- The rows the "VSAV Readout" tab renders, ready to append.
function WakeupScenario.readout_rows()
  return WakeupScenario.rows(WakeupScenario.view())
end

-- ----------------------------------------------------------------- attach ---

-- Subscribes the tick half. Returns an unsubscribe, or nil when there is
-- nothing to attach to (the normal case on a build with no frameskip service).
function WakeupScenario.attach()
  local frameskip = require 'scripts.core.frameskip-service'
  if not (frameskip and frameskip.get_current_frame_frameskip_data) then return nil end
  S.coach = WakeupCoach.new()
  return frameskip.get_current_frame_frameskip_data():subscribe(function()
    local ok, err = pcall(WakeupScenario.step_tick)
    if not ok then S.note = "tick error: " .. tostring(err) end
  end)
end

-- Watch playback ending, from the frame hook. Separate from step_frame because
-- step_frame returns early once playback stops, and the transition to `done` is
-- exactly what it would then miss.
function WakeupScenario.frame()
  if not have_macro() then return end
  local playing = macro.is_playing and macro.is_playing() or false
  if S.was_playing and not playing and S.phase == WakeupScenario.PHASE.playing then
    S.phase = WakeupScenario.PHASE.done
    S.note = ("replay finished: %d player-frame(s) filled"):format(S.fills)
  end
  S.was_playing = playing
  local ok, err = pcall(WakeupScenario.pump_oracle)
  if not ok then S.oracle, S.oracle_phase = "error: " .. tostring(err), "idle" end
end

return WakeupScenario
