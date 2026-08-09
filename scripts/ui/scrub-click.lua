--[[
  THE CLICK PATH: a pixel in the margin band becomes a rewind seek, and the user
  is told what happened before and after it does.

  Everything this needs already existed and none of it was joined up.
  `scripts/state/scrub.lua` decides (`cell_at`, `plan`), `scripts/state/scrub-live.lua`
  acts (`seek`), the shell draws the ribbon that says which cells are reachable,
  and `margin.layout().tape.<region>` publishes the rectangle it drew into. Both
  `Scrub.cell_at` and `ScrubLive.seek` had ZERO callers. This file is the caller.

      mouse x  ->  Scrub.cell_at  ->  tick offset
                                      |
                                      v
                            Scrub.plan (via ScrubLive.seek)
                                      |
                    landable ---------+--------- near ---------- gone/unknown
                    rewind.seek            rewind.seeknearest        nothing moves
                    "-42 ticks"            "moved 2 ticks early"     "no longer held"

  AND THE SAME PATH WITHOUT THE PRESS -- the hover. `hover_of` is `hit` plus the
  cell's own verdict, computed every frame and published as `ScrubClick.hover`
  for scripts/ui/transport.lua to draw. The point is that "which frame is this,
  and can I click it" gets answered BEFORE the click rather than by a notice
  afterwards. It is deliberately the same hit-test and the same classification:
  a hover with its own inverse of the draw rule would be the third copy of one
  number, and a hover with its own verdict would eventually contradict the pixel
  it is sitting on.

  ---------------------------------------------------------------------------
  WHERE THE CLICK IS READ, and why it can only be here.
  ---------------------------------------------------------------------------

  `imgui.GetMousePos` / `IsMouseClicked` are gated by `imgui_require_in_render`
  (fbneo-rr src/burner/lua/lua_imgui.cpp:166) -- they raise anywhere except
  inside an `imgui.register` or `canvas.register` callback. That leaves exactly
  two places, and only one of them is the right one:

    imgui.register   runs inside FBA_LuaRenderImGui(), which
                     VidImGuiOverlayRender() calls between the MAIN window's
                     ImGui::NewFrame() and ImGui::Render()
                     (src/intf/video/win32/vid_imguioverlay.cpp:347).
                     The margin panels are drawn in that same ImGui frame, in
                     that same context. <- this one
    canvas.register  the SECOND window's context. The tape is not drawn there,
                     and its mouse coordinates are that window's. Wrong space.

  So the coordinates line up for a reason, not by luck: `margin_panels.cpp`
  captures `grid.centre_x` from the literal float it hands to `AddRectFilled`
  (margin_panels.cpp:917), and `ImGui::GetMousePos()` is in the coordinate
  space that draw list is addressed in. Same frame, same context, same origin.

  *** THE COORDINATE TRAP THAT IS NOT IN ANY DOC. ***

  `imgui.GetMousePos`'s own luadoc says it returns pixels "in the same
  coordinate space as gui.hires* draw calls". THAT IS TRUE OF THE SCALE AND
  FALSE OF THE ORIGIN. `gui.hires*` coordinates are relative to the GAME IMAGE:
  every one of vid_luaoverlay.cpp's draw functions adds `s_dest.left/top` before
  drawing (:379, :398, :414, :654, :824), and `s_dest` is set to the game
  image's on-screen rect by VidLuaOverlayImGuiFrame (:850). The mouse position
  is not offset by that. Anything hit-tested against a `gui.hires*` rectangle
  must subtract the game rect's origin first; this file never uses gui.hires
  coordinates for exactly that reason, and the tape geometry it does use is
  already in the mouse's space.

  *** THE SECOND TRAP, IN THE PUBLICATION ITSELF. ***

  `margin.layout().tape.<region>` mixes two conventions and nothing says so:

      track_x, track_w, centre_x   ABSOLUTE screen px (origin_x already added)
      tape_y                       RELATIVE to origin_y (add it yourself)

  From the draw site: `grid.track_x = trackX` where `trackX = x0 + GUTTER`, but
  `grid.tape_y = tapeY` where the drawing uses `tapeTop = y0 + tapeY`
  (margin_panels.cpp:903-918). Read `tape_y` as absolute and every click lands
  above the band, which is indistinguishable from "the click is not being read".

  ---------------------------------------------------------------------------
  EDGE **AND** LEVEL -- the two mouse readings do different jobs.
  ---------------------------------------------------------------------------

  This block used to say "edge, not level", and argued that reconstructing an
  edge from `IsMouseDown` by remembering last frame's answer would be a second
  copy of state ImGui already owns. THAT ARGUMENT STILL HOLDS and nothing here
  reconstructs anything: both readings are asked for directly, because ImGui
  publishes both and they answer different questions.

    imgui.IsMouseClicked(0)   THE EDGE -- true for one frame. OPENS a gesture.
    imgui.IsMouseDown(0)      THE LEVEL -- true while held. CONTINUES one.

  They are not interchangeable in either direction. Opening on the level means
  a press begun anywhere in the window and dragged onto the tape starts
  scrubbing, at a cell the user never aimed at. Continuing on the edge is not
  possible at all -- it is true for exactly one frame.

  The rule that consumes them is `Scrub.drag`, which is pure and lives in
  scripts/state/scrub.lua with everything else that decides anything. This file
  reads the pointer and performs what that rule asks for; a drag rule written
  here could only be checked by dragging a mouse across a running emulator,
  which is the definition of a rule that will not be checked.

  A BUILD WITHOUT `IsMouseDown` STILL CLICKS. `mouse_down` falls back to the
  edge, and a gesture whose level is only ever true on its opening frame opens
  and closes immediately -- exactly the one-seek-per-press behaviour this file
  had before. The drag is additive rather than a new requirement.

  ---------------------------------------------------------------------------
  `near` IS NEVER SILENT, AND `gone` IS NEVER NOTHING.
  ---------------------------------------------------------------------------

  `rewind.seeknearest` used bare is a trap because it always succeeds: a caller
  that just calls it can never tell the user they were moved. `Scrub.plan` works
  out how far early the landing will be BEFORE anything moves and returns it as
  `behind` plus a sentence; `notice_of` below puts that sentence on screen. A
  scrubber that lands three ticks from where you pointed in silence is worse
  than one that refuses.

  A refusal is shown for the same reason from the other end: clicking a `gone`
  cell and having nothing happen is how a working refusal and a broken click
  path look identical.

  ---------------------------------------------------------------------------
  WHERE THE SENTENCE IS DRAWN, and the three surfaces that were rejected.
  ---------------------------------------------------------------------------

  A small ImGui window in the same callback that read the click, positioned just
  above the band. Not because it is pretty -- it is not, see the [OPEN] at
  `draw_notice` -- but because every alternative costs something worse:

    a band CHIP        the band is ALREADY dropping chips at the rig's width
                       (margin-layout.lua's own [MEASURED 2026-08-07] note: the
                       bottom band asks for 129px, cannot be granted it, and
                       gets one chip line). A transient chip would be dropped,
                       so the message would appear sometimes.
    the band TITLE     costs 26px of band height that `band_height_for` did not
                       reserve -- a title that appears on a scrub would move the
                       game image mid-play, which is the exact defect the
                       permanent legend was introduced to end.
    the READOUT panel  `scripts/state/video/publish.lua` already owns
                       `vsav.publishreadout` and it is a whole-list publication.
                       Publishing from here would clobber it. One fact, one
                       writer.

  Nothing here goes in the Lua training OSD (Alt+1): that is a settings menu and
  this is neither a setting nor a menu.

  PURE WHERE IT CAN BE. `hit` and `notice_of` take plain tables and return plain
  tables, so the geometry and the wording are specced offline against literals
  (scripts/tests/scrub_click_spec.lua). `frame` is the thin part that touches
  the emulator, and even it takes its dependencies through `act`.
]]

local Scrub        = require 'scripts.state.scrub'
local ScrubLive    = require 'scripts.state.scrub-live'
local MarginLayout = require 'scripts.ui.margin-layout'

local ScrubClick = {}

-- Mirrors nothing: this IS MarginLayout's, which mirrors PhaseStrip's, which is
-- what the shell draws with. Read rather than restated so a third copy cannot
-- appear -- the whole click path is the inverse of that one number.
function ScrubClick.px_per_tick()
  return (MarginLayout.TAPE and MarginLayout.TAPE.px_per_tick) or 5
end

-- WHICH SEAT'S HISTORY IS CONSULTED, and it genuinely does not matter which.
-- Reachability is a fact about the MACHINE at a tick, so P1's and P2's cell
-- lists carry the same frame stamps over the same offsets -- phase-strip.lua
-- says so where it picks one for the published ribbon. `act` falls back to the
-- other seat only because one layout can be absent, never because they differ.
ScrubClick.player = 0

-- How long the sentence stays up, in DRAWN FRAMES (this callback runs once per
-- frame, not once per tick). ~3 seconds at 60fps: long enough to read after
-- looking away from the pointer, short enough not to sit over the band.
ScrubClick.NOTICE_FRAMES = 180

-- Observability for probes and for the console. Deliberately separate fields:
-- `frames` rising is "the callback is running", which is a different fact from
-- `last` being set, which is "a click was acted on". A probe that cannot tell
-- those apart reads a feature nobody clicked as a feature that does not work.
ScrubClick.frames     = 0
ScrubClick.clicks     = 0      -- presses seen anywhere in the window
ScrubClick.hits       = 0      -- presses that landed on the tape (gesture opens)
ScrubClick.drags      = 0      -- gestures that lasted past their opening frame
ScrubClick.steps      = 0      -- seeks made WHILE HELD, after the opening one
ScrubClick.last       = nil    -- { off, plan, at }
ScrubClick.last_error = nil
ScrubClick.notice     = nil    -- { text, kind }

-- THE GESTURE IN PROGRESS, as `Scrub.drag` returns it -- never written by hand.
-- Kept here rather than as a file-local so a probe can read `steps`, `origin`
-- and `at` without the pointer, and so `reset` can clear it: a gesture left
-- `active` across a reset would treat the next release as the end of a drag
-- nobody made.
ScrubClick.drag       = nil

-- WHAT THE POINTER IS OVER RIGHT NOW, or nil when it is not over the tape.
-- Written once per drawn frame by `frame()` and read by the tape deck, which
-- draws it -- ONE FACT, ONE WRITER. This module owns the hit-test and the
-- verdict; scripts/ui/transport.lua owns the wording and the width, and reads
-- this. A deck that hit-tested for itself would be the second inverse of one
-- draw rule, which is the drift the whole click path exists to avoid.
ScrubClick.hover      = nil    -- { off, state, frame, behind }
ScrubClick.hovers     = 0      -- frames the pointer was on the tape, for a probe

-- ---------------------------------------------------------------------
-- Geometry: which tick is under this pixel
-- ---------------------------------------------------------------------

--[[
  hit(tape, mx, my) -> off, nil   |   nil, reason

  `tape` is one region's entry from `margin.layout().tape` -- absent entirely
  when that region drew no tape, so a table here already means "a tape was
  drawn". `mx`, `my` are `imgui.GetMousePos()`.

  Returns the SIGNED TICK OFFSET from the playhead: 0 is the newest recorded
  tick, negative is the past, positive is the projection (which `Scrub.plan`
  refuses -- it has not happened). nil plus a short reason when the pointer is
  not on the tape at all, which is the ordinary case on almost every click.

  The x rule is `Scrub.cell_at`, the exact ROUNDED inverse of the draw rule.
  Truncating instead biases every click one cell toward the left, which is
  invisible at 5px per tick and wrong about half the time.

  The y rule is the band the tape occupies: `tape_y` is region-relative and
  `origin_y` is the region's top in screen px (see the header), and the height
  is `MarginLayout.tape_px()`, the same constant the band reserved. Mixed
  provenance, and said out loud: the top edge is CAPTURED from the drawing and
  the height is the RULE. A probe that compares them is checking the drawing.
]]
function ScrubClick.hit(tape, mx, my)
  if type(tape) ~= "table" then return nil, "no tape" end
  if type(mx) ~= "number" or type(my) ~= "number" then return nil, "no pointer" end

  local track_x = tape.track_x
  local track_w = tape.track_w
  local centre  = tape.centre_x
  if type(track_x) ~= "number" or type(track_w) ~= "number"
     or type(centre) ~= "number" or track_w <= 0 then
    return nil, "no track"
  end
  if mx < track_x or mx > track_x + track_w then return nil, "outside track" end

  -- ABSOLUTE = origin_y + tape_y. See the header: the x fields are already
  -- absolute and this one is not, and reading it as absolute puts the whole
  -- clickable band off the top of the window.
  local top = (tonumber(tape.origin_y) or 0) + (tonumber(tape.tape_y) or 0)
  local bottom = top + MarginLayout.tape_px()
  if my < top or my > bottom then return nil, "outside tape" end

  return Scrub.cell_at(mx, centre, ScrubClick.px_per_tick()), nil
end

--[[
  hover_of(tape, mx, my, classify) -> { off, state, frame, behind }  |  nil, why

  WHAT THE POINTER IS OVER, which is the same question `hit` answers plus the
  verdict the ribbon already draws for that cell. This is the read half of the
  click path and it runs on EVERY frame rather than on a press, so it is
  deliberately one classification of one cell and not a sweep.

  `classify` is injected -- `ScrubLive.classify_one` in the live path -- so the
  whole thing is specced against literals with no ring and no emulator. It is
  the SAME function the ribbon is drawn from (`Scrub.classify`, through
  `Scrub.classify_all`); a hover that computed its own verdict would eventually
  disagree with the pixel it is sitting on, and a readout that disagrees with
  the thing it describes is worse than no readout.

  THE FUTURE HALF IS NOT CLASSIFIED AND THAT IS NOT A GAP. `Scrub.cell_at`
  happily returns a positive offset for a pointer on the projection side, and
  `Scrub.classify` calls that `gone` -- correct, in the sense that there is no
  state to seek to, and misleading as a WORD, because nothing has aged out. The
  sign of `off` is carried through untouched so the surface can say "not yet"
  instead; `Scrub.plan` words it the same way ("that has not happened yet") from
  the same fact. No second classification is invented to do it.

  nil plus a short reason when the pointer is not on the tape, which is the
  ordinary case on almost every frame.
]]
function ScrubClick.hover_of(tape, mx, my, classify)
  local off, why = ScrubClick.hit(tape, mx, my)
  if not off then return nil, why or "no cell" end
  local c = (type(classify) == "function") and classify(off) or nil
  if type(c) ~= "table" then
    -- A build with no rewind ring, or a classifier that had nothing to say.
    -- The OFFSET is still a fact and it is still worth showing; the verdict is
    -- absent, and absent is a different answer from `gone`.
    return { off = off, state = nil, frame = nil, behind = nil }
  end
  return { off = off, state = c.state, frame = c.frame, behind = c.behind }
end

-- Where the cell a given offset occupies starts, in the same screen space --
-- the inverse of `hit`'s x rule, for a caller that wants to point at what it is
-- about to act on. Kept beside it so the two cannot drift.
function ScrubClick.x_of(tape, off)
  if type(tape) ~= "table" or type(tape.centre_x) ~= "number" then return nil end
  return Scrub.x_of(off, tape.centre_x, ScrubClick.px_per_tick())
end

--[[
  mouse_down(pressed) -> boolean

  THE BUTTON LEVEL, with the one fallback this file needs. `imgui.IsMouseDown`
  landed alongside `IsMouseClicked` and `IsMouseReleased`, but a build that
  predates it must still CLICK -- so the level degrades to the edge, and a
  gesture whose level is true only on its opening frame opens and closes at
  once. That is the pre-drag behaviour exactly, reached without a second code
  path to keep in step.

  Only callable from inside the render callback (`imgui_require_in_render`,
  lua_imgui.cpp), which is where `frame()` calls it.
]]
function ScrubClick.mouse_down(pressed)
  if type(imgui) == "table" and type(imgui.IsMouseDown) == "function" then
    return imgui.IsMouseDown(0) and true or false
  end
  return pressed and true or false
end

-- Whether this build can drag at all, for a probe and for a handoff line. The
-- answer is "does it have the level", because the edge alone is a click.
function ScrubClick.drag_supported()
  return type(imgui) == "table" and type(imgui.IsMouseDown) == "function"
end

-- The live classifier `frame()` hands to `hover_of`. A named field rather than
-- a closure inside `frame` so a probe can substitute one and drive the hover
-- with no ring at all -- the same injection `act` gets for its seek.
function ScrubClick.classifier(off)
  return ScrubLive.classify_one(ScrubClick.player, off)
end

-- The region that drew a tape, or nil. Scanned rather than hardcoded to
-- "bottom": `Margin.tick` publishes the tape into whichever region carries the
-- legend, and that is a menu setting. Returns the geometry and the region name.
function ScrubClick.tape_geometry(layout)
  local geom = layout
  if geom == nil then
    if type(margin) ~= "table" or type(margin.layout) ~= "function" then return nil end
    local ok, g = pcall(margin.layout)
    if not ok then return nil end
    geom = g
  end
  if type(geom) ~= "table" or type(geom.tape) ~= "table" then return nil end
  for _, name in ipairs({ "bottom", "top", "left", "right" }) do
    local t = geom.tape[name]
    if type(t) == "table" then return t, name end
  end
  return nil
end

-- ---------------------------------------------------------------------
-- The sentence
-- ---------------------------------------------------------------------

--[[
  notice_of(plan, off) -> { text, kind }

  WHAT THE USER IS TOLD, and the one rule it exists to keep: a seek that did not
  land where you pointed says so, and by how much.

  `Scrub.plan` returns `message = nil` for a clean landing -- correct there,
  because it did what you asked and there is nothing to explain -- so the
  confirmation line is built HERE. That is deliberate rather than a gap: `plan`
  answers "is there anything to say", this answers "what goes on screen", and
  a plan that had to carry a success string could not distinguish the two.

  `kind` is the legend's own vocabulary ("good"/"warn"/"bad"), so the colour
  decision lives with the wording rather than in the drawing.
]]
function ScrubClick.notice_of(plan, off)
  if type(plan) ~= "table" then
    return { text = "scrub: no answer from the ring", kind = "bad" }
  end
  local at = tonumber(off) or 0
  if plan.action == "seek" then
    return { text = ("scrub %+d ticks -> frame %s")
                    :format(at, tostring(plan.landed or plan.frame)),
             kind = "good" }
  end
  if plan.action == "seek_early" then
    -- `behind` is the whole point of this branch. It comes through `message`,
    -- which `Scrub.plan` already formats ("moved N ticks early -- ..."), so the
    -- number has ONE author and this cannot round it differently.
    return { text = ("scrub %+d ticks -- %s"):format(at, tostring(plan.message)),
             kind = "warn" }
  end
  return { text = ("scrub %+d ticks refused -- %s")
                  :format(at, tostring(plan.message or "no reason given")),
           kind = "bad" }
end

ScrubClick.NOTICE_COLOUR = {
  good = { 143, 227, 143 },
  warn = { 255, 200,  87 },
  bad  = { 255, 107, 107 },
}

-- ---------------------------------------------------------------------
-- Acting on one click
-- ---------------------------------------------------------------------

--[[
  act(off, [seek]) -> plan

  Performs the seek and records the sentence. `seek` is injectable so the whole
  decision is testable with no emulator: the default is `ScrubLive.seek`, which
  plans first and only moves the machine when the plan says it can.

  NOTE THE ORDER: `ScrubLive.seek` calls `Scrub.plan` itself and refuses without
  moving anything. Nothing here decides whether a seek is allowed -- if it did,
  there would be two rules and the drawn ribbon would eventually disagree with
  the click.
]]
function ScrubClick.act(off, seek)
  seek = seek or ScrubLive.seek
  local player = ScrubClick.player
  local plan = seek(player, off)
  ScrubClick.last   = { off = off, plan = plan, at = ScrubClick.frames }
  ScrubClick.notice = ScrubClick.notice_of(plan, off)
  ScrubClick.notice_until = (ScrubClick.frames or 0) + ScrubClick.NOTICE_FRAMES
  return plan
end

-- ---------------------------------------------------------------------
-- The render callback
-- ---------------------------------------------------------------------

--[[
  THE SENTENCE, drawn where the click was.

  `[OPEN]` It has a TITLE BAR and can be moved or docked, because `imgui.Begin`
  is bound with no window-flags argument (lua_imgui.cpp:173) -- there is no way
  from Lua to ask for NoDecoration / NoInputs / AlwaysAutoResize. The right fix
  is an optional flags argument on that binding, which is a shared C++ surface
  and a separate change. Until then this is a small titled window rather than a
  toast, and that is a cosmetic defect and not a functional one.
]]
function ScrubClick.draw_notice(tape)
  local n = ScrubClick.notice
  if not n then return false end
  if (ScrubClick.frames or 0) > (ScrubClick.notice_until or 0) then
    ScrubClick.notice = nil
    return false
  end
  if type(imgui) ~= "table" or type(imgui.Begin) ~= "function" then return false end

  -- Just above the band, at the track's left edge, so it sits beside the tape
  -- it is talking about rather than in the middle of the play area.
  if type(tape) == "table" and type(imgui.SetNextWindowPos) == "function"
     and type(tape.track_x) == "number" and type(tape.origin_y) == "number" then
    imgui.SetNextWindowPos(tape.track_x, tape.origin_y - 56)
  end

  local col = ScrubClick.NOTICE_COLOUR[n.kind] or ScrubClick.NOTICE_COLOUR.bad
  local open = imgui.Begin("Scrub")
  if open then
    if type(imgui.TextColored) == "function" then
      imgui.TextColored(col[1], col[2], col[3], 255, n.text)
    else
      imgui.Text(n.text)
    end
  end
  imgui.End()      -- ALWAYS, whatever Begin returned. ImGui's own contract.
  return true
end

--[[
  step(sample, [seek]) -> drag

  ONE POINTER SAMPLE, ADVANCED THROUGH THE GESTURE. `sample` is
  { pressed, down, off } exactly as `Scrub.drag` takes it; `seek` is injected so
  a probe or a spec can drive a whole gesture with no emulator and no pointer.

  Split out of `frame()` deliberately. `frame()` is unspeccable -- it needs
  `imgui`, `margin` and a rig -- so anything left inside it is a rule nobody
  will check. What is left inside it is reading three values and calling this.

  THE COUNTERS ARE THE NON-VACUITY CHECK. `steps` rising is what separates "a
  drag happened" from "a click happened and the button stayed down", and those
  are what a broken drag and a working one respectively look like from a log.
]]
function ScrubClick.step(sample, seek)
  local d = Scrub.drag(ScrubClick.drag, sample)
  local was_open = ScrubClick.drag and ScrubClick.drag.active

  if d.action == Scrub.DRAG.open then
    ScrubClick.hits = (ScrubClick.hits or 0) + 1
  elseif d.action == Scrub.DRAG.move then
    ScrubClick.steps = (ScrubClick.steps or 0) + 1
  end
  -- Counted on the frame the gesture is CONFIRMED to be one -- i.e. it outlived
  -- the frame it opened on -- rather than on the press. A press and a drag are
  -- the same event until the second frame, and a counter that could not tell
  -- them apart is the counter a vacuous probe passes.
  if d.active and was_open and (ScrubClick.drag.frames or 0) == 1 then
    ScrubClick.drags = (ScrubClick.drags or 0) + 1
  end

  ScrubClick.drag = d
  if d.seek then ScrubClick.act(d.seek, seek) end
  return d
end

--[[
  One drawn frame. Registered through `imgui.register`, so this is the only
  place `GetMousePos` / `IsMouseClicked` / `IsMouseDown` may legally be called.

  WRAPPED IN pcall, and the error is KEPT. A callback that raises every frame
  turns into a notification storm and the underlying cause scrolls away; a
  callback that raises and is swallowed looks like a callback that never ran.
  `ScrubClick.last_error` is the difference.

  IT RUNS WHILE THE MACHINE IS PAUSED, and the whole drag depends on that.
  `[SOURCE 2026-08-09]` run.cpp's paused branch is `RunFrame(1, 1, 1)` then
  `VidRedraw()` then `VidPaint(3)` (run.cpp:634-663), and `VidPaint` reaches
  `dx9Render` -> `VidImGuiOverlayRender()` -> `FBA_LuaRenderImGui()`
  (vid_directx9.cpp:1113, :1194). So this callback keeps being called at paint
  cadence after the first seek stops the machine -- which is the only reason a
  gesture can continue past its opening seek at all.

  THE PICTURE FOLLOWS FOR FREE, AND `emu.redraw()` IS NOT CALLED. The same
  paused branch calls `VidRedraw()` unconditionally every iteration, so each
  seek's state is rendered on the next paint without Lua asking. That is just as
  well: `emu.redraw()` RAISES from inside any draw callback, this one included
  (`fba_redraw`, lua_fba.cpp:504) -- it re-enters the video backend, which locks
  the surface the callback is drawing into. There is no legal place in a drag to
  call it from, and no need for one.
]]
function ScrubClick.frame()
  ScrubClick.frames = (ScrubClick.frames or 0) + 1
  local ok, err = pcall(function()
    local tape = ScrubClick.tape_geometry()
    ScrubClick.last_tape = tape
    ScrubClick.hover = nil
    if tape and type(imgui.GetMousePos) == "function"
       and type(imgui.IsMouseClicked) == "function" then
      local mx, my = imgui.GetMousePos()
      ScrubClick.last_mouse = { x = mx, y = my }
      -- THE HOVER IS READ BEFORE THE CLICK, on every frame, because it is the
      -- answer to "can I click here" and that question is asked before the
      -- press rather than after it.
      ScrubClick.hover = ScrubClick.hover_of(tape, mx, my, ScrubClick.classifier)
      if ScrubClick.hover then ScrubClick.hovers = (ScrubClick.hovers or 0) + 1 end

      local pressed = imgui.IsMouseClicked(0) and true or false
      if pressed then ScrubClick.clicks = ScrubClick.clicks + 1 end
      -- The hover already IS the hit-test plus the verdict, so the cell comes
      -- from it rather than from a second `hit` call -- the property
      -- scrub_click_spec pins, applied here too.
      ScrubClick.step{ pressed = pressed,
                       down    = ScrubClick.mouse_down(pressed),
                       off     = ScrubClick.hover and ScrubClick.hover.off }
    end
    ScrubClick.draw_notice(tape)
  end)
  if not ok then ScrubClick.last_error = tostring(err) end
  return ok
end

--[[
  attach() -> true, or nil plus why not

  Claims the single `imgui.register` slot. Returns nil on a build without the
  mouse bindings (they landed in fbneo-rr 7a4f0c9b4) rather than registering a
  callback that would raise on its first frame -- a stock build should be quiet,
  not broken.

  `IsMouseDown` is NOT required, and deliberately not gated on: without it the
  gesture degrades to one seek per press (see `mouse_down`). Gating here would
  turn a build that can still click into a build with no scrubbing at all.
  `ScrubClick.drag_supported()` is how a probe or a handoff says which it got.

  THE SLOT IS SINGULAR. `ClearLuaCallback("imgui")` means a second
  `imgui.register` anywhere REPLACES this one; the `playground_*` scripts each
  use it, and they are separate entry points that never load the training stack.
]]
function ScrubClick.attach()
  if type(imgui) ~= "table" or type(imgui.register) ~= "function" then
    return nil, "no imgui bridge"
  end
  if type(imgui.IsMouseClicked) ~= "function" or type(imgui.GetMousePos) ~= "function" then
    return nil, "this build has no mouse bindings"
  end
  imgui.register(ScrubClick.frame)
  return true
end

-- Back to nothing, for a spec or a probe that ran the counters up. Takes no
-- arguments for the reason PhaseFeed.reset takes no size: a reset that can be
-- parameterised is a reset that can leave a fixture behind.
function ScrubClick.reset()
  ScrubClick.frames, ScrubClick.clicks, ScrubClick.hits = 0, 0, 0
  ScrubClick.drags, ScrubClick.steps = 0, 0
  ScrubClick.last, ScrubClick.last_error, ScrubClick.notice = nil, nil, nil
  ScrubClick.notice_until, ScrubClick.last_tape, ScrubClick.last_mouse = nil, nil, nil
  ScrubClick.hover, ScrubClick.hovers = nil, 0
  -- A gesture left ACTIVE here would read the next frame's released button as
  -- the end of a drag nobody made, and `origin`/`at` would be a previous run's.
  ScrubClick.drag = nil
end

return ScrubClick
