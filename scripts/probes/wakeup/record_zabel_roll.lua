--[[
  Record a roll from the ANIMATION-DRIVEN handler, and settle how long it lasts.

  tools/roll_handlers_from_rom.py finds two roll implementations:

    kind = timer      Morrigan (and char 14). Phase 4 arms +0x26 = 24 and
                      phase 6 counts it down. A FIXED slide.
    kind = animation  the handler at 0x024EA4, shared by SIX characters --
                      Zabel, Anakaris, Aulbath, Sasquatch, Jedah (and slot 11,
                      Random Select, which is not a fighter). Phase 4 arms
                      nothing; phase 6 does X_POS += X_VELOCITY every tick and
                      exits when ANIM_NEW_FLAG goes negative. The slide lasts
                      as long as the ANIMATION.

  THE QUESTION THIS ANSWERS. "As long as the animation" is ambiguous, and the
  ambiguity has already cost this project a wrong number once: frame flag 0x40
  is a LOOP-BACK, not an end marker, and Morrigan's no-tech pose was measured
  running 18 ticks over a 6-tick block -- three cycles. So an animation-driven
  slide could be one cycle of the roll animation or several, and the ROM alone
  does not say. Only a per-tick recording does.

  ROLES ARE REVERSED HERE. Every catalogued savestate is p1_<char> versus
  Morrigan, so to observe a non-Morrigan defender the ATTACKER must be P2 and
  the recorded player P1. That is the only way to vary the defender with the
  states we have.

    lemalta test --alongside --lua scripts/probes/wakeup/record_zabel_roll.lua \
      --log record_zabel_roll.log --marker ZABEL_DONE --timeout 300
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Observers = require 'scripts.state.observers'
local Recorder  = require 'scripts.dev.recorder'
local Scenario  = require 'scripts.dev.scenario'

local run = Dev.begin{
  title = "an animation-driven roll: how long is the slide?",
  log = "record_zabel_roll.log", marker = "ZABEL_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_zabel.fs",
  streams = true,
  require = { in_match = true },
}
if not run then return end
local log = run.log

if not (type(emu) == "table" and emu.in_rollout) then
  Dev.check(run, false, "needs observable-rollout support"); Dev.finish(run); return
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local defender_id = memory.readbyte(P1 + MemoryMap.Player.CHAR_ID)
log(("# recording P1 char_id %d (attacker is P2)"):format(defender_id))
-- The six that share 0x024EA4. Gate on it: recording the wrong character
-- would answer a question nobody asked, and look like an answer to this one.
local SHARED = { [4]=true, [6]=true, [9]=true, [10]=true, [11]=true, [15]=true }
Dev.check(run, SHARED[defender_id] == true,
  ("P1 uses the shared animation-driven handler (char_id %d)"):format(defender_id))
if not SHARED[defender_id] then Dev.finish(run); return end

-- P2 walks toward P1, then sweeps. Direction from relative position, never a
-- facing byte (Scenario.toward's own warning).
local p2_toward = (memory.readword(P2 + MemoryMap.Player.X_POS)
                   > memory.readword(P1 + MemoryMap.Player.X_POS)) and 4 or 6

local APPROACH, HORIZON = 60, 130
local plan = {}
for i = 1, APPROACH do plan[i] = Scenario.row{ p2 = { dir = p2_toward } } end
for i = 1, HORIZON do
  -- P1 mashes to force the roll, but only after the sweep has landed.
  local p1 = (i > 12) and { dir = p2_toward, lp = (i % 2 == 0) } or nil
  plan[APPROACH + i] = Scenario.row{
    p1 = p1, p2 = { dir = i < 4 and 2 or 5, hk = i < 4 },
  }
end

local rec = Recorder.open{ run = run, base = P1,
                           observers = Observers.WAKEUP, name = "zabel" }
rec:start()
local r, ticks = rec:rollout{ steps = APPROACH + HORIZON, inputs = plan }
rec:stop()

local n, expected = rec:coverage()
Dev.check(run, r and r.restored, "the rollout restored the machine")
Dev.check(run, expected ~= nil and n == expected,
  ("%d samples for a %s-tick span -- every tick captured"):format(n, tostring(expected)))

-- Did a knockdown even happen? Without this the slide measurement below could
-- report 0 and read as "the slide is instant".
local saw_kd, saw_downed, saw_roll = false, false, false
for _, row in ipairs(rec.rows) do
  if row.substate == 4 then saw_kd = true end
  if row.substate == 10 then saw_downed = true end
  if (row.roll_dir or 0) ~= 0 then saw_roll = true end
end
Dev.check(run, saw_kd, "P1 was knocked down (MOVE_SUBSTATE 4)")
Dev.check(run, saw_downed, "P1 reached the downed/getup machine (MOVE_SUBSTATE 10)")
Dev.check(run, saw_roll, "P1 rolled (ROLL_DIRECTION went non-zero)")

-- The measurement: how many ticks does phase 6 (LANDED_STATE 6) last, and how
-- does that compare with one cycle of the roll animation?
local slide_start, slide_end, anim_at_slide = nil, nil, nil
for i, row in ipairs(rec.rows) do
  if row.substate == 10 and (row.landed or 0) == 6 then
    if not slide_start then slide_start = i; anim_at_slide = row.anim end
    slide_end = i
  end
end
if slide_start then
  local slide = slide_end - slide_start + 1
  log(("# animation-driven slide: LANDED_STATE 6 for %d ticks (rows %d..%d)")
    :format(slide, slide_start, slide_end))
  log(("#   anim pointer at slide start: 0x%06X"):format(anim_at_slide or 0))
  log(("#   Morrigan's timer-driven slide, for comparison: 24"))
  Dev.check(run, slide > 0, "the slide lasted a measurable number of ticks")
  -- Whether it is ONE animation cycle or several is the open question; report
  -- the number and let the ROM block length settle it offline rather than
  -- asserting a multiple here.
else
  Dev.check(run, false, "phase 6 (the slide) was never entered -- nothing to measure")
end

Dev.finish(run)
