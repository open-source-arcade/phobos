--[[
  THE HOVER READOUT, DRAWN AT THE TAPE INSTEAD OF IN THE DECK.

  The answer already existed and was drawn somewhere nobody was looking.
  `scripts/ui/scrub-click.lua` publishes `ScrubClick.hover` every frame from the
  pointer's position over the tape, and `scripts/ui/transport.lua` renders it as

      TAPE -0042t  f   123456  lands 2 ticks early
           ^^^^^^  ^^^^^^^^^^  ^^^^^^^^^^^^^^^^^^^
           where    WHICH       what a click does here
           on tape  FRAME

  -- 48 characters, always. `[MEASURED 2026-08-08]` the frame field is SPACE
  padded, not zero padded: `Transport.frame_text` is `string.format("%9d", n)`.
  transport.lua's own header draws that example as `f000123456`, and an
  assertion written from the prose instead of the format string fails. The
  instruction beats the comment here as everywhere else in this repo.

  -- into the TAPE DECK, a floating ImGui window. Every screenshot the user took
  on 2026-08-08 (`~/Documents/screencaps4claude/2026-08-08_12-03*.png`,
  `_12-04*.png`) shows that window as `> TAPE DECK`, i.e. COLLAPSED. So the
  frame a click would land on was computed correctly, formatted correctly, and
  drawn where it could not be read. The user's ask, verbatim: *"when i click a
  rewind, i should know which frame on hover that im about to rewind to."*

  This module draws the SAME STRING next to the pointer. It does not replace the
  deck's copy -- the deck is where you read it when your hand is elsewhere -- and
  it does not compute a second one:

      ScrubClick.hover  --> Transport.hover_text --> the deck's line
                                             \
                                              `--> this plate, at the pointer

  ONE FACT, ONE WRITER, TWO SURFACES. A readout that built its own sentence
  would eventually name a different frame from the deck sitting six inches away,
  which is the "surface computing its own figure" failure the phase strip's
  `advantage_text` was pulled out of the drawing to prevent.

  ---------------------------------------------------------------------------
  WHY THIS IS INK AND NOT A WINDOW, which is the whole design decision.
  ---------------------------------------------------------------------------

  The obvious build is a second small `imgui.Begin` positioned at the pointer --
  `ScrubClick.draw_notice` is exactly that, and it is the nearest precedent. It
  was rejected here for one reason that is not cosmetic:

    `imgui.Begin` is bound with NO window-flags argument (fbneo-rr
    `src/burner/lua/lua_imgui.cpp:173` calls `ImGui::Begin(name)` and nothing
    else), so from Lua there is no `NoDecoration`, no `NoCollapse`, no
    `NoInputs`, no `AlwaysAutoResize`. Every Lua-made window therefore has a
    title bar with a collapse arrow, and ImGui persists the collapsed state by
    window NAME in its own ini.

  So a hover readout built as a window can be collapsed once and is then hidden
  for ever -- which is THE DEFECT THIS MODULE EXISTS TO FIX, rebuilt one window
  over. There is no `SetTooltip` on the surface either (22 bindings; no
  `ImDrawList`, no `PushStyleColor`, no flags), so a tooltip is not reachable.

  `gui.hires*` is. It is ink appended to a draw list: it cannot be collapsed,
  moved, docked, focused or closed, and it appears and disappears with the
  pointer.

  ---------------------------------------------------------------------------
  *** THE THING THAT MAKES THIS POSSIBLE, AND IT IS NOT DOCUMENTED ANYWHERE ***
  ---------------------------------------------------------------------------

  `gui.hires*` is described everywhere as being for the PLAY AREA.
  `vid_imguioverlay.cpp:533` says so at the call site: *"Still relative to the
  GAME rect: the overlay is for things that belong on the play area, and the
  margins are for things that do not."* Read as a limit, that would rule this
  module out -- the tape is in a MARGIN.

  It is not a limit. `[SOURCE 2026-08-08]` the coordinates are relative to the
  game rect; the CLIP is the window:

    * `VidLuaOverlayImGuiFrame(dl, imgPos.x, imgPos.y, w, h)` is handed
      `##game_view`'s own draw list (`vid_imguioverlay.cpp:531`), and every
      `gui.hires*` primitive adds `s_dest.left/top` -- the GAME IMAGE's origin --
      before appending to it (`vid_luaoverlay.cpp:379, 398, 414, 654, 824`).
    * `MarginPanelsDraw(dl, originScreen.x, originScreen.y)`
      (`vid_imguioverlay.cpp:577`) draws the margins into THAT SAME `dl`.
    * `##game_view` is `Begin`'d at the dockspace central node's whole
      Pos/Size (`vid_imguioverlay.cpp:438-445`) with `WindowPadding` pushed to
      zero, and the margins are laid out INSIDE its content region.

  One draw list, one clip rect, and the margins are inside it. So a `gui.hires*`
  coordinate past the game rect's edge lands ON THE MARGIN BAND rather than
  being clipped away. That is what lets a hires plate follow the pointer onto
  the tape.

  ---------------------------------------------------------------------------
  THE COORDINATE CONVERSION, and why it needs three published numbers.
  ---------------------------------------------------------------------------

  Three spaces are in play and only two of them are ever named:

      SCREEN     `imgui.GetMousePos()`, and `margin.layout().tape.*`'s x fields
                 and `origin_y` (`lua_margin.cpp:773-778`)
      CONTENT    `margin.layout()`'s `avail`, `game` and `regions` -- its luadoc
                 says "all in the game view's content-region pixels"
      HIRES      what `gui.hires*` takes: CONTENT minus the game image's origin

  Nothing publishes the content region's own screen origin, so it is recovered
  from the one point published in BOTH spaces -- the tape's region:

      content_origin = tape.origin_x       - layout.regions[<region>].x     (x)
                     = tape.origin_y       - layout.regions[<region>].y     (y)
      hires_origin   = content_origin + layout.game.x/.y
      hires(p)       = p_screen - hires_origin

  Two subtractions of same-space quantities, from numbers the SHELL captured at
  its own draw sites. `frame_of` is that arithmetic and nothing else, and it is
  pure so `scripts/tests/scrub_readout_spec.lua` sweeps it against literals.

  READ THE ORDER, because it is what makes this same-frame rather than one
  frame stale. `FBA_LuaRenderImGui()` -- where `ScrubClick.frame` reads the
  mouse -- runs at `vid_imguioverlay.cpp:740`; `VidImGuiDrawGameCentral`, which
  runs the gui LAYERS, is called two lines later at :742. So the pointer this
  plate is drawn at is the pointer that frame's hover was computed from. A
  readout that lagged the pointer by a frame would name the wrong cell for as
  long as the hand kept moving, which is exactly when it is being read.

  THE LAYER IS `debug`, THE FRONTMOST OF THE FIVE. `lua_gui.cpp`'s
  `g_layerNames` is { background, world, hud, overlay, debug } painted in that
  order; `gui.register` is an alias for `world` (claimed by `scripts/app.lua`)
  and `gui.registerhires` for `overlay` (claimed by `PhaseStrip.attach`). `hud`
  and `debug` were both free. `debug` paints last, so the readout is never under
  anything.
]]

local ScrubClick = require 'scripts.ui.scrub-click'
local Transport  = require 'scripts.ui.transport'
local PhaseStrip = require 'scripts.ui.phase-strip'

local ScrubReadout = {}

-- Clearance between the pointer's hotspot and the plate. The arrow cursor
-- occupies roughly 12x19px DOWN-RIGHT of its hotspot, so anything less than
-- that draws under the cursor -- which is the one pixel the reader is looking
-- at. Rounded up rather than measured: being a few pixels generous costs
-- nothing and being a few pixels short hides the first character.
ScrubReadout.CURSOR_PX = 22

-- Horizontal breathing room inside the plate. `PhaseStrip.text_w` already
-- includes the rasteriser's own 4px slack, so this is padding either side of
-- the ink and not a second copy of that.
ScrubReadout.PAD_X = 5

-- Near-opaque, for the reason phase-strip.lua:789 gives its own plate: a
-- translucent plate over bright stage art reads as muddy grey in a photograph.
-- Not read from that module because its palette is a file-local, and the value
-- here is a presentation choice rather than shared data -- if they ever need to
-- agree, the fix is to export the palette, not to have this one guess.
ScrubReadout.PLATE_COL   = 0x0A0D12F0
ScrubReadout.EDGE_COL    = 0x5C8AA8FF   -- a dim rule, so the plate has an edge
ScrubReadout.TEXT_COLOUR = "white"

-- Observability, in the shape ScrubClick's counters take and for the same
-- reason: `draws` rising says the LAYER IS RUNNING, which is a different fact
-- from `last` being set, which says a plate was actually placed. A probe that
-- cannot tell those apart reads "the pointer was never on the tape" as "the
-- readout is broken".
ScrubReadout.frames     = 0    -- times the layer callback ran
ScrubReadout.draws      = 0    -- times a plate was drawn
ScrubReadout.last       = nil  -- { x, y, w, h, text } in HIRES px
ScrubReadout.last_error = nil
ScrubReadout.last_frame = nil  -- the frame_of() result, for a probe to check

local function num(v, d)
  v = tonumber(v)
  if v == nil then return d end
  return v
end

-- Pin to `lo` when the span cannot hold the value at all. That is not a
-- degenerate case to shrug at: a 48-character line at the hires font's 11px
-- advance is ~540px, and a small window's content region is narrower than
-- that. Pinning left keeps the FRAME NUMBER -- the leftmost fields, and the
-- whole reason to hover -- on screen; centring or pinning right would push it
-- off. The spec sweeps exactly this.
local function clamp(v, lo, hi)
  if hi < lo then return lo end
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

--[[
  frame_of(layout, tape, region) -> { ox, oy, left, top, right, bottom } | nil

  The screen rectangle a plate may occupy, plus the origin that turns a screen
  pixel into a `gui.hires*` one. See the header for the derivation; every input
  is a field `margin.layout()` publishes, and this does no drawing and reads no
  global, so it is swept offline.

  nil -- rather than a guess -- when any of the three publications is missing.
  A plate placed from zeros lands in the corner of the window every frame and
  looks exactly like a placement bug, which is the more expensive failure.
]]
function ScrubReadout.frame_of(layout, tape, region)
  if type(layout) ~= "table" or type(tape) ~= "table" then return nil end
  local regions = layout.regions
  if type(regions) ~= "table" then return nil end
  local r = regions[region]
  local game = layout.game
  local avail = layout.avail
  if type(r) ~= "table" or type(game) ~= "table" or type(avail) ~= "table" then
    return nil
  end

  local rx, ry = tonumber(r.x), tonumber(r.y)
  local gx, gy = tonumber(game.x), tonumber(game.y)
  local aw, ah = tonumber(avail.w), tonumber(avail.h)
  local ox0, oy0 = tonumber(tape.origin_x), tonumber(tape.origin_y)
  if not (rx and ry and gx and gy and aw and ah and ox0 and oy0) then return nil end

  -- The content region's own top-left, in screen px: the one point published
  -- in both spaces, differenced.
  local cx, cy = ox0 - rx, oy0 - ry

  return {
    ox = cx + gx, oy = cy + gy,        -- gui.hires* (0,0), in screen px
    left = cx, top = cy,               -- the visible content region, in screen px
    right = cx + aw, bottom = cy + ah,
  }
end

--[[
  plate_px(text) -> w, h

  How big the plate has to be for `text`, measured with `PhaseStrip.text_w` --
  the SAME width function the strip's own overflow checks use, and the one that
  already carries the 11px advance and the rasteriser's 4px slack MEASURED off a
  screenshot (phase-strip.lua's FONT block). A width constant typed here would
  be the copy that drifts, and the failure it produces -- text running off its
  own plate -- is only visible in a photograph.
]]
function ScrubReadout.plate_px(text)
  local w = PhaseStrip.text_w(text) + ScrubReadout.PAD_X * 2
  return w, PhaseStrip.FONT.line_h
end

--[[
  place(p) -> x, y   -- the plate's top-left, in whatever space `p` is in

  WHERE THE PLATE GOES. Pure, unit-agnostic, and specced against literals,
  because "correct in 0..1 and off the edge in pixels" is this repo's standing
  drawn-geometry defect and the only cheap way to catch it is a swept function.

  p = { px, py     the pointer
        w, h       the plate
        gap        clearance from the pointer
        left, top, right, bottom }   the box the plate must stay inside

  The rules, in the order they are applied:

    1. CENTRED ON THE POINTER'S X, so the plate points at the cell it is
       describing rather than trailing it.
    2. BELOW the pointer by `gap` -- below, not above, and that is a collision
       rule rather than taste. `ScrubClick.draw_notice` opens its window at
       `(track_x, origin_y - 56)` and `Transport.place` opens the deck at
       `(track_x, origin_y - 132)`: everything else this feature draws lives
       ABOVE the region, so anything below the pointer is clear of both.
    3. FLIPPED ABOVE the pointer when there is no room below, which is the
       bottom band on a short window.
    4. CLAMPED into the box. Pass `top` as the REGION's top rather than the
       content region's, and rule 3 can never carry the plate up into the strip
       the notice occupies -- the guarantee is arithmetic, not a hope about
       band heights.

  Every coordinate is floored: `gui.hires*` takes floats and a half-pixel plate
  makes the text edge shimmer as the pointer moves, which is invisible in a
  screenshot and obvious in the hand.
]]
function ScrubReadout.place(p)
  p = p or {}
  local w, h = num(p.w, 0), num(p.h, 0)
  local px, py = num(p.px, 0), num(p.py, 0)
  local gap = num(p.gap, 0)
  local left, top = num(p.left, 0), num(p.top, 0)
  local right, bottom = num(p.right, 0), num(p.bottom, 0)

  local x = px - math.floor(w / 2)
  local y = py + gap
  if y + h > bottom then y = py - gap - h end

  x = clamp(x, left, right - w)
  y = clamp(y, top, bottom - h)
  return math.floor(x), math.floor(y)
end

--[[
  draw([deps]) -> true when a plate was drawn

  The thin part that touches the emulator. Everything it decides is one of the
  pure functions above; this reads the three publications, converts once, and
  emits two primitives.

  DRAWN ONLY WHILE THE POINTER IS ON THE TAPE, which is the opposite of the
  deck's rule and right for the opposite reason. The deck draws the hover line
  in EVERY state because a line that came and went would move the six rows under
  it; a plate that follows the pointer has nothing under it to move, and one
  that persisted after the pointer left would be a stale claim about a cell
  nobody is pointing at.

  `deps` exists so a probe can stage a hover -- there is no binding that moves
  the mouse, and `xdotool` against the rig is not how this repo drives things --
  by handing in a pointer position and a hover table and getting the real
  placement, the real conversion and the real draw calls.
]]
function ScrubReadout.draw(deps)
  deps = deps or {}
  ScrubReadout.frames = (ScrubReadout.frames or 0) + 1

  local drew = false
  local ok, err = pcall(function()
    local click = deps.click or ScrubClick
    local hover = deps.hover or click.hover
    if type(hover) ~= "table" then return end

    local mouse = deps.mouse or click.last_mouse
    if type(mouse) ~= "table" then return end

    local layout = deps.layout
    if layout == nil then
      if type(margin) ~= "table" or type(margin.layout) ~= "function" then return end
      local okl, g = pcall(margin.layout)
      if not okl then return end
      layout = g
    end

    local tape, region = ScrubClick.tape_geometry(layout)
    if not tape then return end

    local fr = ScrubReadout.frame_of(layout, tape, region)
    if not fr then return end
    ScrubReadout.last_frame = fr

    -- THE DECK'S OWN SENTENCE. Not a shorter one built for a smaller surface:
    -- two surfaces that word the same fact differently are two facts as far as
    -- the reader is concerned.
    local text = Transport.hover_text(hover)
    local w, h = ScrubReadout.plate_px(text)

    local x, y = ScrubReadout.place{
      px = mouse.x, py = mouse.y, w = w, h = h, gap = ScrubReadout.CURSOR_PX,
      left = fr.left,
      -- The REGION's top, not the content region's -- see `place`, rule 4.
      top = num(tape.origin_y, fr.top),
      right = fr.right, bottom = fr.bottom,
    }

    -- Screen -> hires, once, here. Every number above this line is in the
    -- mouse's space and every number below it is in the draw calls' space.
    local hx, hy = x - fr.ox, y - fr.oy

    local g = deps.gui or gui
    if type(g) ~= "table" or type(g.hiresbox) ~= "function" then return end
    g.hiresbox(hx, hy, hx + w, hy + h, ScrubReadout.PLATE_COL, ScrubReadout.EDGE_COL)
    if type(g.hirestext) == "function" then
      g.hirestext(hx + ScrubReadout.PAD_X, hy, text, ScrubReadout.TEXT_COLOUR)
    end

    ScrubReadout.last = { x = hx, y = hy, w = w, h = h, text = text }
    ScrubReadout.draws = (ScrubReadout.draws or 0) + 1
    drew = true
  end)

  -- KEPT, not swallowed, for `ScrubClick.frame`'s reason: a layer that raises
  -- every frame and is silent about it looks exactly like a layer that never
  -- ran, and those need different fixes.
  if not ok then ScrubReadout.last_error = tostring(err) end
  return drew
end

--[[
  attach() -> the previous callback on the layer, or nil plus why not

  Claims the `debug` layer -- the frontmost of the five, and unclaimed: `world`
  is `scripts/app.lua`'s and `overlay` is `PhaseStrip.attach`'s. Unlike
  `imgui.register` there is no single slot to contend for, so this takes nothing
  away from either.
]]
function ScrubReadout.attach()
  if type(gui) ~= "table" or type(gui.registerlayer) ~= "function" then
    return nil, "no gui layer bridge"
  end
  if type(gui.hiresbox) ~= "function" then
    return nil, "this build has no hires drawing"
  end
  return gui.registerlayer("debug", function() ScrubReadout.draw() end)
end

-- Back to nothing. No arguments, for `ScrubClick.reset`'s reason.
function ScrubReadout.reset()
  ScrubReadout.frames, ScrubReadout.draws = 0, 0
  ScrubReadout.last, ScrubReadout.last_error, ScrubReadout.last_frame = nil, nil, nil
end

return ScrubReadout
