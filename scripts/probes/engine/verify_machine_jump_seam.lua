--[[
  verify_machine_jump_seam -- a rewind seek now ANNOUNCES itself. Does the
  emulator actually fire it, does it reach every consumer that a savestate load
  reaches, and is the stall it was written to cure a real stall?

  THE THREE THINGS A GREEN scripts/tests/machine_jump_spec.lua CANNOT PROVE,
  and all three are the shape CLAUDE.md names -- an offline spec passing while
  nothing is wired:

    1. THAT `rewind.registerseek` EXISTS AND FIRES. It is new C++
       (fbneo-rr src/burner/lua/lua_rewind.cpp). A spec can only stub it. If it
       does not fire, scripts/state/scrub-live.lua's fallback covers the clicked
       tape and NOTHING covers a bare `rewind.step` -- and every offline check
       stays green either way.
    2. THAT rewind.inspect / rewind.scan STAY SILENT. They call RewindSeek()
       internally, up to `count` times for a scan, and put the machine back.
       Hanging the announcement on RewindSeek() rather than on the bindings
       would announce hundreds of jumps across a window that ends exactly where
       it began, and every consumer would invalidate itself hundreds of times.
       This is the check that distinguishes the two designs, and it can only be
       made against the real buffer.
    3. THE FRAMESKIP STALL, which is the finding this whole probe is for.
       scripts/core/frameskip-service.lua drops any tick whose logical-frame
       delta is `0 or > 127` -- forward-only, written to absorb a rollback. A
       rewind seek moves that counter BACKWARDS by the distance scrubbed, which
       the gate cannot tell from noise, so the tick stream stalls for exactly
       that many ticks. Every service downstream runs on that stream, and
       fbneo-rr's panel drops a publication older than 8 ticks -- so a scrub of
       more than 8 ticks makes the timeline DISAPPEAR, which is the symptom the
       user reported. `[OPEN]` until this run.

  IT MEASURES THE STALL BEFORE IT MEASURES THE FIX, deliberately. Phase B
  detaches the seam's anchor reset and seeks; if the tick stream does NOT stall
  there, the fix is a fix for nothing and every check after it is vacuous
  rather than passing. A repair whose defect cannot be reproduced is not
  evidence. Phase C re-attaches and repeats, and the pass condition is that the
  two disagree.

  WHAT THIS RUN CANNOT CHECK. No mouse is pressed, so the CLICKED path is not
  exercised -- `scripts/probes/engine/verify_scrub_click.lua` covers the pixel
  inversion, and the click itself is a human plus a photograph. And the PAUSE
  cannot be observed: `Dev.begin` drives frames itself rather than through
  `GameLoop.tick()`, which is the only consumer of the request, so this asserts
  `GameLoop.pausePending()` -- that a pause was ASKED for -- and says so rather
  than claiming the emulator stopped.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_machine_jump_seam.lua \
      --log verify_machine_jump_seam.log \
      --marker VERIFY_MACHINE_JUMP_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it, so the log lands at
  scripts/probes/engine/verify_machine_jump_seam.log. A --log carrying any
  other directory points the poller at a file nothing writes and reports a HANG
  on a run that succeeded.

  WHAT A PASS LOOKS LIKE -- specific enough that a WRONG result is recognisable:

    SUMMARY: 14 passed, 0 failed
    # binding: rewind.registerseek present
    # ring: count=C oldest=F newest=G            C in the hundreds
    # A/announce: seeks=1 hook_fired=1 landed=<newest-30> how=seek
    # A/facts: history_survives=true anchors_survive=false session_survives=true
    # A/menu: show_menu unchanged across the seek        <- the reason for the seam
    # B/unpatched: seek back 30 -> ticks in the next 40 frames = 0..a few
    # C/patched:   seek back 30 -> ticks in the next 40 frames >= 30
    # C/beats-B: patched ticks EXCEED unpatched by >= 20
    # pause: requested=true (not observable here; GameLoop.tick consumes it)

  THE LOAD-BEARING LINE IS `C/beats-B`. If B and C agree, either the stall is
  not real or the anchor reset is not reached, and BOTH make every other line
  here a coincidence -- so the probe fails rather than passing quietly.

  `# A/menu: show_menu unchanged` is the other one worth reading: a scrub that
  closes the menu means the seek is being routed through savestate semantics,
  which is exactly the mistake the seam exists to make impossible.

  IF IT TIMES OUT, that says nothing about the seam. The emulator has an
  intermittent spin (phobos/CLAUDE.md, "A TIMEOUT IS NOT A RESULT"); re-run.
  `lemalta status` must be EMPTY first -- a second instance stalls inside
  Dev.begin's settle and looks exactly like a hang in here.
]]

local Dev         = require 'scripts.dev.harness'
local MachineJump = require 'scripts.core.machine-jump'
local Frameskip   = require 'scripts.core.frameskip-service'
local GameLoop    = require 'scripts.core.game-loop'
local ScrubLive   = require 'scripts.state.scrub-live'

local run = Dev.begin{
  title = "the machine-jump seam: does a rewind seek announce itself",
  log = "verify_machine_jump_seam.log", marker = "VERIFY_MACHINE_JUMP_DONE",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log = run.log

-- ---------------------------------------------------------------------
-- The build's own surface, before anything is measured on it
-- ---------------------------------------------------------------------

local have_binding = type(rewind) == "table"
                     and type(rewind.registerseek) == "function"
Dev.check(run, have_binding,
  "this build has rewind.registerseek (the announcement binding)")
log(("# binding: rewind.registerseek %s")
    :format(have_binding and "present" or "MISSING"))

local ring = ScrubLive.ring()
Dev.check(run, ring ~= nil, "this build has the rewind ring bound to Lua")

if not (have_binding and ring) then
  log("# stopping: without both of these every check below would be measuring "
      .. "a build that cannot do this, which is a different finding from a "
      .. "broken seam")
  Dev.finish(run)
  return
end

-- Fill the ring by playing. GATE ON WHAT THE RING PUBLISHES rather than
-- "advance N frames and hope": a run that seeks into an underfilled ring
-- refuses, and a refusal is indistinguishable from a broken announcement.
local WANT = 90
for _ = 1, 240 do
  if rewind.count() >= WANT then break end
  emu.frameadvance()
end
log(("# ring: count=%d oldest=%s newest=%s")
    :format(rewind.count(), tostring(rewind.oldest()), tostring(rewind.newest())))
Dev.check(run, rewind.count() >= WANT,
  ("the ring holds at least %d frames to seek within (non-vacuity: a seek "
   .. "into an empty ring is refused, which looks like a silent announcement)")
  :format(WANT))
if rewind.count() < WANT then Dev.finish(run) return end

-- ---------------------------------------------------------------------
-- PHASE A -- does the emulator fire it, and does it carry the right facts
-- ---------------------------------------------------------------------

MachineJump.reset()

local heard = { n = 0 }
MachineJump.subscribe{ name = "probe witness", fact = "anchors_survive",
  on_lost = function(ev)
    heard.n = heard.n + 1
    heard.last = ev
  end }

local installed, why = MachineJump.install_rewind_hook()
Dev.check(run, installed == true,
  ("install_rewind_hook succeeded%s"):format(installed and "" or (" -- " .. tostring(why))))

-- A menu-state canary. THE WHOLE POINT OF THE SEAM is that a scrub must not do
-- what a savestate load does, and closing the user's menu is the consequence
-- that would be most obvious to them and least obvious in a log.
globals = globals or {}
globals.ui = globals.ui or {}
local menu_before = true
globals.ui.show_menu = menu_before

local target = rewind.newest() - 30
local moved = rewind.seek(target)
Dev.check(run, moved == true, ("rewind.seek(%d) moved the machine"):format(target))
log(("# A/announce: seeks=1 hook_fired=%d landed=%s how=%s")
    :format(heard.n,
            heard.last and tostring(heard.last.cframe) or "nil",
            heard.last and tostring(heard.last.how) or "nil"))

Dev.check(run, heard.n == 1,
  "the seek announced EXACTLY ONCE -- 0 means the emulator hook did not fire, "
  .. "more than 1 means two writers are announcing the same jump")
Dev.check(run, heard.last ~= nil and heard.last.cframe == target,
  "and it carried the frame actually landed on, not the one requested")
Dev.check(run, heard.last ~= nil and heard.last.how == "seek",
  "and named which binding did it")

if heard.last then
  local f = heard.last.facts
  log(("# A/facts: history_survives=%s anchors_survive=%s session_survives=%s")
      :format(tostring(f.history_survives), tostring(f.anchors_survive),
              tostring(f.session_survives)))
  Dev.check(run, f.history_survives == true and f.anchors_survive == false
                 and f.session_survives == true,
    "a seek keeps history and session and loses anchors")
end

log(("# A/menu: show_menu %s across the seek")
    :format(globals.ui.show_menu == menu_before and "unchanged" or "CHANGED"))
Dev.check(run, globals.ui.show_menu == menu_before,
  "the scrub did NOT close the menu -- firing registerload on a seek would "
  .. "have, and that is the mistake this seam exists to make impossible")

-- rewind.inspect seeks internally and restores. It must announce NOTHING.
local before_inspect = heard.n
local visited = 0
rewind.inspect(rewind.newest() - 5, function() visited = visited + 1 end)
Dev.check(run, visited == 1,
  "rewind.inspect ran its callback (non-vacuity: an inspect that visited "
  .. "nothing announces nothing for the wrong reason)")
Dev.check(run, heard.n == before_inspect,
  "rewind.inspect announced NOTHING -- it puts the machine back, so from every "
  .. "consumer's point of view it never moved")

-- ---------------------------------------------------------------------
-- PHASE B -- the stall, UNPATCHED. Make the defect happen before curing it.
-- ---------------------------------------------------------------------

-- Count ticks by subscribing to the very stream the gate feeds.
local function tick_counter()
  local n = 0
  local off = Frameskip.get_current_frame_frameskip_data():subscribe(function()
    n = n + 1
  end)
  return function() return n end, off
end

local function ticks_over(frames)
  local count, off = tick_counter()
  for _ = 1, frames do emu.frameadvance() end
  local n = count()
  if off then off() end
  return n
end

-- The control first: with no seek at all, how many ticks does 40 frames carry?
-- game_speed is pinned 0 by Dev.begin, so this should be ~40 and it is what
-- makes "0 after a seek" mean something.
local baseline_ticks = ticks_over(40)
log(("# B/control: 40 quiet frames carried %d ticks"):format(baseline_ticks))
Dev.check(run, baseline_ticks >= 30,
  "the tick stream is alive at all (non-vacuity: a dead stream would make the "
  .. "stall below unmeasurable AND look exactly like one)")

-- Now seek with the anchor reset DETACHED, which is what the code did before
-- this change.
MachineJump.reset()
rewind.seeknewest()
for _ = 1, 20 do emu.frameadvance() end
rewind.seek(rewind.newest() - 30)
local unpatched = ticks_over(40)
log(("# B/unpatched: seek back 30 -> %d ticks in the next 40 frames")
    :format(unpatched))

-- ---------------------------------------------------------------------
-- PHASE C -- the same seek with the seam attached
-- ---------------------------------------------------------------------

MachineJump.reset()
MachineJump.subscribe{ name = "frameskip tick anchor", fact = "anchors_survive",
  on_lost = function() Frameskip.resetTickAnchor() end }

rewind.seeknewest()
for _ = 1, 20 do emu.frameadvance() end
rewind.seek(rewind.newest() - 30)
local patched = ticks_over(40)
log(("# C/patched:   seek back 30 -> %d ticks in the next 40 frames")
    :format(patched))

log(("# C/beats-B: patched %d vs unpatched %d (delta %d)")
    :format(patched, unpatched, patched - unpatched))

-- THE LOAD-BEARING PAIR. Either of these failing makes every other line in
-- this run a coincidence, and the header says so.
Dev.check(run, unpatched < baseline_ticks - 15,
  "THE STALL IS REAL: an unannounced seek back 30 ticks costs the tick stream "
  .. "most of the next 40 frames. If this passes trivially the gate is not "
  .. "forward-only any more and the fix is a fix for nothing")
Dev.check(run, patched >= unpatched + 20,
  "AND THE ANCHOR RESET CURES IT: with the seam attached the same seek keeps "
  .. "the tick stream running")

-- ---------------------------------------------------------------------
-- The pause request -- asserted as a REQUEST, because that is what is
-- observable from a driver that does not call GameLoop.tick()
-- ---------------------------------------------------------------------

GameLoop.takePause()
local pause_before = GameLoop.pausePending()
local asked = ScrubLive.pause_after_seek()
local pause_after = GameLoop.pausePending()
GameLoop.takePause()
log(("# pause: requested=%s (not observable here; GameLoop.tick consumes it)")
    :format(tostring(asked)))
Dev.check(run, pause_before == false and asked == true and pause_after == true,
  "a seek asks GameLoop for a pause -- the user's 'the player shouldn't be "
  .. "able to input new inputs at first', answered by stopping the machine "
  .. "rather than by writing to the pad")

MachineJump.reset()
Dev.finish(run)
