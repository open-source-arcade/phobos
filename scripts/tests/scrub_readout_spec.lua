--[[
  Spec for scripts/ui/scrub-readout.lua -- the hover readout drawn AT THE TAPE.

  WHAT IS ACTUALLY AT RISK, in order of how expensive it is to get wrong:

    1. THE COORDINATE CONVERSION. Three spaces are in play -- SCREEN (the
       mouse, and `margin.layout().tape.*`'s x fields), CONTENT
       (`margin.layout()`'s `avail`/`game`/`regions`, per its own luadoc) and
       HIRES (what `gui.hires*` takes, which is CONTENT minus the game image's
       origin). Nothing publishes the content region's screen origin, so it is
       recovered by differencing the one point published in both. Get that
       subtraction backwards and the plate is drawn at twice the offset, off the
       window entirely -- and the symptom is a readout that never appears, which
       is INDISTINGUISHABLE from the layer never having been registered.
    2. THE EDGE. A plate that follows the pointer to the right-hand edge and
       renders past it is this repo's standing drawn-geometry defect -- "correct
       in 0..1 and off the edge in pixels". The hires font is FIXED SIZE (11px
       advance, phase-strip.lua's measured FONT block), and the hover line is 48
       characters, so the plate is ~540px WIDE: on a small window it does not
       fit at all, and what it does then has to be a decision rather than an
       accident.
    3. THE COLLISION. `ScrubClick.draw_notice` opens at `(track_x, origin_y -
       56)` and `Transport.place` opens the deck at `(track_x, origin_y - 132)`.
       Both are ABOVE the tape's region. So the plate goes BELOW the pointer,
       and when it has to flip above it is clamped at the REGION's top -- which
       makes "never over the notice" arithmetic instead of a hope about band
       heights.
    4. ONE SENTENCE, TWO SURFACES. The plate must print exactly what the deck
       prints. A readout that built its own shorter line for its own smaller
       surface would eventually name a different frame from the deck six inches
       away.

  MADE TO FAIL, five ways. `[MEASURED 2026-08-08]`, this file 22 cases, suite
  1741/0 before it and 1763/0 with it; the counts below are the reds each
  injected regression produced, and every one was reverted and the control
  re-run green:

    * `frame_of` adding the region offset instead of subtracting it
      (`cx = ox0 + rx`) -> 4 reds. This is the conversion bug that draws off the
      window, and it is the reason case 1 exists.
    * `frame_of` dropping the `+ gx`/`+ gy` (hires origin = content origin)
      -> 3 reds. The plate would land one game-offset out, i.e. still ON the
      window and merely in the wrong place -- the failure a screenshot might be
      read past.
    * `clamp` returning `hi` instead of `lo` when the span cannot hold the plate
      -> 2 reds ("a plate wider than the surface pins LEFT", and the region-top
      clamp with it). That is the 540px line on a small window, and pinning
      right would push the frame number -- the leftmost fields, and the whole
      reason to hover -- off screen.
    * `place` dropping the flip (`y = py + gap` always) -> 1 red; the plate
      leaves the bottom of the window when the tape is near it.
    * `draw` passing the CONTENT region's top to `place` instead of the tape
      REGION's -> 1 red ("draw clamps at the REGION's top"). The plate would
      ride up over `ScrubClick`'s own notice, which is two readouts in one
      place -- worse than the one hidden readout this feature was written for.
      Note that this one is invisible to a spec that only exercises `place`:
      `place` takes `top` as an argument and is correct either way. That is why
      there is a `draw`-level case for it, squeezed so the clamp is the only
      thing deciding.

  Nothing here touches the emulator. `frame_of`, `plate_px` and `place` are
  pure; `draw` takes its layout, its pointer, its hover AND its `gui` table
  through `deps`, so the draw calls are counted rather than issued.

    lua scripts/tests/run.lua      # register as "scrub_readout_spec"
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok
local SR = require("scripts.ui.scrub-readout")
local Transport = require("scripts.ui.transport")
local PhaseStrip = require("scripts.ui.phase-strip")

-- A published layout in the shape lua_margin.cpp pushes it. The numbers are a
-- plausible rig -- a 1200x800 content region with a 1000x600 game image sitting
-- at (100, 40) inside it, and a bottom margin region 160px tall -- but nothing
-- depends on their being real, only on the three spaces being DIFFERENT from
-- each other. They deliberately are: no two of the offsets are equal, so a
-- conversion that used the wrong one cannot come out right by accident.
--
--   content region  screen (500, 300) .. (1700, 1100)
--   game image      content (100, 40) -> screen (600, 340)
--   bottom region   content (0, 640)  -> screen (500, 940)
local function layout(t)
  t = t or {}
  return {
    avail = { w = t.avail_w or 1200, h = t.avail_h or 800 },
    game  = { x = 100, y = 40, w = 1000, h = 600 },
    regions = {
      bottom = { x = 0, y = 640, w = 1200, h = 160, shown = true },
    },
    tape = {
      bottom = {
        origin_x = 500, origin_y = 940,   -- the region's top-left, SCREEN px
        track_x = 530, track_w = 1140, centre_x = 1100,
        tape_y = 30,                      -- RELATIVE to origin_y
      },
    },
  }
end

local function tape_of(l) return (l or layout()).tape.bottom end

-- ---------------------------------------------------------------- frame_of --

H.test("the content region's screen origin is the region's, differenced", function()
  local l = layout()
  local fr = SR.frame_of(l, tape_of(l), "bottom")
  ok(fr ~= nil, "a complete layout resolves")
  -- origin_y 940 is the region's top; the region sits at content y 640; so the
  -- content region starts at screen y 300. Same in x: 500 - 0.
  eq(fr.left, 500, "content left, in screen px")
  eq(fr.top, 300, "content top, in screen px")
  eq(fr.right, 1700, "content left + avail.w")
  eq(fr.bottom, 1100, "content top + avail.h")
end)

H.test("the hires origin is the GAME image's top-left in screen px", function()
  local l = layout()
  local fr = SR.frame_of(l, tape_of(l), "bottom")
  eq(fr.ox, 600, "content origin 500 plus game.x 100")
  eq(fr.oy, 340, "content origin 300 plus game.y 40")
end)

H.test("a screen pixel converts to the hires pixel gui.hires* wants", function()
  local l = layout()
  local fr = SR.frame_of(l, tape_of(l), "bottom")
  -- The tape's centre cell, in the mouse's space, is screen x 1100. In hires
  -- space that is 1100 - 600 = 500, i.e. halfway across a 1000px game image --
  -- which is where a centred tape's playhead should be.
  eq(1100 - fr.ox, 500, "the playhead's screen x lands mid-image in hires x")
  -- And the tape band is BELOW the game image: hires y > game height.
  ok((940 + 30) - fr.oy > l.game.h,
     "the tape's own y is past the game image, i.e. in the margin")
end)

H.test("an incomplete publication refuses rather than guessing", function()
  local l = layout()
  eq(SR.frame_of(nil, tape_of(l), "bottom"), nil, "no layout")
  eq(SR.frame_of(l, nil, "bottom"), nil, "no tape")
  eq(SR.frame_of(l, tape_of(l), "top"), nil, "a region the layout does not carry")

  local nogame = layout(); nogame.game = nil
  eq(SR.frame_of(nogame, tape_of(l), "bottom"), nil, "no game rect")

  local noavail = layout(); noavail.avail = nil
  eq(SR.frame_of(noavail, tape_of(l), "bottom"), nil, "no content size")
end)

-- ---------------------------------------------------------------- plate_px --

H.test("the plate is measured with the strip's own width function", function()
  local w, h = SR.plate_px("abcd")
  eq(w, PhaseStrip.text_w("abcd") + SR.PAD_X * 2,
     "text width plus padding either side")
  eq(h, PhaseStrip.FONT.line_h, "one line box tall")
end)

H.test("the real hover line is wider than a small window's content region", function()
  -- NOT a decoration: this is what makes the clamp cases below real rather than
  -- hypothetical. If this ever stops being true the pinning rule is dead code
  -- and should be revisited rather than left in place uncovered.
  local text = Transport.hover_text(nil)
  local w = SR.plate_px(text)
  ok(w > 400, "the fixed-size hires font makes this a ~" .. w .. "px plate")
end)

-- ------------------------------------------------------------------- place --

local function box(t)
  t = t or {}
  return {
    px = t.px or 1000, py = t.py or 980,
    w = t.w or 200, h = t.h or 26, gap = t.gap or 22,
    left = t.left or 500, top = t.top or 940,
    right = t.right or 1700, bottom = t.bottom or 1100,
  }
end

H.test("the plate is centred on the pointer and sits below it", function()
  local x, y = SR.place(box())
  eq(x, 900, "1000 minus half of 200")
  eq(y, 1002, "980 plus the 22px cursor clearance")
end)

H.test("the control: nothing is clamped in the ordinary case", function()
  -- The case that makes every clamp assertion below mean something. Without it
  -- a `place` that returned `left, top` unconditionally would pass four of them.
  local p = box()
  local x, y = SR.place(p)
  ok(x > p.left and x + p.w < p.right, "clear of both vertical edges")
  ok(y > p.top and y + p.h < p.bottom, "clear of both horizontal edges")
end)

H.test("a pointer near the right edge does not push the plate off it", function()
  local x = SR.place(box{ px = 1690 })
  eq(x, 1500, "clamped to right minus the plate's width")
  ok(x + 200 <= 1700, "and the whole plate is inside")
end)

H.test("a pointer near the left edge does not push the plate off it", function()
  local x = SR.place(box{ px = 510 })
  eq(x, 500, "clamped to the left edge")
end)

H.test("a plate wider than the surface pins LEFT, keeping the frame number", function()
  -- The 540px line on a narrow window. Pinning right would put "TAPE -0042t
  -- f000123456" off screen and leave the verdict -- the field you can infer
  -- from the ribbon's colour anyway -- as the only thing visible.
  local x = SR.place(box{ w = 1400, left = 500, right = 1700, px = 1600 })
  eq(x, 500, "the left edge, not right-minus-width")
end)

H.test("no room below flips the plate above the pointer", function()
  local _, y = SR.place(box{ py = 1080 })
  eq(y, 1032, "1080 minus the gap minus the plate height")
  ok(y + 26 <= 1100, "and it is inside the bottom edge")
end)

H.test("the flip cannot reach the strip the notice occupies", function()
  -- `top` is passed as the REGION's top (940 here); the notice window opens at
  -- origin_y - 56 = 884 and is ~50px tall, so it owns 884..934. A plate clamped
  -- at 940 can never enter that.
  local _, y = SR.place(box{ py = 945, bottom = 960, top = 940 })
  ok(y >= 940, "clamped at the region's top, not the content region's")
  ok(y + 26 <= 940 + 26 + 1, "and it is the region's top exactly")
end)

H.test("coordinates are whole pixels", function()
  local x, y = SR.place(box{ px = 1000.5, py = 980.5, w = 201 })
  eq(x, math.floor(x), "x is floored")
  eq(y, math.floor(y), "y is floored")
end)

-- -------------------------------------------------------------------- draw --

local function fake_gui()
  local g = { boxes = {}, texts = {} }
  g.hiresbox = function(x1, y1, x2, y2, fill, edge)
    g.boxes[#g.boxes + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, fill = fill, edge = edge }
  end
  g.hirestext = function(x, y, s, col)
    g.texts[#g.texts + 1] = { x = x, y = y, s = s, col = col }
  end
  return g
end

local HOVER = { off = -42, state = "near", frame = 123456, behind = 2 }

H.test("draw emits one plate and one line, in hires coordinates", function()
  SR.reset()
  local l = layout()
  local g = fake_gui()
  local drew = SR.draw{ layout = l, hover = HOVER, gui = g,
                        mouse = { x = 1000, y = 980 } }
  ok(drew, "it drew: " .. tostring(SR.last_error))
  eq(#g.boxes, 1, "one plate")
  eq(#g.texts, 1, "one line")
  -- THE INVARIANT, not the literal: the plate's centre is the pointer, in hires
  -- space. Pointer screen x 1000, hires origin x 600, so 400. Written this way
  -- because the plate's WIDTH is the hover line's, and pinning a literal x here
  -- would turn any change to `Transport.HOVER_WORD` into a red in this file
  -- about something it is not testing.
  local b = g.boxes[1]
  eq(b.x1 + (b.x2 - b.x1) / 2, 400, "the plate is centred on the pointer, in hires px")
  -- y IS a literal: it depends only on the pointer, the pinned gap and the
  -- hires origin. Screen 980 + 22 - 340.
  eq(b.y1, 662, "screen y plus the cursor clearance, minus the hires origin")
  eq(g.texts[1].x, b.x1 + SR.PAD_X, "the text is padded inside the plate")
  eq(g.texts[1].y, 662, "on the plate's own top edge")
end)

H.test("the plate prints EXACTLY what the deck prints", function()
  SR.reset()
  local g = fake_gui()
  SR.draw{ layout = layout(), hover = HOVER, gui = g, mouse = { x = 1000, y = 980 } }
  eq(g.texts[1].s, Transport.hover_text(HOVER),
     "one sentence, one author, two surfaces")
  ok(g.texts[1].s:find("123456", 1, true) ~= nil,
     "and it carries the frame a click would land on")
  -- `[MEASURED 2026-08-08]` the frame field is SPACE-padded, not zero-padded:
  -- `Transport.frame_text` is `string.format("%9d", n)`. transport.lua's own
  -- header draws the example as `f000123456`, which is what a reader would
  -- write an assertion against -- and that assertion fails. The instruction
  -- beats the prose here as everywhere else.
  ok(g.texts[1].s:find("f   123456", 1, true) ~= nil,
     "space-padded to nine, as frame_text formats it")
end)

H.test("the plate is never wider than the string it holds", function()
  SR.reset()
  local g = fake_gui()
  SR.draw{ layout = layout(), hover = HOVER, gui = g, mouse = { x = 1000, y = 980 } }
  local b = g.boxes[1]
  eq(b.x2 - b.x1, PhaseStrip.text_w(g.texts[1].s) + SR.PAD_X * 2,
     "the plate is the measured text plus its padding")
  ok(g.texts[1].x + PhaseStrip.text_w(g.texts[1].s) <= b.x2,
     "so the text ends inside the plate")
end)

H.test("draw clamps at the REGION's top, so it clears the notice's strip", function()
  -- The check that `place`'s rule-4 argument is actually WIRED. `place` takes
  -- `top` as a parameter, so a spec that hands it the region's top proves the
  -- clamp and nothing about which number `draw` passes -- and passing the
  -- content region's top instead would let the plate ride up over
  -- `ScrubClick.draw_notice`'s window at `origin_y - 56`.
  --
  -- Squeezed on purpose: a 660px content region puts the window's bottom edge
  -- at screen y 960, twenty pixels below the region's top at 940. So the plate
  -- fits neither below the pointer nor above it, and the clamp is the only
  -- thing deciding where it lands.
  SR.reset()
  local l = layout{ avail_h = 660 }
  local g = fake_gui()
  local drew = SR.draw{ layout = l, hover = HOVER, gui = g,
                        mouse = { x = 1000, y = 950 } }
  ok(drew, "it drew: " .. tostring(SR.last_error))
  -- Screen 940 (the region's top) minus the hires origin y 340.
  eq(g.boxes[1].y1, 600, "pinned at the region's top, not the content region's")
end)

H.test("no hover draws nothing at all", function()
  SR.reset()
  local g = fake_gui()
  local drew = SR.draw{ layout = layout(), hover = nil, gui = g,
                        mouse = { x = 1000, y = 980 },
                        click = { hover = nil, last_mouse = nil } }
  eq(drew, false, "the pointer is not on the tape")
  eq(#g.boxes, 0, "and nothing was emitted")
  eq(SR.draws, 0, "nor counted")
  ok(SR.frames > 0, "but the layer is recorded as having run")
end)

H.test("an unusable layout draws nothing and does not raise", function()
  SR.reset()
  local g = fake_gui()
  local broken = layout()
  broken.regions = nil
  local drew = SR.draw{ layout = broken, hover = HOVER, gui = g,
                        mouse = { x = 1000, y = 980 } }
  eq(drew, false, "it declined")
  eq(#g.boxes, 0, "silently, rather than at (0,0)")
  eq(SR.last_error, nil, "and without raising")
end)

H.test("a build with no hires drawing declines instead of raising", function()
  SR.reset()
  local drew = SR.draw{ layout = layout(), hover = HOVER, gui = {},
                        mouse = { x = 1000, y = 980 } }
  eq(drew, false, "nothing to draw with")
  eq(SR.last_error, nil, "and no error was raised past the pcall")
end)

H.test("the counters separate 'the layer ran' from 'a plate was drawn'", function()
  SR.reset()
  local g = fake_gui()
  SR.draw{ layout = layout(), hover = nil, gui = g, mouse = nil,
           click = { hover = nil, last_mouse = nil } }
  SR.draw{ layout = layout(), hover = HOVER, gui = g, mouse = { x = 1000, y = 980 } }
  eq(SR.frames, 2, "two frames")
  eq(SR.draws, 1, "one plate")
  SR.reset()
  eq(SR.frames, 0, "and reset takes both back to nothing")
  eq(SR.draws, 0)
end)
