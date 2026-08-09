--[[
  Does a SPECIAL outlive its animation block, and does the model now say so?

  THE ONE LIVE CHECK docs/move-extent-decoded.md ASKS FOR AND DOES NOT HAVE.
  Everything on that page is `[ROM]`: the player's frame stepper at 0x01505A
  dispatches a 0x80 terminator to `movea.l 0x18(a0),a0` (0x015078), following a
  pointer instead of stopping, and Demitri's LP_Demon_Cradle (0x12E9FA) is
  seven frames terminating 03/80 whose operand is 0x12EA42 -- frame 3 of
  ITSELF. So the animation rises and then spins forever.

  That is a claim about bytes. The size of the resulting error is `[OBSERVED]`
  by the user ("your timeline ends them when the move isnt done") and has never
  been instrumented. This probe instruments it.

  WHY IT MATTERS THAT THIS IS SEPARATE FROM THE SPECS. anim_block_spec and
  phase_model_spec drive the walk with literal fixtures typed out of a ROM
  dump, so they prove the RULE is implemented. They cannot prove the rule is
  the game's. Only a running Demitri can do that, and the specific thing worth
  seeing is the cursor RE-ENTERING 0x12EA42 -- a loop that actually loops.

  THE CONTROL IS THE WHOLE POINT, and without it this probe passes for a model
  that has simply stopped answering. The fix withholds `actionable` on a
  looping block; a bug that withheld it EVERYWHERE would look identical here.
  So the same run also presses 5HP, whose block terminates on a 0x40, and that
  one MUST still publish an exact figure. Two claims, opposite directions, one
  session.

  A NOTE ON WHAT IS ASSERTED VS REPORTED. The overrun magnitude -- how many
  ticks IS_ATTACKING outlives `block_end` -- is REPORTED, not asserted, because
  a Demon Cradle ends on LANDING and that is physics: it depends on where
  Demitri was when it came out. Asserting a number nobody has derived would be
  inventing precision. What IS asserted is the SIGN: strictly greater.

    lemalta test --alongside --no-wait-window \
      --lua scripts/probes/anim/verify_special_extent.lua \
      --log special_extent.log --marker SPECIAL_EXTENT_DONE --timeout 300

  `--no-wait-window` IS NOT OPTIONAL AT THE MOMENT, and it is also correct on
  its own merits. `[MEASURED 2026-08-08]`, fbneo-rr/TODO.md "every
  window-waiting probe dies on `:3`": four consecutive `lemalta test` runs died
  before any Lua ran, on `X_UnmapWindow BadWindow` with a byte-identical
  resource id and serial each time. It is deterministic, so the usual "a
  timeout says nothing, re-run it" does NOT apply here. This probe draws
  nothing and reads only memory, so it has no business waiting for a window in
  the first place.

  THE RIG MUST BE EMPTY FIRST -- `lemalta status`. `--alongside` protects
  another instance from teardown; it does NOT make this probe work beside one.
  A probe fired while a `launch` instance is up stalls after "loading
  savestate" and times out, which reads exactly like a hang in this file.

  PASS, all nine:
    * NON-VACUITY: at least one attacking run of >= 10 ticks was seen at all.
      0 runs passes every other check below by saying nothing, and a probe
      pressing keys that do not exist looks precisely like this.
    * a GOTO block was actually entered -- at least one attacking tick whose
      cursor sits in a block the walk reports `ends_here == false`.
    * that block reports `loops == true` and `next_ptr == 0x12EA42`, matching
      the ROM prediction exactly.
    * THE LOOP RUNS: the cursor is observed at 0x12EA42 on a LATER tick than
      the one where it first entered the block. This is the observation that
      cannot be faked by reading ROM.
    * THE MOVE OUTLIVES THE BLOCK: IS_ATTACKING's remaining run at the tick the
      GOTO block was entered is STRICTLY GREATER than that block's `block_end`.
    * the non-ending stretch is non-empty, and NO exact length is published
      across it. Bounded by the LOOP, not by the run -- see below.
    * THE PER-TICK ORACLE: on every tick of every run where the model DOES name
      a length, that length equals the run's own remaining ticks. 0 wrong.
    * THE CONTROL, which needs a GROUNDED ending block to be about anything: at
      least one such run exists...
    * ...and every one of them still names its length exactly.

  FAIL LOOKS LIKE: "0 attacking runs" (nothing came out -- check the savestate
  is in-match and P1 is Demitri); a GOTO block entered but 0 re-entries (the
  loop is not a loop, and section 2 of the doc is wrong); `grounded
  ending-block runs: 0`, which means the CONTROL has no subject and the run
  proves nothing about normals; or the oracle finding a wrong length.

  MADE TO FAIL, and this was RUN rather than asserted `[MEASURED 2026-08-08]`,
  run special_extent-20260808-233826. Reverting phase-model's `names_its_end`
  to `ahead.ends_here` alone puts the airborne bug straight back:

    # ticks naming a length: 90   wrong: 18   tick 119  anim 0x12ED0A
      air 1  said 16  truly 18  delta -2
    # FAIL every published length equals the attack's real remainder
    # grounded ending-block runs: 2   naming their length correctly: 2
    SUMMARY: 8 passed, 1 failed

  ONE check went red and the CONTROL STAYED GREEN (2 of 2). That is what makes
  the two independent: the failure is attributable to the airborne case and
  not to the model having stopped answering.

  MEASURED 2026-08-08, run special_extent-20260808-232628 (first version):
  the ROM decode is CONFIRMED LIVE. `anim 0x12E9FA  next 0x12EA42` exactly as
  predicted; the cursor re-entered 0x12EA42 on 6 later ticks; and the attack
  ran 45 ticks where the block claimed 19 -- OVERRUN 26.

  THAT RUN ALSO FOUND A SECOND BUG, and it is why the checks above are shaped
  the way they are. At tick 64 the state machine loaded
  Demon_Cradle_Air_Recovery (0x12ED0A), a DIFFERENT animation which genuinely
  terminates on a 0x40 -- so `ends_here` was satisfied and a figure was
  published for 18 ticks. Every one was wrong: short by exactly 2 for fifteen
  of them (16 against 18 truly remaining), then inverted to +2/+3 for the last
  three as the cursor parked on the spent terminator and the countdown climbed
  1 -> 4 -> 4. Demitri was AIRBORNE throughout; the move ends on landing.

  Output lands beside this script as special_extent.ndjson.
]]
local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local Observers  = require 'scripts.state.observers'
local Recorder   = require 'scripts.dev.recorder'
local Scenario   = require 'scripts.dev.scenario'
local Feed       = require 'scripts.state.phase-feed'
local PhaseModel = require 'scripts.state.phase-model'
local AnimBlock  = require 'scripts.state.anim-block'

local run = Dev.begin{
  title = "a special outlives its animation block, and the model says so",
  log = "special_extent.log", marker = "SPECIAL_EXTENT_DONE",
  savestate = "demitri",
  streams = true,
  -- Keyed BY PLAYER, per Harness.begin's own example -- a bare string is not
  -- this option's shape. Demitri specifically: every address below is his,
  -- and results against another character are noise, not a smaller result.
  require = { in_match = true, character = { [1] = "DE" } },
}
if not run then return end
local log = run.log

if not (type(emu) == "table" and emu.in_rollout) then
  Dev.check(run, false, "needs observable-rollout support"); Dev.finish(run); return
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

-- LP_Demon_Cradle, and its loop target, both from ROM. Named rather than
-- rediscovered so a disagreement is visible instead of absorbed.
local CRADLE      = 0x12E9FA
local CRADLE_LOOP = 0x12EA42

-- Which way the dragon punch faces. From RELATIVE POSITION, never from a
-- facing byte -- memory-map records two candidate facing addresses and neither
-- is confirmed, and a probe that guesses wrong inputs 421 instead of 623 and
-- gets a plain crouch, which looks exactly like "the special did not come out".
local function forward()
  return (memory.readword(P1 + P.X_POS) <= memory.readword(P2 + P.X_POS))
     and { f = 6, df = 3 } or { f = 4, df = 1 }
end

-- THE SCHEDULE IS EXPLICIT, NOT A MODULO CYCLE, and that is the fix for the
-- control having no subject twice running.
--
-- Attempt 1 pressed HP for ONE tick and left every other tick of its cycle as
-- an OPEN row -- and an open row is skipped per player at inject time, so a
-- rollout takes LIVE input across it rather than neutral. Attempt 2 held HP
-- for three ticks on closed rows and STILL reported `attack runs: 3`, exactly
-- the three dragon punches. The cycle was 30 ticks and the dragon punch runs
-- 45, so every control press landed INSIDE the still-running special and was
-- eaten. `0 of 0` both times.
--
-- So the moves are spaced by what they actually MEASURE: 5HP is ~36 ticks and
-- the Demon Cradle ~45, and each gets clear air on both sides. A cancelled
-- move's remaining ticks are decided by the cancel, not by the block, and the
-- oracle below would then be measuring the input plan.
local NEUTRAL, STEPS = 30, 195
local dir = forward()
local plan = {}
for i = 1, STEPS do plan[i] = Scenario.row{ p1 = {} } end

-- A grounded normal that terminates -- the CONTROL -- then the special, then
-- the control again so a single missed input cannot empty it.
local function press(at, row) plan[at] = Scenario.row{ p1 = row } end
local function normal_at(t)
  for i = 0, 2 do press(t + i, { hp = true }) end
end
local function cradle_at(t)
  -- 623: forward, down, down-forward+LP. Held three ticks each so the
  -- recogniser sees them under any frameskip.
  for i = 0, 2 do press(t + i, { dir = dir.f }) end
  for i = 3, 5 do press(t + i, { dir = 2 }) end
  for i = 6, 8 do press(t + i, { dir = dir.df, lp = true }) end
end

normal_at(NEUTRAL + 1)   --  31 -> run ~37..73
cradle_at(85)            --  85 -> run ~92..137
normal_at(145)           -- 145 -> run ~151..187, complete before 195

local rec = Recorder.open{ run = run, base = P1,
                           observers = Observers.PHASES,
                           name = "special_extent" }

local seen = {}
local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end
local unsub = frameskip.get_current_frame_frameskip_data():subscribe(function()
  Feed.publish()
  local rb = function(a) return memory.readbyte(a) end
  local ptr = memory.readdword(P1 + P.ANIM_FRAME_PTR)
  local m   = PhaseModel.lanes(Feed.observe(P1), rb)
  local b   = AnimBlock.ptr_plausible(ptr) and AnimBlock.cached(rb, ptr) or nil
  local ah  = AnimBlock.ptr_plausible(ptr)
              and AnimBlock.ahead(rb, ptr, memory.readbyte(P1 + P.ANIM_TIMER))
              or nil
  seen[#seen + 1] = {
    attacking = memory.readbyte(P1 + P.IS_ATTACKING),
    air       = memory.readbyte(P1 + P.AIR_STATE),
    anim      = ptr,
    ends_here = ah and ah.ends_here or false,
    loops     = (b and b.loops) or false,
    next_ptr  = b and b.next_ptr or nil,
    block_end = ah and ah.block_end or nil,
    -- The model's own figure, read directly. The feed passes only EXACT
    -- figures through, so checking the transport would leave this untested.
    total     = m.actionable and m.actionable.frames or nil,
    reason    = m.reason and m.reason.code or nil,
  }
end)

rec:start()
rec:rollout{ steps = STEPS, inputs = plan }
rec:stop()
if unsub then pcall(unsub) end

-- ---------------------------------------------------------------- verdict --

-- Attack runs, as contiguous stretches of IS_ATTACKING. The run's END is the
-- oracle: it is read out of the recording, not out of anything the model said.
-- A RUN STILL GOING AT THE LAST TICK IS DROPPED, and this is not tidiness.
-- The oracle is `last - i + 1`, read backwards from where the run ENDED; if
-- the recording stopped first, `last` is the plan's end and every figure
-- derived from it is short by however much was cut off. That would report the
-- model wrong for a reason belonging entirely to the probe.
local runs, cur, truncated = {}, nil, 0
for i, r in ipairs(seen) do
  if (r.attacking or 0) ~= 0 then
    cur = cur or { first = i }
    cur.last = i
  elseif cur then
    runs[#runs + 1] = cur; cur = nil
  end
end
if cur then truncated = 1 end   -- still attacking at the last tick: unusable

local long = {}
for _, r in ipairs(runs) do
  if r.last - r.first + 1 >= 10 then long[#long + 1] = r end
end

log(("# neutral ticks: %d   complete attack runs: %d   >=10 ticks: %d   "
     .. "dropped as truncated: %d"):format(NEUTRAL, #runs, #long, truncated))

-- 1. NON-VACUITY. Zero runs satisfies every check below by saying nothing.
Dev.check(run, #long >= 1,
  ("at least one attacking run of >=10 ticks (got %d)"):format(#long))

-- 2..5. The looping special.
local goto_run, goto_at = nil, nil
for _, r in ipairs(long) do
  for i = r.first, r.last do
    if not seen[i].ends_here and seen[i].loops then
      goto_run, goto_at = r, goto_at or i
      break
    end
  end
  if goto_run then break end
end

if not goto_run then
  Dev.check(run, false,
    "a GOTO block was entered while attacking -- no Demon Cradle came out, so "
    .. "there is nothing here to measure")
else
  local s = seen[goto_at]
  log(("# GOTO block at tick %d  anim 0x%06X  next 0x%06X  block_end %s")
    :format(goto_at, s.anim or 0, s.next_ptr or 0, tostring(s.block_end)))

  Dev.check(run, s.next_ptr == CRADLE_LOOP,
    ("the jump operand is 0x%06X as the ROM predicts (got 0x%06X)")
      :format(CRADLE_LOOP, s.next_ptr or 0))

  -- THE OBSERVATION THAT ROM CANNOT MAKE: the loop target is reached again,
  -- on a later tick than the one that entered the block.
  local reentries = 0
  for i = goto_at + 1, goto_run.last do
    if seen[i].anim == CRADLE_LOOP then reentries = reentries + 1 end
  end
  log(("# cursor re-entered 0x%06X on %d later ticks")
    :format(CRADLE_LOOP, reentries))
  Dev.check(run, reentries >= 1,
    "the loop actually loops -- the cursor returns to the GOTO target")

  -- THE HEADLINE. The move outlives the block, and by how much is reported.
  local left = goto_run.last - goto_at + 1
  local overrun = s.block_end and (left - s.block_end) or nil
  log(("# attack run had %d ticks left; the block claimed %s -- overrun %s")
    :format(left, tostring(s.block_end), tostring(overrun)))
  Dev.check(run, s.block_end ~= nil and left > s.block_end,
    ("the move outlives its block (%d ticks left vs block_end %s)")
      :format(left, tostring(s.block_end)))

  -- And the model refuses to name a length while the cursor is IN the loop.
  --
  -- PER-TICK, AND BOUNDED BY THE LOOP RATHER THAN BY THE RUN. The first
  -- version asserted "nothing published between here and the end of the
  -- attack" and reported 18 violations -- but 18 of those ticks were NOT in
  -- the loop at all: the state machine had already loaded
  -- Demon_Cradle_Air_Recovery, a different animation that genuinely ends. A
  -- check whose window is wrong reports a real defect in the wrong place, and
  -- the temptation is then to widen the gate that was never at fault.
  local in_loop, named = 0, 0
  for i = goto_at, goto_run.last do
    if not seen[i].ends_here then
      in_loop = in_loop + 1
      if seen[i].total ~= nil then named = named + 1 end
    end
  end
  log(("# ticks inside a non-ending block: %d   of those naming a length: %d")
    :format(in_loop, named))
  Dev.check(run, in_loop >= 1, "the loop stretch is non-empty")
  Dev.check(run, named == 0,
    ("no exact actionable while the animation does not end (%d did)")
      :format(named))
end

-- 6. THE PER-TICK ORACLE, over EVERY attacking tick of every run.
--
-- This is the check that would have caught the airborne bug on its own, and
-- the coarse version did not have it. Wherever the model names a length, that
-- length must equal the run's OWN remaining ticks -- an oracle read backwards
-- out of the recording, never out of anything the model said.
local named_total, named_wrong, first_wrong = 0, 0, nil
for _, r in ipairs(runs) do
  for i = r.first, r.last do
    local s = seen[i]
    if s.total ~= nil then
      named_total = named_total + 1
      local truly = r.last - i + 1
      if s.total ~= truly then
        named_wrong = named_wrong + 1
        first_wrong = first_wrong or
          ("tick %d  anim 0x%06X  air %d  said %d  truly %d  delta %d")
            :format(i, s.anim or 0, s.air or 0, s.total, truly, s.total - truly)
      end
    end
  end
end
log(("# ticks naming a length: %d   wrong: %d   %s")
  :format(named_total, named_wrong, first_wrong or ""))
Dev.check(run, named_wrong == 0,
  ("every published length equals the attack's real remainder (%d wrong of %d)")
    :format(named_wrong, named_total))

-- 7. THE CONTROL, and it needs a GROUNDED ending block to be about anything.
--
-- `ending-block runs: 0` is what the first run reported, because the 5HP
-- presses never came out at all -- so nothing checked that normals still work
-- and the fix could have broken every one of them invisibly. `0 of 0` is kept
-- a FAILURE deliberately: an empty set must not pass.
local ctrl_ok, ctrl_seen = 0, 0
for _, r in ipairs(long) do
  local s = seen[r.first]
  if s.ends_here and (s.air or 0) == 0 then
    ctrl_seen = ctrl_seen + 1
    if s.total ~= nil and s.total == (r.last - r.first + 1) then
      ctrl_ok = ctrl_ok + 1
    end
  end
end
log(("# grounded ending-block runs: %d   naming their length correctly: %d")
  :format(ctrl_seen, ctrl_ok))
Dev.check(run, ctrl_seen >= 1,
  "at least one GROUNDED run on a block that DOES end -- the control needs a "
  .. "subject, and 0 of 0 is not a pass")
Dev.check(run, ctrl_seen >= 1 and ctrl_ok == ctrl_seen,
  ("every grounded ending block still names its length exactly (%d of %d)")
    :format(ctrl_ok, ctrl_seen))

Dev.finish(run)
