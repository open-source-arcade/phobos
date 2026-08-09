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

  PASS, all six:
    * NON-VACUITY: at least one attacking run of >= 10 ticks was seen at all.
      0 runs passes every other check below by saying nothing, and a probe
      pressing keys that do not exist looks precisely like this.
    * a GOTO block was actually entered -- at least one attacking tick whose
      cursor sits in a block the walk reports `ends_here == false`. If Demitri
      never threw a Demon Cradle there is nothing here to measure.
    * that block reports `loops == true` and `next_ptr == 0x12EA42`, matching
      the ROM prediction exactly.
    * THE LOOP RUNS: the cursor is observed at 0x12EA42 on a LATER tick than
      the one where it first entered the block. This is the observation that
      cannot be faked by reading ROM.
    * THE MOVE OUTLIVES THE BLOCK: IS_ATTACKING's remaining run at the tick the
      GOTO block was entered is STRICTLY GREATER than that block's `block_end`.
      Equality would mean the old model was right after all.
    * THE CONTROL: on the 5HP runs the model still publishes an exact
      `actionable`, and it still equals the attack run's own remaining length.

  FAIL LOOKS LIKE: "0 attacking runs" (the motion never came out -- check the
  savestate is in-match and the character is Demitri); a GOTO block entered but
  0 re-entries (the loop is not a loop, and section 2 of the doc is wrong); or
  the control publishing nil, which means the fix withholds too much.

  MADE TO FAIL: reverting phase-model's gate to `if ahead.block_end then` makes
  the "no figure on a looping block" check fail while every other check here
  still passes -- which is what makes it a check about THIS bug.

  NOT YET RUN. Written 2026-08-08 against a rig holding the user's own
  instance, where firing it would have stalled. Nothing below is measured.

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

-- 30 neutral ticks first, as the control every probe here leans on, then five
-- 30-tick cycles alternating a 623+LP and a plain 5HP. Well separated, because
-- a cancelled move's length is decided by the cancel and not by the block.
local NEUTRAL, CYCLE, CYCLES = 30, 30, 5
local dir = forward()
local plan = {}
for i = 1, NEUTRAL do plan[i] = Scenario.row{} end
for c = 1, CYCLES do
  local special = (c % 2 == 1)
  for i = 1, CYCLE do
    local at, row = NEUTRAL + (c - 1) * CYCLE + i, nil
    if special then
      -- 623: forward, down, down-forward+LP. Held three ticks each so the
      -- recogniser sees them under any frameskip.
      if     i <= 3 then row = { dir = dir.f }
      elseif i <= 6 then row = { dir = 2 }
      elseif i <= 9 then row = { dir = dir.df, lp = true }
      end
    elseif i == 1 then
      row = { hp = true }
    end
    plan[at] = Scenario.row{ p1 = row }
  end
end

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
rec:rollout{ steps = NEUTRAL + CYCLE * CYCLES, inputs = plan }
rec:stop()
if unsub then pcall(unsub) end

-- ---------------------------------------------------------------- verdict --

-- Attack runs, as contiguous stretches of IS_ATTACKING. The run's END is the
-- oracle: it is read out of the recording, not out of anything the model said.
local runs, cur = {}, nil
for i, r in ipairs(seen) do
  if (r.attacking or 0) ~= 0 then
    cur = cur or { first = i }
    cur.last = i
  elseif cur then
    runs[#runs + 1] = cur; cur = nil
  end
end
if cur then runs[#runs + 1] = cur end

local long = {}
for _, r in ipairs(runs) do
  if r.last - r.first + 1 >= 10 then long[#long + 1] = r end
end

log(("# neutral ticks: %d   attack runs: %d   >=10 ticks: %d")
  :format(NEUTRAL, #runs, #long))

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

  -- And the model refuses to name a length for it.
  local named = 0
  for i = goto_at, goto_run.last do
    if seen[i].total ~= nil then named = named + 1 end
  end
  Dev.check(run, named == 0,
    ("no exact actionable is published across the looping stretch (%d did)")
      :format(named))
end

-- 6. THE CONTROL. A 0x40 block must STILL publish an exact figure, or this
-- probe is passing for a model that answers nothing at all.
local ctrl_ok, ctrl_seen = 0, 0
for _, r in ipairs(long) do
  local s = seen[r.first]
  if s.ends_here then
    ctrl_seen = ctrl_seen + 1
    if s.total ~= nil and s.total == (r.last - r.first + 1) then
      ctrl_ok = ctrl_ok + 1
    end
  end
end
log(("# ending-block runs: %d   publishing a correct exact figure: %d")
  :format(ctrl_seen, ctrl_ok))
Dev.check(run, ctrl_seen >= 1,
  "at least one run on a block that DOES end -- the control needs a subject")
Dev.check(run, ctrl_seen >= 1 and ctrl_ok == ctrl_seen,
  ("every ending block still names its length exactly (%d of %d)")
    :format(ctrl_ok, ctrl_seen))

Dev.finish(run)
