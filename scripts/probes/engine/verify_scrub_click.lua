--[[
  verify_scrub_click -- the tape is CLICKABLE and DRAGGABLE. Is the click path
  wired, does the pixel it reads invert to the tick the shell drew, does the
  seek it performs move the machine without wiping the tape it was read from --
  and does a whole held gesture seek once per CELL rather than once per frame?

  WHY THIS PROBE EXISTS AT ALL, given scrub_click_spec is green.
  scripts/tests/scrub_click_spec.lua proves the arithmetic against literals. It
  cannot prove any of the four things below, and all four are exactly the shape
  this repo keeps paying for -- an offline spec passing while nothing is wired:

    1. THAT THE CALLBACK RUNS. `imgui.GetMousePos` / `IsMouseClicked` raise
       anywhere except inside an `imgui.register` callback
       (fbneo-rr src/burner/lua/lua_imgui.cpp:166). A spec can only stub them.
       If the slot is taken, or the build has no bridge, the tape is dead and
       every offline check stays green.
    2. THAT THE GEOMETRY IS READABLE FROM IN THERE. `margin.layout()` is a
       different binding on a different clock; nothing guaranteed it answers
       during a render pass.
    3. THE CROSS-SEAM INVERSION, which is the check worth the run. C++ drew the
       tape's first cell at `x1` for tick offset `from`
       (MarginTapeGrid.first_x1 / first_from, CAPTURED at the AddRectFilled call
       site, never recomputed for publication). Feeding that same `x1` back
       through `ScrubClick.hit` must return that same `from`. Two languages, two
       code paths, one number. A Lua-only check here would be two copies of one
       computation agreeing forever.
    4. THAT A SEEK DOES NOT BLANK THE TAPE. `PhaseFeed.expect_seek` is PER
       PLAYER and one `rewind.seek` moves BOTH players' timelines, so an
       announcement to one seat leaves the other's `record` to read the
       backwards jump as a savestate load and call `forget`. The tape then comes
       back from a scrub with one player's past wiped -- which reads as a
       rendering bug in the half that is correct. Found by reading, fixed in
       scripts/state/scrub-live.lua, asserted here against the real feed.

  WHAT THIS RUN CANNOT CHECK, said plainly. NO MOUSE IS PRESSED AND NO POINTER
  IS MOVED. lua_imgui.cpp exposes `GetMousePos`, `IsMouseClicked`,
  `IsMouseDown` and `IsMouseReleased` and NO SETTER for any of them, and
  `xdotool` against the headless rig is explicitly not how this repo drives
  things. So the run exercises everything the click and drag paths do EXCEPT
  the three numbers read off the mouse: it reads the same geometry from the
  same callback, inverts a real drawn pixel through the real `hit`, and drives
  the real `ScrubClick.step` / `act` / `ScrubLive.seek` with the samples a
  pointer would have produced. The pointer itself is verified by a human
  dragging and a photograph -- see the header's second command.

  AND `near` CANNOT APPEAR HERE. `Dev.begin` pins `game_speed` 0, so VSAV
  computes one logic tick per frame and every cell is the first of its frame.
  That is the BEST case and it is why the coverage line below should read
  `near 0`: a `near` cell in this run would mean the first-tick rule is wrong,
  not that the rig is fast. The `near` sentence is specced offline over every
  `behind` from 1 to 200 instead.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_scrub_click.lua \
      --log verify_scrub_click.log \
      --marker VERIFY_SCRUB_CLICK_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it, so the log lands at
  scripts/probes/engine/verify_scrub_click.log. A --log carrying any other
  directory points the poller at a file nothing writes and reports a HANG on a
  run that succeeded.

  WHAT A PASS LOOKS LIKE -- specific enough that a WRONG result is recognisable:

    SUMMARY: 17 passed, 0 failed
    # frames drawn: N > 0                     the imgui callback ran at all
    # tape: region=bottom centre_x=... track=[...]  geometry read from inside it
    # invert: first cell from=-K  x1=...  hit=-K  (agree)
    # ring: count=C oldest=F newest=G         C in the hundreds
    # scrub: cells=100 landable=100 near=0 gone=0
    # seek: asked -20  plan=seek  landed=<newest-20>  current=<same>
    # feed after seek: P1 kept N ticks, P2 kept M ticks   BOTH non-zero
    # refuse: asked -9000  action=refuse  current unchanged
    # drag: 13 frames -> actions begin hold hold step hold hold hold hold step
                                 hold step hold end
    # drag: seeks -10@F -11@G -12@H -13@I      FOUR entries, not thirteen
    # drag: hits=1 steps=3 drags=1  origin=-10 at=-13 active=false
    # hold: 20 frames on one cell, steps=0, current X -> X   (the same X)

  The two lines to read hardest are `# drag: seeks` and `# hold:`. FOUR seeks
  for a thirteen-frame gesture across four cells is the whole point -- thirteen
  would be a seek per frame, which draws an identical picture and costs
  thirteen SpecLoadFroms, thirteen announcements and thirteen republishes. And
  `# hold:` reporting the same frame either side of twenty held frames is the
  control for it: a counter that says 0 can be a counter nobody incremented,
  and `rewind.current()` standing still cannot be.

  Read `near 0` as the pin, not as an absence of coverage (see above). Read
  `# feed after seek:` with EITHER seat at 0 as the both-seats announcement
  having regressed -- that is the defect this probe was written for, and it is
  the one a green spec suite cannot catch alone.

  IF IT TIMES OUT, that says nothing about the click path. The emulator has an
  intermittent spin (phobos/CLAUDE.md, "A TIMEOUT IS NOT A RESULT"); re-run.
  `lemalta status` must be EMPTY first -- a second instance stalls inside
  Dev.begin's settle and looks exactly like a hang in here.
]]

local Dev       = require 'scripts.dev.harness'
local Feed      = require 'scripts.state.phase-feed'
local Strip     = require 'scripts.ui.phase-strip'
local Margin    = require 'scripts.ui.margin'
local ScrubLive = require 'scripts.state.scrub-live'
local ScrubClick = require 'scripts.ui.scrub-click'

local run = Dev.begin{
  title = "the click path: mouse pixel -> tick -> rewind seek",
  log = "verify_scrub_click.log", marker = "VERIFY_SCRUB_CLICK_DONE",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

-- ---------------------------------------------------------------------
-- The build's own surface, before anything is measured on it
-- ---------------------------------------------------------------------

local have_mouse = type(imgui) == "table"
                   and type(imgui.IsMouseClicked) == "function"
                   and type(imgui.GetMousePos) == "function"
Dev.check(run, have_mouse,
  "this build has imgui.GetMousePos / IsMouseClicked (fbneo-rr 7a4f0c9b4)")

local have_ring = ScrubLive.ring() ~= nil
Dev.check(run, have_ring, "this build has the rewind ring bound to Lua")

if not (have_mouse and have_ring) then
  log("# stopping: without both of these every check below would be measuring "
      .. "a build that cannot do this, which is a different finding from a "
      .. "broken click path")
  Dev.finish(run)
  return
end

-- ---------------------------------------------------------------------
-- Drive the tape, and read the click path from inside the render pass
-- ---------------------------------------------------------------------

-- THE REAL CALLBACK, not a stand-in. `ScrubClick.attach` is what
-- hooks/register-start.lua calls; a bare probe has no register-start, so it is
-- called here. Everything the frame body does -- reading the geometry, reading
-- the pointer, asking IsMouseClicked -- then happens on the real clock in the
-- real place, and a binding that raises in there raises here too.
ScrubClick.reset()
local attached, why = ScrubClick.attach()
Dev.check(run, attached == true,
  ("ScrubClick.attach claimed the imgui slot%s")
  :format(attached and "" or (" -- " .. tostring(why))))

-- Half of what register-start does, for the same reason
-- playground_scrolling_tape.lua does it: `Strip.draw` fills `Margin.set_tape`'s
-- slot, and `Margin.tick` is the only Lua caller of `margin.publishtape`. A
-- slot is not a publication. `Margin.attach` is deliberately NOT used -- it
-- publishes off the frameskip subscription while everything else here is
-- hand-driven, and one publisher on each clock is how the two cadences drift.
Strip.attach()

local FRAMES = tonumber(os.getenv("VSAV_HOLD") or "") or 110
local function step(set)
  pcall(joypad.set, set or {})
  Feed.publish()
  Margin.tick(nil)
  emu.frameadvance()
end

-- Enough ticks to fill a visible past, and some movement so the tape has
-- something on it other than one colour -- a tape of a single standing phase
-- and a tape that is not being written to look identical.
local toward = "Right"
for i = 1, FRAMES do
  if i % 20 < 10 then step{ [key("P2 " .. toward)] = true }
  else                step{ [key("P1 Strong Punch")] = (i % 2 == 0) or nil } end
  if i % 40 == 0 then log(("# drove %d/%d frames"):format(i, FRAMES)) end
end

log(("# frames drawn: %d (the imgui callback ran this many times)")
    :format(ScrubClick.frames or 0))
if ScrubClick.last_error then
  log("# callback error: " .. tostring(ScrubClick.last_error))
end

-- NON-VACUITY, and it is the check that catches "the callback pressed nothing".
-- 0 frames means the slot was never invoked, and every geometry number below
-- would then be describing a table nobody read.
Dev.check(run, (ScrubClick.frames or 0) > 0,
  ("the imgui render callback ran (%d frames) -- 0 means the slot is not firing")
  :format(ScrubClick.frames or 0))
Dev.check(run, ScrubClick.last_error == nil,
  ("no binding raised inside the render pass (%s)")
  :format(tostring(ScrubClick.last_error)))

-- ---------------------------------------------------------------------
-- The geometry, read from inside the render pass
-- ---------------------------------------------------------------------

local tape, region = ScrubClick.tape_geometry()
if tape then
  log(("# tape: region=%s centre_x=%.1f track=[%.1f..%.1f] origin_y=%.1f tape_y=%.1f")
      :format(tostring(region), tape.centre_x, tape.track_x,
              tape.track_x + tape.track_w, tape.origin_y, tape.tape_y))
end
Dev.check(run, tape ~= nil and tape.centre_x and tape.track_w and tape.track_w > 0,
  "a tape was drawn and its rectangle is readable from Lua")

-- Also from INSIDE the callback, which is the reading that matters: the
-- geometry binding answering during a render pass is a different fact from it
-- answering afterwards, and only the first one makes the click path work.
Dev.check(run, ScrubClick.last_tape ~= nil,
  "the render callback itself could read margin.layout().tape")
if ScrubClick.last_mouse then
  log(("# pointer: x=%s y=%s (wherever it happens to be -- not a check)")
      :format(tostring(ScrubClick.last_mouse.x), tostring(ScrubClick.last_mouse.y)))
end

-- THE CROSS-SEAM INVERSION. `first_x1` is the literal float C++ handed to
-- AddRectFilled for the cell at tick offset `first_from`. Feed it back through
-- the click rule and it must come out as that same offset.
if tape and type(tape.first) == "table" then
  local f = tape.first
  local y = tape.origin_y + tape.tape_y + 10
  local got = ScrubClick.hit(tape, f.x1, y)
  log(("# invert: first cell from=%s x1=%.1f -> hit=%s")
      :format(tostring(f.from), f.x1, tostring(got)))
  Dev.check(run, got == f.from,
    ("the pixel C++ DREW cell %s at inverts to cell %s (got %s)")
    :format(tostring(f.from), tostring(f.from), tostring(got)))
else
  Dev.check(run, false,
    "the tape published a first cell to invert -- absent means nothing was drawn")
end

-- ---------------------------------------------------------------------
-- The ring, and what the tape says can be reached
-- ---------------------------------------------------------------------

local ring = ScrubLive.ring()
log(("# ring: count=%s oldest=%s newest=%s current=%s")
    :format(tostring(ring.count()), tostring(ring.oldest()),
            tostring(ring.newest()), tostring(rewind.current())))
Dev.check(run, (ring.count() or 0) > 0,
  ("the ring retained states (%s) -- 0 makes every seek below vacuous")
  :format(tostring(ring.count())))

local cov = ScrubLive.coverage(0, 100)
if cov then
  log(("# scrub: cells=%d landable=%d near=%d gone=%d")
      :format(cov.cells, cov.landable, cov.near, cov.gone))
end
Dev.check(run, cov ~= nil and cov.cells > 0,
  "the classifier had cells to classify")
-- PINNED, not observed: at game_speed 0 one tick per frame means every cell is
-- the first of its frame. A `near` here is the first-tick rule being wrong.
Dev.check(run, cov ~= nil and cov.near == 0,
  ("at game_speed 0 no cell is `near` (got %d) -- see the header")
  :format(cov and cov.near or -1))

-- ---------------------------------------------------------------------
-- The seek, and the tape surviving it
-- ---------------------------------------------------------------------

local before_p1 = #Feed.recent(0)
local before_p2 = #Feed.recent(1)
local before_cur = rewind.current()

local ASK = -20
local plan = ScrubClick.act(ASK)
log(("# seek: asked %d  action=%s  ok=%s  frame=%s  landed=%s  behind=%s")
    :format(ASK, tostring(plan and plan.action), tostring(plan and plan.ok),
            tostring(plan and plan.frame), tostring(plan and plan.landed),
            tostring(plan and plan.behind)))
Dev.check(run, plan ~= nil and plan.ok == true and plan.action == "seek",
  ("a landable cell 20 ticks back seeks cleanly (action=%s)")
  :format(tostring(plan and plan.action)))
Dev.check(run, plan ~= nil and plan.landed == plan.frame,
  ("it landed on the frame it planned (%s vs %s)")
  :format(tostring(plan and plan.landed), tostring(plan and plan.frame)))
log(("# notice: [%s] %s")
    :format(tostring(ScrubClick.notice and ScrubClick.notice.kind),
            tostring(ScrubClick.notice and ScrubClick.notice.text)))
Dev.check(run, ScrubClick.notice ~= nil and #ScrubClick.notice.text > 0,
  "the seek produced a sentence to show -- a silent success is indistinguishable "
  .. "from a dead click")

-- THE MACHINE ACTUALLY MOVED. `rewind.current()` is where the ring thinks the
-- machine is; a plan that reports success while this stands still is the whole
-- class of defect this feature is about.
log(("# current: %s -> %s"):format(tostring(before_cur), tostring(rewind.current())))
Dev.check(run, rewind.current() == plan.landed,
  ("the machine is on the frame the plan named (%s, wanted %s)")
  :format(tostring(rewind.current()), tostring(plan and plan.landed)))

-- One tick past the landing, so both feeds' `record` runs with the
-- announcement in hand. Without this the forget has not had a chance to happen
-- and the check below would pass by being early.
step{}

local after_p1 = #Feed.recent(0)
local after_p2 = #Feed.recent(1)
log(("# feed after seek: P1 kept %d ticks (was %d), P2 kept %d (was %d)")
    :format(after_p1, before_p1, after_p2, before_p2))
-- THE DEFECT THIS PROBE WAS WRITTEN FOR. `forget` empties a seat's ring, so a
-- seat that dropped to almost nothing is the seat that was not announced to.
Dev.check(run, after_p1 > 1 and after_p2 > 1,
  ("BOTH seats kept their history across the seek (P1 %d, P2 %d) -- either at "
   .. "~0 is the per-player announcement having regressed"):format(after_p1, after_p2))

-- ---------------------------------------------------------------------
-- The control: a refusal must refuse, and must move nothing
-- ---------------------------------------------------------------------

local cur_before_refuse = rewind.current()
local refused = ScrubClick.act(-9000)
log(("# refuse: asked -9000  action=%s  message=%s")
    :format(tostring(refused and refused.action), tostring(refused and refused.message)))
Dev.check(run, refused ~= nil and refused.ok == false
              and refused.action == "refuse"
              and rewind.current() == cur_before_refuse,
  ("a cell far past the tape refuses and moves nothing (action=%s, current %s->%s)")
  :format(tostring(refused and refused.action), tostring(cur_before_refuse),
          tostring(rewind.current())))
Dev.check(run, ScrubClick.notice ~= nil and ScrubClick.notice.kind == "bad"
              and ScrubClick.notice.text:find("refused", 1, true) ~= nil,
  ("the refusal is SHOWN, not silent (%s)")
  :format(tostring(ScrubClick.notice and ScrubClick.notice.text)))

-- ---------------------------------------------------------------------
-- THE DRAG -- a whole gesture, through the real seek
-- ---------------------------------------------------------------------
--
-- WHAT THIS CAN AND CANNOT SHOW, stated before the run rather than after it.
--
-- NO POINTER IS MOVED AND NO BUTTON IS PRESSED. There is no binding that
-- injects a mouse position or a button state -- lua_imgui.cpp exposes
-- GetMousePos / IsMouseClicked / IsMouseDown / IsMouseReleased and no setter
-- for any of them -- so a probe cannot synthesise a gesture at the pointer.
-- What it CAN do is feed the samples a pointer would have produced into
-- `ScrubClick.step`, which is the function `frame()` calls with them, and let
-- the REAL `ScrubLive.seek` act on the result. So the rule, the counting and
-- the seeking are all live; only the three numbers `frame()` reads off the
-- mouse are supplied here.
--
-- That split is the reason `step` was pulled out of `frame` at all. Everything
-- below this line is checkable; everything left in `frame` needs a hand.
--
-- THE CHECK WORTH THE RUN is the seek COUNT. A gesture of 13 frames that
-- crosses 4 cells must move the machine 4 times. An implementation that seeks
-- per frame draws an identical picture, produces an identical final state and
-- costs 13 SpecLoadFroms plus 13 announcements plus 13 republishes -- nothing
-- on screen would look wrong, so only a count can catch it.

ScrubClick.reset()
local ring_now = rewind.newest()
local drag_ring0 = rewind.current()

-- A gesture the shape a hand makes: press, dwell, cross four cells with three
-- frames each, wander off the band, come back, release. 13 frames, 4 cells.
local GESTURE = {
  { pressed = true, down = true, off = -10 },
  { down = true, off = -10 },
  { down = true, off = -10 },
  { down = true, off = -11 },
  { down = true, off = -11 },
  { down = true, off = nil  },     -- the pointer left the ~20px band
  { down = true, off = nil  },
  { down = true, off = -11 },      -- and came back to the cell it never left
  { down = true, off = -12 },
  { down = true, off = -12 },
  { down = true, off = -13 },
  { down = true, off = -13 },
  { down = false, off = -13 },     -- release
}

local seen, landings = {}, {}
for i, sample in ipairs(GESTURE) do
  local d = ScrubClick.step(sample)
  seen[#seen + 1] = tostring(d.action)
  if d.seek then
    landings[#landings + 1] = ("%d@%s"):format(d.seek, tostring(rewind.current()))
  end
end

log(("# drag: %d frames -> actions %s"):format(#GESTURE, table.concat(seen, " ")))
log(("# drag: seeks %s"):format(table.concat(landings, " ")))
log(("# drag: hits=%d steps=%d drags=%d  origin=%s at=%s active=%s")
    :format(ScrubClick.hits, ScrubClick.steps, ScrubClick.drags,
            tostring(ScrubClick.drag and ScrubClick.drag.origin),
            tostring(ScrubClick.drag and ScrubClick.drag.at),
            tostring(ScrubClick.drag and ScrubClick.drag.active)))

-- THE COUNT. 4 cells visited, so 4 seeks: 1 opening + 3 continuations.
Dev.check(run, ScrubClick.hits == 1 and ScrubClick.steps == 3,
  ("13 frames across 4 cells is 1 press + 3 steps (got %d + %d) -- a larger "
   .. "`steps` is a seek per frame, which looks identical on screen")
  :format(ScrubClick.hits, ScrubClick.steps))
Dev.check(run, ScrubClick.drags == 1,
  ("the gesture was counted as one drag, not %d clicks"):format(ScrubClick.drags))
-- NON-VACUITY, and it is the one that catches a `step` that did nothing at all:
-- 0 seeks passes every count above by saying nothing.
Dev.check(run, #landings == 4,
  ("the drag actually moved the machine four times (got %d) -- 0 is a gesture "
   .. "that decided nothing"):format(#landings))
Dev.check(run, ScrubClick.drag ~= nil and ScrubClick.drag.active == false
              and ScrubClick.drag.at == -13 and ScrubClick.drag.origin == -10,
  ("the release committed at the last cell rather than reverting to the first "
   .. "(origin=%s at=%s active=%s)")
  :format(tostring(ScrubClick.drag and ScrubClick.drag.origin),
          tostring(ScrubClick.drag and ScrubClick.drag.at),
          tostring(ScrubClick.drag and ScrubClick.drag.active)))

-- AND THE MACHINE IS WHERE THE GESTURE LEFT IT. Reading `rewind.current()`
-- rather than the plan, for the reason the single-seek check above does: a plan
-- reporting success while the machine stands still is the defect, not the
-- report.
local want = ring_now - 13
log(("# drag: current %s -> %s (newest at gesture start %s, wanted ~%s)")
    :format(tostring(drag_ring0), tostring(rewind.current()),
            tostring(ring_now), tostring(want)))
Dev.check(run, rewind.current() ~= drag_ring0,
  ("the gesture moved the machine off where it started (%s -> %s)")
  :format(tostring(drag_ring0), tostring(rewind.current())))

-- A HOLD MOVES NOTHING. The control for the count above: with the button down
-- and the pointer still, nothing may seek, and `rewind.current()` proves it
-- rather than a counter proving itself.
ScrubClick.reset()
ScrubClick.step{ pressed = true, down = true, off = -8 }
local held_at = rewind.current()
for _ = 1, 20 do ScrubClick.step{ down = true, off = -8 } end
ScrubClick.step{ down = false, off = -8 }
log(("# hold: 20 frames on one cell, steps=%d, current %s -> %s")
    :format(ScrubClick.steps, tostring(held_at), tostring(rewind.current())))
Dev.check(run, ScrubClick.steps == 0 and rewind.current() == held_at,
  ("20 frames on one cell seeks nothing (steps=%d, current %s->%s)")
  :format(ScrubClick.steps, tostring(held_at), tostring(rewind.current())))

Margin.set_tape(nil)
Dev.finish(run)
