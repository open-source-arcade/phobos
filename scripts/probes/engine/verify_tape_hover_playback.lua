--[[
  verify_tape_hover_playback -- the two things the tape deck gained: a hover
  that names the frame under the pointer, and a REVIEW that plays a bounded
  stretch back and HOLDS by itself at the end.

  WHY THIS PROBE EXISTS, given transport_spec (54 cases) and scrub_click_spec
  (26) are green. Those prove the arithmetic and the wording against literals.
  Four things they cannot prove, and every one of them is this repo's recurring
  shape -- an offline spec passing while nothing is wired:

    1. THAT THE HOVER'S GEOMETRY IS READABLE FROM INSIDE THE RENDER PASS.
       `imgui.GetMousePos` raises anywhere except inside an `imgui.register`
       callback (fbneo-rr src/burner/lua/lua_imgui.cpp:166) and
       `margin.layout()` is a different binding on a different clock. A spec can
       only stub both.
    2. THE CROSS-SEAM INVERSION, THROUGH THE HOVER THIS TIME. C++ drew the
       tape's first cell at `x1` for tick offset `from` (MarginTapeGrid.first_x1
       / first_from, captured at the AddRectFilled call site). Feeding that same
       `x1` back through `ScrubClick.hover_of` must return that same `from`. Two
       languages, two code paths, one number -- and it is the check that would
       catch the hover growing its own inverse of the draw rule.
    3. THAT THE VERDICT COMES FROM THE REAL RING. `ScrubLive.classify_one` is
       `Scrub.classify` against `rewind.has`. Offline it is fed a literal ring;
       here it is fed the one the emulator actually kept, and a hover whose
       `frame` is nil on a machine that has been running for a hundred frames
       means the feed's stamps are not reaching the classifier.
    4. THAT A REVIEW PASS ACTUALLY SEEKS, RUNS AND ASKS TO STOP. `pass_step` is
       pure and every branch is specced; nothing offline can show that the frame
       it watches is the frame the machine is really on, or that the origin it
       was armed with is reachable by running forward.

  WHAT THIS RUN CANNOT CHECK, said plainly, twice:

    NO MOUSE IS MOVED AND NO KEY IS PRESSED. There is no binding that injects a
    pointer position or a click, and `xdotool` against the rig is explicitly not
    how this repo drives things. So the hover is driven by feeding REAL drawn
    pixel coordinates through the REAL `hover_of` with the REAL classifier --
    everything the hover does except the pointer being there. The deck key is
    driven by calling `Transport.act("review")` directly, which is what the
    button's `if imgui.Button(...)` calls. The pointer and the press are
    verified by a human and a photograph -- see the second command below.

    THE MACHINE NEVER ACTUALLY STOPS IN HERE, AND THAT IS CORRECT RATHER THAN A
    GAP. `GameLoop.requestPause` is consumed by `GameLoop.tick`, and
    scripts/dev/harness.lua drives its own frames and never calls it -- a probe
    that stranded itself paused halfway through its own run would hang. So the
    observable this asserts is the REQUEST (`GameLoop.pausePending()`), exactly
    as `ScrubLive.pause_after_seek` returns whether it asked rather than whether
    it landed. The probe then CONSUMES the request with `GameLoop.takePause()`
    so it does not leak into the rest of the run, and closes the pass with one
    hand-built `paused = true` reading -- which is stubbed, is the only stubbed
    reading in the file, and is called out in the log line it produces.

  AND `near` SHOULD NOT APPEAR. `Dev.begin` pins `game_speed` 0, so VSAV
  computes one logic tick per frame and every cell is the first tick of its
  frame. `# hover:` lines reading `lands N ticks early` here would mean the
  first-tick rule is wrong, not that the rig is fast.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_tape_hover_playback.lua \
      --log verify_tape_hover_playback.log \
      --marker VERIFY_TAPE_HOVER_PLAYBACK_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it, so the log lands at
  scripts/probes/engine/verify_tape_hover_playback.log. A --log carrying any
  other directory points the poller at a file nothing writes and reports a HANG
  on a run that succeeded.

  TO PHOTOGRAPH IT INSTEAD -- this is DRAWN, and a probe cannot see pixels:

    lemalta --display :1 training vsavj --alongside
    # then hover the tape at the bottom of the screen and press << on the deck
    DISPLAY=:1 import -window root ~/Documents/screencaps4claude/deck.png

  `import -window root` rather than `lemalta screenshot --which canvas`: canvas
  CROPS silently at this rig size (phobos/CLAUDE.md, [MEASURED 2026-08-06], 712
  wide against a 1041 shell) and the deck is a floating window near the edge.

  WHAT A PASS LOOKS LIKE -- specific enough that a WRONG result is recognisable:

    SUMMARY: 14 passed, 0 failed
    # frames drawn: N > 0                          the imgui callback ran
    # tape: region=bottom centre_x=... track=[...]
    # invert: first cell from=-K  x1=...  hover.off=-K  (agree)
    # hover: off=-K frame=<a real frame number> state=landable
    # hover line: "TAPE -00K t  f00012345  click lands here"    48 chars
    # hover off-tape: "TAPE -----t  f---------  pointer off the tape"  48 chars
    # ring: count=C oldest=F newest=G              C in the hundreds
    # review: asked -60  origin=<newest>  landed=<newest-60>  armed=running
    # pass: fired at frame <origin>, after <D> driven frames, D within 55..65
    # pass: pausePending=true  (the request, not the stop -- see the header)
    # pass ended: "REVIEW pass ended -- held at frame <origin>, and you left
                   from <origin>"

  READ THESE AS FAILURES even though they are not red:

    `# hover: frame=nil` on a run that drove 100+ frames -- the feed's `cframe`
    stamps are not reaching `ScrubLive.classify_one`, and the hover would draw
    "f---------" against a perfectly healthy tape.
    `# pass: fired at ...` with D far from 60 -- the pass is watching a clock
    that is not the one the ring is keyed by. D is allowed to be 1 or 2 off; a
    D near 30 or near 120 is the frames/ticks confusion arriving.
    Two `# hover line:` lengths that differ -- the deck's window breathes as the
    pointer moves, which no red line here would show.

  IF IT TIMES OUT, that says nothing about either feature. The emulator has an
  intermittent spin (phobos/CLAUDE.md, "A TIMEOUT IS NOT A RESULT"); re-run.
  `lemalta status` must be EMPTY first -- a second instance stalls inside
  Dev.begin's settle and looks exactly like a hang in here.
]]

local Dev        = require 'scripts.dev.harness'
local Feed       = require 'scripts.state.phase-feed'
local Strip      = require 'scripts.ui.phase-strip'
local Margin     = require 'scripts.ui.margin'
local ScrubLive  = require 'scripts.state.scrub-live'
local ScrubClick = require 'scripts.ui.scrub-click'
local Transport  = require 'scripts.ui.transport'
local GameLoop   = require 'scripts.core.game-loop'

local run = Dev.begin{
  title = "the tape deck: frame-on-hover, and REVIEW as a bounded playback",
  log = "verify_tape_hover_playback.log",
  marker = "VERIFY_TAPE_HOVER_PLAYBACK_DONE",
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
                   and type(imgui.GetMousePos) == "function"
                   and type(imgui.Button) == "function"
Dev.check(run, have_mouse,
  "this build has imgui.GetMousePos and imgui.Button (the deck needs both)")

local have_ring = ScrubLive.ring() ~= nil
Dev.check(run, have_ring, "this build has the rewind ring bound to Lua")

if not (have_mouse and have_ring) then
  log("# stopping: without both of these every check below would be measuring "
      .. "a build that cannot do this, which is a different finding from a "
      .. "broken hover or a broken pass")
  Dev.finish(run)
  return
end

-- ---------------------------------------------------------------------
-- Drive the tape, with the REAL composition of the two imgui tenants
-- ---------------------------------------------------------------------

-- THE ORDER MATTERS AND IT IS THE ORDER THE PROGRAM USES.
-- scripts/hooks/register-start.lua:162 hands `ScrubClick.frame` to
-- `Transport.attach`, which calls it FIRST inside the single `imgui.register`
-- slot -- so the hover is written and read inside one drawn frame. Attaching
-- them the other way round, or attaching only one, would still draw a deck and
-- would still pass every offline check, with a hover line one frame stale.
ScrubClick.reset()
Transport.reset()
local attached, why = Transport.attach(ScrubClick.frame)
Dev.check(run, attached == true,
  ("Transport.attach claimed the imgui slot and carried ScrubClick with it%s")
  :format(attached and "" or (" -- " .. tostring(why))))

Strip.attach()

local FRAMES = tonumber(os.getenv("VSAV_HOLD") or "") or 130
local function step(set)
  pcall(joypad.set, set or {})
  Feed.publish()
  Margin.tick(nil)
  emu.frameadvance()
end

local toward = "Right"
for i = 1, FRAMES do
  if i % 20 < 10 then step{ [key("P2 " .. toward)] = true }
  else                step{ [key("P1 Strong Punch")] = (i % 2 == 0) or nil } end
  if i % 40 == 0 then log(("# drove %d/%d frames"):format(i, FRAMES)) end
end

log(("# frames drawn: %d (the imgui callback ran this many times)")
    :format(Transport.frames or 0))
if Transport.last_error then log("# deck error: " .. tostring(Transport.last_error)) end
if ScrubClick.last_error then log("# click error: " .. tostring(ScrubClick.last_error)) end

-- NON-VACUITY. 0 frames means the slot never fired and every number below is
-- describing a table nobody read.
Dev.check(run, (Transport.frames or 0) > 0,
  ("the deck's render callback ran (%d frames) -- 0 means the slot is not firing")
  :format(Transport.frames or 0))
Dev.check(run, (ScrubClick.frames or 0) > 0,
  ("ScrubClick ran INSIDE the deck's callback (%d frames) -- 0 means attach() "
   .. "replaced it instead of carrying it"):format(ScrubClick.frames or 0))
Dev.check(run, Transport.last_error == nil and ScrubClick.last_error == nil,
  ("no binding raised inside the render pass (deck=%s click=%s)")
  :format(tostring(Transport.last_error), tostring(ScrubClick.last_error)))

-- ---------------------------------------------------------------------
-- The hover: a real drawn pixel, through the real hit-test and classifier
-- ---------------------------------------------------------------------

local tape, region = ScrubClick.tape_geometry()
if tape then
  log(("# tape: region=%s centre_x=%.1f track=[%.1f..%.1f] origin_y=%.1f tape_y=%.1f")
      :format(tostring(region), tape.centre_x, tape.track_x,
              tape.track_x + tape.track_w, tape.origin_y, tape.tape_y))
end
Dev.check(run, type(tape) == "table",
  "margin.layout().tape carries a region -- the shell drew a tape to hover")

if type(tape) ~= "table" then
  log("# stopping: with no published tape there is nothing to hover")
  Dev.finish(run)
  return
end

-- THE CROSS-SEAM INVERSION, through the hover. `first_x1` and `first_from` are
-- captured by C++ at the AddRectFilled call site, so this compares the pixel
-- that was DRAWN against the tick the hover reports for it. A Lua-only check
-- would be two copies of one computation agreeing forever.
local y_mid = tape.origin_y + tape.tape_y + 2
local hov_first, invert_ok
if type(tape.first_x1) == "number" and type(tape.first_from) == "number" then
  hov_first = ScrubClick.hover_of(tape, tape.first_x1, y_mid, ScrubClick.classifier)
  invert_ok = hov_first ~= nil and hov_first.off == tape.first_from
  log(("# invert: first cell from=%d  x1=%.1f  hover.off=%s  (%s)")
      :format(tape.first_from, tape.first_x1,
              tostring(hov_first and hov_first.off),
              invert_ok and "agree" or "DISAGREE"))
  Dev.check(run, invert_ok,
    ("the hover inverts the pixel C++ drew back to the tick C++ drew it for "
     .. "(from=%d, hover=%s)")
    :format(tape.first_from, tostring(hov_first and hov_first.off)))
else
  log("# invert: this build's margin.layout() publishes no first_x1/first_from "
      .. "-- the cross-seam check is UNAVAILABLE, not passing")
end

-- The hover at the playhead's own pixel, which is the cell a person points at
-- most: it must carry a real frame stamp from the real feed.
local hov = ScrubClick.hover_of(tape, ScrubClick.x_of(tape, -8), y_mid,
                                ScrubClick.classifier)
log(("# hover: off=%s frame=%s state=%s behind=%s")
    :format(tostring(hov and hov.off), tostring(hov and hov.frame),
            tostring(hov and hov.state), tostring(hov and hov.behind)))
Dev.check(run, hov ~= nil and hov.off == -8,
  "a pixel eight cells back hovers cell -8")
Dev.check(run, hov ~= nil and type(hov.frame) == "number",
  ("the hovered cell carries a REAL frame stamp from the feed (%s) -- nil here "
   .. "means the tape draws fine and the readout says f---------")
  :format(tostring(hov and hov.frame)))
Dev.check(run, hov ~= nil and hov.state == "landable",
  ("at game_speed 0 every cell is the first tick of its frame, so this must be "
   .. "landable (got %s)"):format(tostring(hov and hov.state)))

-- THE DRAWN STRING, and its width. The width is the defect no red line finds:
-- a hover line that changes length resizes the deck under the pointer.
local line_on  = Transport.hover_text(hov)
local line_off = Transport.hover_text(nil)
log(("# hover line: %q  (%d chars)"):format(line_on, #line_on))
log(("# hover off-tape: %q  (%d chars)"):format(line_off, #line_off))
Dev.check(run, #line_on == #line_off,
  ("the hover line is the same width on and off the tape (%d vs %d)")
  :format(#line_on, #line_off))
Dev.check(run, line_on:find(tostring(hov and hov.frame or ""), 1, true) ~= nil,
  "the frame number the hover found is actually ON the drawn line")

-- ---------------------------------------------------------------------
-- The pass: seek back, run forward, and ask to stop at the origin
-- ---------------------------------------------------------------------

local st0 = Transport.read(Transport.sample())
log(("# ring: count=%s oldest=%s newest=%s current=%s head=%s reachable=%s")
    :format(tostring(st0.count), tostring(st0.oldest), tostring(st0.newest),
            tostring(st0.current), tostring(st0.head), tostring(st0.reachable)))
Dev.check(run, (st0.reachable or 0) >= Transport.REVIEW_FRAMES,
  ("the ring holds at least the %d frames REVIEW asks for (reachable=%s)")
  :format(Transport.REVIEW_FRAMES, tostring(st0.reachable)))

-- The press. This is exactly what `imgui.Button` dispatches to; the button
-- itself cannot be clicked from here.
local res = Transport.act("review", st0)
log(("# review: asked -%d  action=%s  origin=%s  landed=%s  armed=%s")
    :format(Transport.REVIEW_FRAMES, tostring(res.action), tostring(res.origin),
            tostring(res.landed),
            tostring(Transport.review_pass and Transport.review_pass.state)))
Dev.check(run, res.ok == true, ("REVIEW moved the machine (%s)")
  :format(tostring(res.message)))
Dev.check(run, Transport.review_pass ~= nil,
  "REVIEW armed a pass -- without one this is a rewind, not playback")
Dev.check(run, res.landed ~= nil and res.origin ~= nil and res.landed < res.origin,
  ("the seek went BACKWARDS: landed %s, origin %s")
  :format(tostring(res.landed), tostring(res.origin)))

local origin = res.origin
local fired_at, fired_after = nil, nil
for i = 1, Transport.REVIEW_FRAMES * 2 do
  step{}
  local st = Transport.read(Transport.sample())
  local act = Transport.step_pass(st)
  if act == "pause" and not fired_at then
    fired_at, fired_after = st.current, i
    break
  end
end

log(("# pass: fired at frame %s, after %s driven frames (origin %s)")
    :format(tostring(fired_at), tostring(fired_after), tostring(origin)))
Dev.check(run, fired_at ~= nil,
  "the pass asked for a hold -- nil means it never saw the playhead reach its origin")
Dev.check(run, fired_at ~= nil and fired_at >= origin,
  ("the hold was asked for at or after the origin (%s >= %s)")
  :format(tostring(fired_at), tostring(origin)))
-- The frames/ticks check: the pass is armed in FRAMES and watches a FRAME
-- counter, so the distance driven must be the distance asked for, not half or
-- double it. Two frames of slack for the frame the seek itself consumed.
Dev.check(run, fired_after ~= nil
                and math.abs(fired_after - Transport.REVIEW_FRAMES) <= 3,
  ("the pass ran the asked-for span in FRAMES: drove %s for a %d-frame review "
   .. "(a figure near %d or near %d is the ticks/frames confusion)")
  :format(tostring(fired_after), Transport.REVIEW_FRAMES,
          math.floor(Transport.REVIEW_FRAMES / 2), Transport.REVIEW_FRAMES * 2))

local pending = GameLoop.pausePending()
log(("# pass: pausePending=%s  (the REQUEST, not the stop -- this harness "
     .. "drives its own frames and never calls GameLoop.tick)"):format(tostring(pending)))
Dev.check(run, pending == true,
  "the pass asked the pause arbiter to stop the machine")

-- Consume it, so it cannot leak into anything after this, and close the pass
-- with the ONE stubbed reading in this file.
GameLoop.takePause()
local closing = Transport.read(Transport.sample())
closing.motion = Transport.MOTION.held      -- STUBBED: see the header
Transport.step_pass(closing)
log(("# pass ended: %s"):format(tostring(Transport.last_pass and Transport.last_pass.text)))
Dev.check(run, Transport.review_pass == nil,
  "the pass cleared itself once the machine was held")
Dev.check(run, Transport.last_pass ~= nil
                and Transport.last_pass.text:find("held at frame", 1, true) ~= nil,
  ("the ending names the frame it actually stopped on (%s)")
  :format(tostring(Transport.last_pass and Transport.last_pass.text)))

Dev.finish(run)
