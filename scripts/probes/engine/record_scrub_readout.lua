--[[
  record_scrub_readout -- the hover readout is drawn AT THE TAPE, as ink, and
  this run stages a hover so it can be photographed.

  WHAT IT IS FOR. `scripts/ui/scrub-readout.lua` draws the frame a click would
  rewind to beside the pointer, using `gui.hiresbox`/`gui.hirestext`. The deck's
  copy of that line was correct and invisible -- every screenshot the user took
  on 2026-08-08 shows the TAPE DECK window collapsed to `> TAPE DECK`.

  WHY THIS PROBE EXISTS, given scripts/tests/scrub_readout_spec.lua is green at
  22/0. That spec proves the arithmetic against literals. It cannot prove the
  ONE claim the whole module rests on, which was read out of C++ and never
  measured:

    *** THAT `gui.hires*` INK CAN REACH THE MARGIN BAND AT ALL. ***

    Every document says the Lua overlay is for the PLAY AREA -- the call site
    itself says so (`vid_imguioverlay.cpp:533`: "the overlay is for things that
    belong on the play area, and the margins are for things that do not"). If
    that were a CLIP and not just a coordinate origin, this module draws
    nothing, for ever, and every offline check stays green. The reading that
    says otherwise is: `VidLuaOverlayImGuiFrame` is handed `##game_view`'s own
    draw list (:531), `MarginPanelsDraw` draws the margins into THAT SAME list
    (:577), and `##game_view` spans the whole dockspace central node (:438-445).
    One list, one clip rect, margins inside it.

    A PHOTOGRAPH IS THE ONLY WITNESS. This probe cannot assert it -- there is no
    read-back of what landed in a draw list -- so what it does is put the plate
    on screen and hold it there long enough to capture.

  and three more the spec cannot reach:

    1. THAT THE THREE PUBLICATIONS ANSWER FROM A LAYER CALLBACK.
       `margin.layout()` is a different binding on a different clock; nothing
       guaranteed it answers during a gui layer's draw.
    2. THE CROSS-SEAM CHECK ON THE CONVERSION. The shell publishes the game rect
       TWICE, independently: `margin.layout().game.w/h` comes from
       `MarginGeometry` (margin_panels.cpp:1696) and `gui.hiresresolution()`
       comes from `s_dest`, which `VidLuaOverlayImGuiFrame` sets from the rect
       it actually drew the image at (vid_luaoverlay.cpp:850). The whole
       screen -> hires conversion rests on those being the same rectangle. Two
       C++ paths, one number; a Lua-only check here would be two copies of one
       computation agreeing forever.
    3. THAT THE PLATE LANDS ON THE TAPE'S OWN BAND rather than merely inside the
       window, which is the difference between "at the tape" and "somewhere".

  WHAT THIS RUN CANNOT CHECK, said plainly.

  * NO MOUSE IS MOVED. There is no binding that positions the pointer, and
    `xdotool` against the rig is not how this repo drives things. So the run
    STAGES one: it takes a pixel from the tape the shell actually drew, feeds it
    through the REAL `ScrubClick.hover_of` with the REAL classifier, and hands
    the result to `ScrubReadout.draw` through its `deps`. Everything from the
    hit-test down is the shipping path; only the pointer is synthetic, and the
    run says which pixel it used so a human can put the mouse there.
  * IT CANNOT SEE ITS OWN INK. Nothing reads a draw list back. `draws > 0` says
    the calls were ISSUED; the photograph says they landed.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/record_scrub_readout.lua \
      --log record_scrub_readout.log \
      --marker RECORD_SCRUB_READOUT_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it, so the log lands at
  scripts/probes/engine/record_scrub_readout.log.

  `lemalta status` MUST BE EMPTY FIRST. A second instance stalls inside
  Dev.begin's settle and looks exactly like a hang in here, and IF IT TIMES OUT
  THAT SAYS NOTHING ABOUT THE READOUT -- the emulator has an intermittent spin
  (phobos/CLAUDE.md, "A TIMEOUT IS NOT A RESULT"). Re-run.

  TO PHOTOGRAPH IT, which is the half that actually settles the claim above.
  ~180 frames at game_speed 0 is about three seconds and no `sleep` can be timed
  against it, so lengthen the run and capture while it holds:

    VSAV_HOLD=1200 lemalta test vsavj --alongside \
      --lua scripts/probes/engine/record_scrub_readout.lua \
      --log record_scrub_readout.log \
      --marker RECORD_SCRUB_READOUT_DONE --timeout 400 &
    sleep 25
    DISPLAY=:3 import -window root ~/Documents/screencaps4claude/scrub-readout.png

  `import -window root` rather than `lemalta screenshot --which canvas`: the
  canvas capture CROPS silently at some rig sizes (`[MEASURED 2026-08-06]` it
  returned 712x806 against a 1041x791 shell), and this plate lives at an EDGE,
  which is exactly what a silent crop removes.

  WHAT A CORRECT PICTURE LOOKS LIKE:

    * a dark plate with a thin blue-grey rule, sitting ON the bottom margin
      band, a little below the phase tape's coloured cells, near the horizontal
      middle of the track -- at the pixel the log's `# staged pointer:` line
      names;
    * one line of white text on it, 48 characters, of the form

          TAPE -0020t  f   123456  click lands here

      -- the offset in TICKS with a `t`, then the absolute FRAME with an `f`
      (space padded to nine, not zero padded), then what a click there would do;
    * the offset must read `-0020` (or whatever `# staged pointer:` says), and
      the frame must equal the `# staged hover:` line's `frame=`.

  WHAT A WRONG PICTURE LOOKS LIKE, so it is recognisable as one:

    * NO PLATE ANYWHERE, with the probe green -> the reading this module rests
      on is wrong and `gui.hires*` IS clipped to the game image. That is the
      finding; record it and the module needs a different surface.
    * the plate is over the GAME IMAGE, not the band -> the conversion is off by
      the game rect's origin; check the `# hires origin:` line against the
      `# tape:` line.
    * the plate is half off the right or bottom edge -> `place`'s clamp is not
      being applied, or `avail` is not the box it is being read as.
    * the text runs past the plate's own edge -> `PhaseStrip.text_w` and the
      live font have parted company; re-measure the FONT block.
    * TWO readouts stacked on top of each other -> the plate collided with
      `ScrubClick.draw_notice`'s window, which opens at `(track_x, origin_y-56)`.

  EXPECTATIONS for the probe itself:

    SUMMARY: 11 passed, 0 failed
    # tape: region=bottom centre_x=... track=[...] origin=(...)
    # staged pointer: (X, Y) screen -- aimed at offset -20
    # staged hover: off=-20 state=landable frame=F
    # game rect: layout says WxH, gui.hiresresolution says WxH   (agree)
    # hires origin: (OX, OY) screen -- the game image's top-left
    # plate: hires (x, y) WxH -> screen (sx, sy)
    # draws: N > 0                      the layer ran AND emitted

  `# draws: 0` with everything else green is the failure worth naming: it means
  the layer never fired, and every geometry line above it is describing a plate
  nobody drew.
]]

local Dev        = require 'scripts.dev.harness'
local Feed       = require 'scripts.state.phase-feed'
local Strip      = require 'scripts.ui.phase-strip'
local Margin     = require 'scripts.ui.margin'
local ScrubLive  = require 'scripts.state.scrub-live'
local ScrubClick = require 'scripts.ui.scrub-click'
local ScrubReadout = require 'scripts.ui.scrub-readout'
local Transport  = require 'scripts.ui.transport'
local MarginLayout = require 'scripts.ui.margin-layout'

local run = Dev.begin{
  title = "the hover readout, drawn at the tape as gui.hires ink",
  log = "record_scrub_readout.log", marker = "RECORD_SCRUB_READOUT_DONE",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

-- ---------------------------------------------------------------------
-- The build's own surface, before anything is measured on it
-- ---------------------------------------------------------------------

local have_layers = type(gui) == "table"
                    and type(gui.registerlayer) == "function"
                    and type(gui.hiresbox) == "function"
                    and type(gui.hirestext) == "function"
Dev.check(run, have_layers,
  "this build has gui.registerlayer and the hires primitives")

local have_ring = ScrubLive.ring() ~= nil
Dev.check(run, have_ring, "this build has the rewind ring bound to Lua")

if not (have_layers and have_ring) then
  log("# stopping: without both of these every line below would be measuring a "
      .. "build that cannot do this, which is a different finding from a "
      .. "readout that does not draw")
  Dev.finish(run)
  return
end

-- THE REAL REGISTRATION, before it is replaced. `attach()` is what
-- hooks/register-start.lua calls; a bare probe has no register-start, so it is
-- called here and its answer checked. It is then REPLACED below by a closure
-- that stages the pointer -- `attach`'s own callback reads the live mouse,
-- which on a headless rig is not over the tape, so it would draw nothing and
-- this run would prove nothing.
ScrubReadout.reset()
local attached = ScrubReadout.attach()
Dev.check(run, attached ~= false and ScrubReadout.last_error == nil,
  "ScrubReadout.attach claimed the debug gui layer")

-- The publisher half of register-start: `Strip.draw` fills `Margin.set_tape`'s
-- slot and `Margin.tick` is the only Lua caller of `margin.publishtape`. A slot
-- is not a publication, and without one there is no tape to hover.
Strip.attach()

-- ---------------------------------------------------------------------
-- Drive a tape, then stage a pointer over a cell of it
-- ---------------------------------------------------------------------

local FRAMES = tonumber(os.getenv("VSAV_HOLD") or "") or 150

-- What the staged pointer is, recomputed every frame from the layout the shell
-- last published -- the window can be resized mid-run and a pixel captured once
-- would then be pointing at nothing.
local staged = { hover = nil, mouse = nil }

-- AIMED AT A TICK, not at a pixel. `-20` is far enough back to be visibly left
-- of the playhead in a photograph and near enough that the ring certainly holds
-- it, so the verdict should read `landable` and a `gone` here is a finding.
local AIM = -20

local function stage()
  if type(margin) ~= "table" or type(margin.layout) ~= "function" then return end
  local okl, layout = pcall(margin.layout)
  if not okl or type(layout) ~= "table" then return end
  local tape, region = ScrubClick.tape_geometry(layout)
  if not tape then return end

  -- The cell's own left edge, from the SAME inverse the click path uses, then
  -- half a cell in so the pointer is inside it rather than on its boundary.
  local x = ScrubClick.x_of(tape, AIM)
  if not x then return end
  local mx = x + math.floor(ScrubClick.px_per_tick() / 2)
  local my = (tonumber(tape.origin_y) or 0) + (tonumber(tape.tape_y) or 0)
             + math.floor(MarginLayout.tape_px() / 2)

  staged.mouse = { x = mx, y = my }
  staged.layout = layout
  staged.tape, staged.region = tape, region
  staged.hover = ScrubClick.hover_of(tape, mx, my, ScrubClick.classifier)
end

-- THE STAGED LAYER. Same module, same `draw`, same conversion and same two draw
-- calls -- only `hover` and `mouse` come from `stage()` instead of from the
-- live pointer.
gui.registerlayer("debug", function()
  stage()
  ScrubReadout.draw{ hover = staged.hover, mouse = staged.mouse }
end)

local function step(set)
  pcall(joypad.set, set or {})
  Feed.publish()
  Margin.tick(nil)
  emu.frameadvance()
end

-- Movement, so the tape carries more than one colour: a tape of a single
-- standing phase and a tape that is not being written to look identical.
for i = 1, FRAMES do
  if i % 20 < 10 then step{ [key("P2 Right")] = true }
  else                step{ [key("P1 Strong Punch")] = (i % 2 == 0) or nil } end
  if i % 50 == 0 then log(("# drove %d/%d frames"):format(i, FRAMES)) end
end

-- ---------------------------------------------------------------------
-- What the run saw
-- ---------------------------------------------------------------------

if ScrubReadout.last_error then
  log("# layer error: " .. tostring(ScrubReadout.last_error))
end
Dev.check(run, ScrubReadout.last_error == nil,
  ("no binding raised inside the gui layer (%s)")
  :format(tostring(ScrubReadout.last_error)))

local tape = staged.tape
Dev.check(run, type(tape) == "table",
  "margin.layout().tape answered from inside a gui layer callback")

if type(tape) ~= "table" then
  Dev.finish(run)
  return
end

log(("# tape: region=%s centre_x=%s track=[%s..%s] origin=(%s, %s) tape_y=%s")
    :format(tostring(staged.region), tostring(tape.centre_x),
            tostring(tape.track_x),
            tostring((tonumber(tape.track_x) or 0) + (tonumber(tape.track_w) or 0)),
            tostring(tape.origin_x), tostring(tape.origin_y),
            tostring(tape.tape_y)))
log(("# staged pointer: (%s, %s) screen -- aimed at offset %d")
    :format(tostring(staged.mouse and staged.mouse.x),
            tostring(staged.mouse and staged.mouse.y), AIM))

-- NON-VACUITY, and it is the one that catches a probe pointing at nothing. A
-- nil hover passes every downstream check by saying nothing, and it is exactly
-- what a staged pixel outside the band looks like.
local hov = staged.hover
Dev.check(run, type(hov) == "table",
  "the staged pixel hit the tape -- nil here is a pointer outside the band")

if type(hov) == "table" then
  log(("# staged hover: off=%s state=%s frame=%s behind=%s")
      :format(tostring(hov.off), tostring(hov.state), tostring(hov.frame),
              tostring(hov.behind)))
  -- THE INVERSION. The pixel was built from `x_of` and read back by `hit`
  -- inside `hover_of`; they must name the same tick or the plate is describing
  -- a different cell from the one it sits over.
  Dev.check(run, hov.off == AIM,
    ("the staged pixel inverts to the tick it was built from (%s vs %d)")
    :format(tostring(hov.off), AIM))
end

-- THE CROSS-SEAM CHECK. Two independent C++ publications of one rectangle.
local layout = staged.layout
local hw, hh = nil, nil
if type(gui.hiresresolution) == "function" then
  local okr, w, h = pcall(gui.hiresresolution)
  if okr then hw, hh = w, h end
end
local gw = layout and layout.game and tonumber(layout.game.w)
local gh = layout and layout.game and tonumber(layout.game.h)
log(("# game rect: layout says %sx%s, gui.hiresresolution says %sx%s")
    :format(tostring(gw), tostring(gh), tostring(hw), tostring(hh)))
Dev.check(run, gw ~= nil and hw ~= nil
              and math.abs(gw - hw) <= 1 and math.abs(gh - hh) <= 1,
  "MarginGeometry's game rect and s_dest agree -- the conversion's premise")

local fr = ScrubReadout.frame_of(layout, tape, staged.region)
Dev.check(run, type(fr) == "table",
  "the screen -> hires frame resolved from the live publications")

if type(fr) == "table" then
  log(("# hires origin: (%s, %s) screen -- the game image's top-left")
      :format(tostring(fr.ox), tostring(fr.oy)))
  log(("# content region: (%s, %s)..(%s, %s) screen")
      :format(tostring(fr.left), tostring(fr.top),
              tostring(fr.right), tostring(fr.bottom)))
end

-- NON-VACUITY AGAIN, one layer down: the calls were issued at all.
log(("# draws: %d in %d layer frames"):format(ScrubReadout.draws or 0,
                                              ScrubReadout.frames or 0))
Dev.check(run, (ScrubReadout.draws or 0) > 0,
  ("the layer emitted a plate (%d draws) -- 0 means it never fired")
  :format(ScrubReadout.draws or 0))

local plate = ScrubReadout.last
if type(plate) == "table" and type(fr) == "table" then
  local sx, sy = plate.x + fr.ox, plate.y + fr.oy
  log(("# plate: hires (%d, %d) %dx%d -> screen (%d, %d)")
      :format(plate.x, plate.y, plate.w, plate.h, sx, sy))
  log(("# plate text: [%s]"):format(tostring(plate.text)))

  Dev.check(run, sx >= fr.left and sx + plate.w <= fr.right
                and sy >= fr.top and sy + plate.h <= fr.bottom,
    "the plate is inside the content region -- not off an edge in pixels")

  -- AT THE TAPE, not merely on screen. The band is the region's own rectangle;
  -- the plate has to be inside it, which is what "next to the pointer, at the
  -- tape" means in numbers.
  local band_top = tonumber(tape.origin_y) or 0
  Dev.check(run, sy >= band_top,
    ("the plate is at or below the tape's region top (%d vs %d) -- which is "
     .. "also what keeps it clear of ScrubClick's notice at origin_y-56")
    :format(sy, band_top))

  -- ONE SENTENCE, TWO SURFACES.
  Dev.check(run, plate.text == Transport.hover_text(hov),
    "the plate prints exactly what the deck's hover line prints")
end

-- THE CONTROL. A draw with no hover must emit nothing -- otherwise `draws > 0`
-- above is measuring a layer that draws unconditionally, which would pass every
-- check on this page while the pointer being on the tape meant nothing.
local before = ScrubReadout.draws or 0
ScrubReadout.draw{ hover = nil, mouse = staged.mouse, layout = layout,
                   click = { hover = nil, last_mouse = nil } }
Dev.check(run, (ScrubReadout.draws or 0) == before,
  "the control: with no hover nothing is drawn, so `draws` is not free")

log("# the ink itself is NOT read back -- nothing reads a draw list. See the")
log("# header's photograph command; that is what settles whether gui.hires*")
log("# reaches the margin band.")

Dev.finish(run)
