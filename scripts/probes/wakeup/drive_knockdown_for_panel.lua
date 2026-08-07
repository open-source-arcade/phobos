--[[
  Put a real knockdown on screen, then idle so a surface can be looked at.

  IT WAS NAMED FOR A PANEL THAT NO LONGER EXISTS. The VSAV Timeline strip it
  was written to feed was deleted on 2026-08-07 (phobos
  docs/panel-cannibalisation.md). The rig is not panel-specific and did not go
  with it -- it drives a real knockdown and HOLDS it, which is what any
  knockdown surface needs photographed: the VSAV Wakeup tab, the in-game phase
  strip, or the phase tape in the bottom margin band.

  Not a test: it emits its marker and then never finishes, because the point is
  to leave the machine sitting in a state worth inspecting.

  WHY IT EXISTS. A panel screenshot taken on a bare `lemalta launch` shows
  every field as zero -- no match is loaded -- and a zero read outside a match
  says nothing about what a label means inside one. That mistake was made here
  once, and nearly cost a label change made on the strength of it.

  WHY IT DERIVES FROM THE HARNESS. An earlier version of this file inlined
  joypad-key discovery, the savestate load and the game-speed pin, on a guess
  that `require` would not resolve under `lemalta launch --lua`. The guess was
  wrong: package.path already carries phobos/scripts, and harness, situation,
  memory-map and joypad-keys all load fine there. The inlined speed pin is also
  what let the first run go out at the rig's default game_speed 6 -- turbo --
  where the recorder reported a fifth of the game's ticks as never sampled and
  the strip was read as broken when it was showing frameskip.

  Dev.begin gives the savestate, normal speed, infinite time, key discovery and
  the preconditions in one call. Dev.hold keeps the speed and timer pinned
  while idling, which matters precisely because this script outlives a round.

  THE MARKER GOES OUT LAST, AFTER THE HOLD, and until 2026-08-06 it did not.
  That was a code defect, and it made the `test` form below report a clean pass
  on a run whose entire purpose it had just destroyed:

    `lemalta test` polls the log and tears the run down the MOMENT the marker
    appears. This script emitted PANEL_READY at Dev.finish and only THEN began
    idling -- so `test --marker PANEL_READY` killed the state the script exists
    to hold, near-instantly, while collecting two green checks and printing
    SUMMARY: 2 passed, 0 failed. Nothing in that output distinguishes it from a
    run that held the knockdown for a minute.

  The other hold rigs already had this right -- playground_hold_knockdown.lua
  ("THE MARKER GOES OUT LAST, and that ordering is the whole trick") and
  verify_defender_lanes.lua. This one now matches them: a BOUNDED hold runs
  first, then Dev.finish.

  HOW LONG IT HOLDS: VSAV_HOLD_SECONDS, default 45 (the same budget
  playground_hold_knockdown uses), and 0 means FOREVER. That is the one knob
  that makes both forms work off one ordering.

  TO LOOK AT THE PANEL -- hold forever, no poller, no marker:

    VSAV_HOLD_SECONDS=0 lemalta launch --alongside \
      --lua scripts/probes/wakeup/drive_knockdown_for_panel.lua

  `launch` has no --log/--marker (they exist only on the `test` subparser,
  lemalta.py:7431-2) and it does not poll, so the idle loop survives and the
  surface can actually be looked at. The phase tape is in the bottom margin
  band of the GAME window and needs nothing opened. For a docked panel, Alt+L
  opens the second window and you find the tab BY NAME -- they are ImGui docks
  the user can rearrange, so no fixed position is worth quoting. Note that with
  the hold
  infinite, Dev.finish never runs, so no SUMMARY is written: that is correct
  for this form. This is not a test; it is a rig you inspect.

  TO SCORE IT -- the hold is bounded, and the marker arrives after it:

    lemalta test --alongside \
      --lua scripts/probes/wakeup/drive_knockdown_for_panel.lua \
      --log drive_knockdown_for_panel.log --marker PANEL_READY --timeout 200

  The 45-second hold now runs INSIDE that timeout, which is why it is 200 and
  not 60. A screenshot during the window comes from `--setup`, which lemalta
  runs after the harness is up and before it starts polling:

    lemalta test --alongside \
      --setup 'sleep 20; lemalta --display :3 screenshot --which canvas <path>' \
      --lua scripts/probes/wakeup/drive_knockdown_for_panel.lua \
      --log drive_knockdown_for_panel.log --marker PANEL_READY --timeout 200

  (`--which canvas`, not the default `--which game`, or the hires overlay is
  not composited and you get a bare game frame.)

  Log lands at scripts/probes/wakeup/drive_knockdown_for_panel.log.

  EXPECT from the `test` form: SUMMARY: 2 passed, 0 failed, arriving AFTER
  roughly 45 seconds of held frames rather than immediately -- the walk closed
  to within spacing 36 + 4, and the defender's MOVE_SUBSTATE reached 4 during
  the 180-frame window. Sub-state 10 is logged when seen but is not required.
  The timing is now part of the expectation: a 2/0 that lands in a couple of
  seconds means the hold was skipped, which is the exact bug this fixes.
  FAIL LOOKS LIKE: "closed to sweeping range" failing (the walk ran out at 240
  ticks and the sweep was thrown from out of range), or the sub-state 4 check
  failing, which is a whiffed sweep -- a run that reports neither is recording
  nothing happening.

  EXPECT from the `launch` form: the game sits at normal speed with P1 downed
  and the round timer frozen, indefinitely, and the log ends at "# IDLING"
  with no SUMMARY. If the players reset, the timer pin is not holding.

  `[OPEN]` -- no committed log sits beside this probe, so the 2/0 is structural
  (two Dev.check calls), not a measured figure, and this session could not
  launch the emulator to produce one. Any earlier 2/0 anyone remembers seeing
  from the `test` form was produced by the broken ordering and says nothing
  about the hold.
]]
local Dev = require 'scripts.dev.harness'
local Situation = require 'scripts.dev.situation'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "drive a knockdown, then idle with it on the strip",
  log = "drive_knockdown_for_panel.log", marker = "PANEL_READY",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true, inputs = true },
}
if not run then return end
local log = run.log
local k = run.keys

local P = MemoryMap.Player
local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE

local function gap()
  return math.abs(memory.readword(P1 + P.X_POS) - memory.readword(P2 + P.X_POS))
end
local function toward()
  return (memory.readword(P1 + P.X_POS) <= memory.readword(P2 + P.X_POS))
     and k.right or k.left
end

-- The target spacing is the shared one, not a magic number. Situation's
-- point_blank_hit preset is spacing 36 -- the minimum-pushbox distance that
-- makes the EARLIEST active frame connect, which is the whole reason spacing
-- is a declared parameter in that module rather than a constant hidden in a
-- gate.
local WANT_GAP = Situation.preset("point_blank_hit").spacing
log(("# closing to the point_blank_hit spacing: %d"):format(WANT_GAP))

local walked = 0
while gap() > WANT_GAP and walked < 240 do
  joypad.set({ [toward()] = true })
  emu.frameadvance()
  walked = walked + 1
end
log(("# gap %d after %d ticks of walking"):format(gap(), walked))
-- Assert rather than hope. A sweep thrown from out of range produces a
-- perfectly clean recording of nothing happening.
Dev.check(run, gap() <= WANT_GAP + 4,
  ("closed to sweeping range (gap %d, wanted <= %d)"):format(gap(), WANT_GAP + 4))

-- 2HK: the known knockdown, and the control path this project already has a
-- documented sub-state trace for (0 -> 4 -> 10 -> 0).
for _ = 1, 6 do
  joypad.set({ [k.down] = true, [k.hk] = true })
  emu.frameadvance()
end

-- Let the knockdown and getup play out onto the strip, SAMPLING as it goes.
--
-- Sampling only at the end is what the first version did, and it read
-- +0x140 = 0 -- because by then the knockdown had completed and the defender
-- was back to neutral. It then "confirmed" success with Dev.check(run, true),
-- a check that cannot fail and therefore proves nothing while reading as
-- evidence. The knockdown has to be caught DURING its window.
local seen = {}
for _ = 1, 180 do
  seen[memory.readbyte(P2 + P.MOVE_SUBSTATE)] = true
  Dev.hold(run)
  emu.frameadvance()
end

local vals = {}
for v in pairs(seen) do vals[#vals + 1] = v end
table.sort(vals)
log(("# defender sub-states seen during the window: %s")
  :format(table.concat(vals, " ")))

-- 4 is the knockdown value; 10 is the airborne-hit reaction a sweep launches
-- into. Requiring 4 is the honest minimum -- if the sweep whiffed, the
-- defender never leaves 0 and this fails, which is the entire point.
Dev.check(run, seen[4] ~= nil,
  "the defender actually entered the knockdown sub-state (4); without this a "
  .. "whiffed sweep would still 'pass'")
if seen[10] then
  log("# reached sub-state 10 as well -- the airborne-hit reaction (Air_Hit+0x8)")
end

-- THE HOLD RUNS BEFORE THE MARKER, and that ordering is the whole trick.
--
-- Dev.finish emits SUMMARY + the marker, and `lemalta test` tears the run down
-- the moment it sees the marker. Emitting it here -- which this file did until
-- 2026-08-06 -- killed the state the script exists to hold while reporting two
-- clean passes. Same fix, same reason, as playground_hold_knockdown.lua.
--
-- Bounded by default so the `test` form terminates; VSAV_HOLD_SECONDS=0 holds
-- forever for the `launch` form, where nothing is polling and the marker is
-- neither wanted nor read.
local HOLD_SECONDS = tonumber(os.getenv("VSAV_HOLD_SECONDS") or "45") or 45
log(("# IDLING -- the strip holds a real knockdown at normal speed (%s). "
     .. "Alt+L for the panel."):format(
       HOLD_SECONDS > 0 and (HOLD_SECONDS .. "s") or "indefinitely"))

-- The round timer freeze is the reason this can idle at all: without it the
-- round expires, the players reset, and the strip's tail records something that
-- is no longer the situation. Dev.hold re-pins it every frame.
local held = 0
while HOLD_SECONDS <= 0 or held < HOLD_SECONDS * 60 do
  Dev.hold(run)
  emu.frameadvance()
  held = held + 1
end

log(("# hold complete after %d frames"):format(held))
Dev.finish(run)
