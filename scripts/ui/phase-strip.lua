--[[
  The slim in-game strip: what the panel shows, on the game screen.

  WAS `wakeup-strip.lua`, renamed with the feed. Nothing in here was ever
  wakeup-specific -- it renders whatever segments arrive -- so the rename cost
  one line of behaviour and removed a name that claimed a scope the module does
  not have. It now draws the attacker's startup / active / recovery and the
  defender's reaction / pushback / block-stun as readily as a knockdown, and it
  needed no new code to do it, which is the argument for having split geometry
  from meaning in the first place.

  The ImGui panel lives in a second window, which is the wrong place to read
  during play -- you are looking at the game. This draws the same segments over
  the game itself, on the hires "overlay" layer so a wide strip is not clamped
  to the 384px game width.

  THE SAME SEGMENT STREAM, deliberately. It reads `vsav.publishedlanes` -- what
  the model already published for the panel -- rather than calling the model
  again. Two surfaces computing the same thing separately is how they come to
  disagree, and a disagreement between the strip and the panel would be a bug
  nobody could see was a bug.

  GEOMETRY IS PURE AND SEPARATE FROM DRAWING. `layout()` takes a published model
  and returns rectangles in 0..1; `draw()` scales them and calls gui.hires*.
  That is the only reason any of this is testable: the C++ lane rules were wrong
  four times because they could only be checked by looking at them.
]]

local WakeupCoach = require 'scripts.state.wakeup-coach'
local PhaseFeed   = require 'scripts.state.phase-feed'
-- The legend does not live on the game any more. This module still COMPUTES
-- it -- legend_rows / legend_hold / legend_held_rows are the model, and they
-- are unchanged -- but it hands the rows to the margin band instead of drawing
-- them over the play area. See "the legend" below.
local Margin      = require 'scripts.ui.margin'
-- For `advantage_for` only -- the seat-change rule. The strip still computes no
-- figure of its own; it re-reads one the model already produced.
local PhaseModel  = require 'scripts.state.phase-model'

local PhaseStrip = {}

-- WHAT TO SHOW. Filters are by LABEL, not by the panel's kind enum -- kind is
-- about colour (four bands) and several unrelated segments share one. The label
-- is the thing a person means when they say "hide the recovery".
--
-- An empty `only` means "everything"; `hide` wins over `only`.
PhaseStrip.filters = {
  only       = nil,     -- e.g. { ["roll slide"] = true }
  hide       = {},      -- e.g. { ["reversal"] = true }
  hide_empty = true,    -- drop lanes with nothing to say
}

-- How many draws `P1 FREE` stays up after the strip empties. See `free_hold`.
PhaseStrip.FREE_HOLD = 14

-- THE STRIP DISAPPEARS AT THE EXACT MOMENT IT MATTERS, so something replaces it.
--
-- `PhaseModel.role` is `attacking` only while `IS_ATTACKING` is non-zero, and
-- the settled finding is that IS_ATTACKING's run IS `block_end` -- the
-- actionable tick. So the instant you become free the role drops to `none`,
-- `lanes()` returns empty, and the whole strip vanishes. Correct by the model,
-- and useless in play: the one moment you want confirmation -- "I am free NOW"
-- -- is the moment the answer leaves the screen.
--
-- WHAT THIS DOES *NOT* DO IS HOLD THE LANES. A held projection is a stale
-- projection, and `phase-feed.lua` expires publications precisely because "a
-- frozen projection looks exactly like a live one". Dimming stale bars would
-- contradict that for a cosmetic gain. So the bars go, and a verdict takes
-- their place -- the same shape `wakeup-coach.lua`'s verdict already uses, and
-- it yields to the coach when the coach has something to say.
--
-- PURE, so the transition is checkable without a camera. `prev` is the previous
-- return value; `present` is whether a layout exists this draw.
--
--   -1  the strip is up right now
--   n>0 the strip just went away, n draws of FREE left
--   0   nothing to say
--
-- The -1 sentinel is what makes it fire on the EDGE rather than on absence: a
-- player who has simply been neutral all round has never been -1, so they never
-- get a FREE they did not earn.
function PhaseStrip.free_hold(prev, present)
  if present then return -1 end
  if prev == -1 then return PhaseStrip.FREE_HOLD end
  if prev and prev > 0 then return prev - 1 end
  return 0
end

local function visible(l, f)
  if f.hide and f.hide[l.label] then return false end
  if f.only and next(f.only) ~= nil and not f.only[l.label] then return false end
  -- NOTHING TO SAY means no length AND no claim that a length is coming. A
  -- pending lane HAS something to say -- "this is ahead of you, length unknown"
  -- -- so hiding it would be hiding the model's own hedge.
  if f.hide_empty and not l.frames and not l.pending then return false end
  return true
end

-- Rectangles in 0..1 along the strip, plus where the actionable moment falls.
--
-- `total` is the axis, and it is NOT simply the published span: span is where
-- the last segment ends and actionable is one tick later (the trailing tick
-- belongs to no lane). Using span alone puts the actionable marker exactly on
-- the right edge, or past it, which is where a marker goes to be invisible.
function PhaseStrip.layout(pub, filters)
  if not pub or not pub.lanes then return nil end
  local f = filters or PhaseStrip.filters

  local bars = {}
  for _, l in ipairs(pub.lanes) do
    if visible(l, f) then bars[#bars + 1] = l end
  end
  if #bars == 0 then return nil end

  -- ONE TICK OF HEADROOM, and it is not cosmetic.
  --
  -- The axis has to cover the actionable tick INCLUSIVELY: ticks 0..N is N+1
  -- ticks of time. Sized to N exactly, the marker lands at N/N = 1.0 -- flush
  -- with the right edge, which is where a marker goes to be invisible, and it
  -- is the single thing the player is looking for. The spec pins it because it
  -- looks right in the arithmetic and wrong on screen.
  local act = pub.actionable and pub.actionable.frames or nil
  local total = pub.span or 0
  if act and act > total then total = act end
  total = total + 1
  if total < 1 then total = 1 end

  -- A FLOOR ON `total` WAS TRIED HERE AND IS WRONG. Recorded because it is the
  -- obvious fix and it makes the complaint worse: at the tail (span 1,
  -- actionable 2, total 3) the bar is a third of the strip and the black is two
  -- thirds; flooring the axis at 12 makes the bar ONE TWELFTH and the black
  -- eleven. It converts a rescaling axis into a fixed one with a large dead
  -- right-hand side. The gap is not an axis problem -- see `tail` below.

  local out = { total = total, bars = {}, actionable = nil, skips = {} }
  for i, l in ipairs(bars) do
    local s = l.start or 0
    -- A lane with no length still occupies the axis from where it starts: it is
    -- drawn as a marker rather than a bar, so a caller can show "something
    -- begins here, we cannot say how long" instead of nothing at all.
    local e = l.frames and (s + l.frames) or s
    out.bars[i] = {
      x0      = s / total,
      x1      = e / total,
      label   = l.label,
      pending = l.pending and true or false,
      -- Anything that has not started is a prediction, not a description. The
      -- panel ghosts these; so does this, for the same reason.
      future  = s > 0,
      known   = l.frames ~= nil,
      -- THE SAME NUMBERS IN TICKS, carried alongside the 0..1 geometry.
      --
      -- The caller needs both and they answer different questions: 0..1 is
      -- where to draw, ticks are what to SAY. Recomputing ticks from x0 * total
      -- would reintroduce rounding into a figure that is exact, and a label is
      -- the one place a rounded tick count is indistinguishable from a wrong
      -- one.
      frames  = l.frames,
      start   = s,
      -- Filled in by the row packing below. A bar always has one.
      row     = 0,
    }
  end

  -- ONE ROW PER CONCURRENT SEGMENT.
  --
  -- Everything used to share a single row, which is right for a CHAIN and wrong
  -- for the shape the defender actually has: `reaction`, `pushback` and
  -- `blockstun` all start at tick 0 and run together, so on one row they drew
  -- straight over each other and the last one won. Whatever you saw was
  -- whichever lane the model happened to emit last.
  --
  -- Greedy interval packing, in the model's own lane order: a bar goes on the
  -- first row whose last bar has already ENDED by the time it starts. So a
  -- sequence (startup -> active -> recovery) still collapses onto one row and
  -- costs nothing, and only genuine overlap spends vertical space.
  --
  -- IN TICKS, NOT IN 0..1. Two segments a tick apart are distinct in the model
  -- and can round to the same pixel; packing on the rounded value would merge
  -- lanes that do not overlap, which is a wrong picture rather than a coarse
  -- one.
  local row_end = {}
  for _, b in ipairs(out.bars) do
    local s = b.start
    -- A length-less lane draws as a mark and occupies a single tick, so it can
    -- share a row with anything that ended before it.
    local e = b.known and (s + (b.frames or 0)) or (s + 1)
    local placed = false
    for r = 1, #row_end do
      if row_end[r] <= s then
        b.row = r - 1
        row_end[r] = e
        placed = true
        break
      end
    end
    if not placed then
      row_end[#row_end + 1] = e
      b.row = #row_end - 1
    end
  end
  out.rows = #row_end > 0 and #row_end or 1

  if act then out.actionable = act / total end

  -- THE BLACK BETWEEN THE LAST BAR AND THE MARKER IS REAL TIME, so draw it.
  --
  -- `span` is where the last lane ends; `actionable` is later. The lanes sum to
  -- 35 while the actionable tick is 36 -- Demitri's 5HP far ends on a 0x40
  -- loop-back, so the cursor spends a tick on the terminator that no phase
  -- duration accounts for. You are still committed for it. The model publishes
  -- both numbers and the strip simply left the space between them empty, so it
  -- rendered as a hole, and the first question anyone asked of this strip was
  -- "why is there a black space before the green line".
  --
  -- THIS IS NOT AN INVENTED LANE. It is the interval between two figures the
  -- model already published, the same way `skips` is geometry rather than a
  -- lane. The strip is not computing a duration of its own -- if it were, that
  -- would be the two-surfaces-disagreeing bug this file opens by warning about.
  --
  -- It gets its own dim hue and its own legend row, because an unexplained
  -- coloured region is only marginally better than an unexplained black one.
  if act and act > (pub.span or 0) then
    out.tail = { x0 = (pub.span or 0) / total, x1 = act / total }
  end

  -- Ticks the game will compute but never draw. Only within what was claimed:
  -- skip_span 0 means nobody looked, which is not the same as none.
  for _, off in ipairs(pub.skips or {}) do
    if off < (pub.skip_span or 0) and off <= total then
      out.skips[#out.skips + 1] = { x0 = off / total, x1 = (off + 1) / total }
    end
  end
  return out
end

-- --------------------------------------------------------------- drawing --

-- DECLARED BEFORE THE FIRST USER, which draw_one is.
--
-- These sat below draw_one, so `LINE_H` inside it resolved to a nil GLOBAL and
-- the label line threw on arithmetic. Lua gives no warning for that, the file
-- compiles, and the failure only shows up as a run that never reaches its
-- marker -- 280 seconds to learn what `luac -p` cannot tell you and an offline
-- call can, in about a second. Hence the smoke test in the spec.
-- ------------------------------------------------------------ font metrics --
--
-- THE OVERLAY FONT DOES NOT SCALE WITH THE SURFACE. Assuming it did is the
-- whole of the legend-overlap bug, and it is why the numbers below are named
-- and sourced rather than left as two 11s that happened to be equal.
--
-- `gui.hirestext` rasterises through GDI at a FIXED pixel height and blits the
-- resulting texture 1:1 into the window: see fbneo-rr
-- `src/intf/video/win32/vid_luaoverlay.cpp`, `RasterizeTextToTexture` (w =
-- extent + 4, h = tmHeight + 2) and `VidLuaOverlayDrawText` (the quad is
-- `x1 + tw, y1 + th` -- there is no scale factor anywhere in that path). So a
-- line of text is the SAME number of pixels tall on a 131px surface and on a
-- 1136px one, while every other number in this file is proportional to H.
--
-- MEASURED off ~/Documents/screencaps4claude/2026-08-06_08-45.png, a 1297x899
-- window whose game viewport -- and therefore `gui.hiresresolution()` -- is
-- 1136x662:
--
--     convert <shot> -crop 400x60+70+20 +repage -threshold 60% txt:- \
--       | grep white | awk -F'[,:]' '{print $1}' | sort -n | uniq -c
--
--   * "Controlling: P1" starts a glyph every 11 columns (12, 23, 34, 45, 56,
--     67, ...) -- so CHAR_W = 11 was already RIGHT;
--   * its ink spans rows 28..49 -- 22px from cap top to the 'g' descender --
--     inside a ~26px line box (tmHeight 24, plus the rasteriser's 2px slack).
--
-- 11 against 26 is the defect: six legend rows stepped 11px apart, each
-- carrying 22px of ink, drew straight through one another.
--
-- ONE FACE, PROCESS-WIDE. `gui.font` and `gui.hiresfont` are the same setting
-- (lua_gui.cpp: "one shared setting - one pipeline") and NOTHING in this stack
-- calls either -- `grep -rn 'gui\.font\|hiresfont' --include='*.lua' .` finds
-- only the test fake. `scripts/ui/menu/render.lua` draws through `gui.text`,
-- which scales COORDINATES only and then calls the identical
-- `VidLuaOverlayDrawText`. So the strip is ALREADY drawing in the training
-- menu's font, at the training menu's size: the bundled default "jp"
-- (PixelMplus12, GDI height 24). There is no face to carry over.
PhaseStrip.FONT = {
  char_w = 11,   -- glyph advance, measured
  line_h = 26,   -- the height the texture actually occupies
  ink_h  = 22,   -- cap top to descender, for centring a swatch against text
  -- Where that ink band starts inside the line box. A 24px cell carrying 22px
  -- of ink leaves two, and GDI puts the leading at the top. Approximate on
  -- purpose -- it only ever decides where a 12px swatch sits against the
  -- letters, and being a pixel out there is invisible.
  ink_top = 2,
  pad_w  = 4,    -- the rasteriser's own horizontal slack, part of the width
}

local CHAR_W = PhaseStrip.FONT.char_w
local TEXT_H = PhaseStrip.FONT.line_h
-- Clearance between a text line and whatever is under it. Small, because
-- TEXT_H already contains the font's own leading.
local TEXT_GAP = 3

-- HOW WIDE A STRING REALLY IS, including the 4px the rasteriser adds. Pure, and
-- the single answer every width check in this file uses -- the advantage line
-- has overflowed twice by measuring the same thing two ways.
function PhaseStrip.text_w(s)
  if type(s) ~= "string" then return 0 end
  return #s * CHAR_W + PhaseStrip.FONT.pad_w
end


-- COLOUR BY LABEL, NOT BY THE PANEL'S KIND ENUM.
--
-- The same argument the filters at the top of this file make: `kind` has four
-- bands and several unrelated segments share one, so it cannot tell `active`
-- from `airborne`. The label is what a person means, it round-trips through
-- the publication unchanged, and it needs no enum plumbing.
--
-- ONE SOLID HUE PER PHASE. Everything used to be the same amber, separated only
-- by opacity, and a photograph showed the result: a single flat band in which
-- "my hitbox is out RIGHT NOW" and "24 ticks of recovery" looked the same.
-- Opacity is a bad carrier for identity -- it competes with the stage art
-- underneath, which changes every match.
--
-- Grouped so the three roles read differently at a glance:
--   attacker   cool before the hit, hot during it, violet while committed
--   defender   reds and teals
--   downed     blues and greens
local COL = {
  -- The segments sit ON this, so it is near-opaque. A translucent bar over a
  -- translucent track over bright stage art was the muddy grey a photograph
  -- showed before this.
  track   = 0x0A0D12E0,

  -- attacker
  startup  = 0x3C7FD0FF,   -- committed, nothing out yet
  active   = 0xFF3B1FFF,   -- the box is out. The one segment that must never
                           -- be confusable with anything else.
  recovery = 0xA855D8FF,   -- still committed, nothing out

  -- defender
  hurt      = 0xE04A5FFF,
  pushback  = 0x1FB9A0FF,
  blockstun = 0x5C8AA8FF,
  gap       = 0x8A8F98FF,  -- length UNKNOWN -- deliberately the dullest thing
                           -- on the strip, because it is the least certain

  -- downed (the wakeup model's own labels)
  airborne = 0x2FB4D8FF,
  downtime = 0x3F6FD8FF,
  slide    = 0x2FC15EFF,
  getup    = 0x25BE8AFF,
  reversal = 0xE855A8FF,

  fallback = 0x9AA0ADFF,   -- a label this table has not met

  -- The interval between the last lane ending and the actionable tick. Dim and
  -- desaturated on purpose: it IS committed time, but it is the model's own
  -- accounting remainder rather than a phase anyone named, and it should not
  -- compete with the phases around it.
  tail    = 0x5A4E6EFF,

  pending = 0x9AA0ADD0,
  act     = 0x64E68CFF,

  -- BEHIND TEXT, and behind the legend. White glyphs land on whatever the
  -- stage happens to be doing, which changes every match -- the same argument
  -- `track` already makes for the bars. This is a box, not a shadow or a
  -- double-draw: the contrast is a fill you can point at rather than a trick
  -- that has to be photographed to be believed.
  --
  -- `gui.hirestext` has no outline argument (gui.text's 1px halo is four extra
  -- draw calls in gui_text(), not a font feature), so a plate is the only
  -- contrast this call can be given.
  plate   = 0x0A0D12C8,
  -- RED, and DELIBERATELY A DARK ONE. Was a dark olive (0x785A1E70), which read
  -- as dirt on the bar rather than as information.
  --
  -- The constraint this has to respect: `active` (0xFF3B1FFF) is the one hue on
  -- this strip that must never be confusable with anything else -- it is "my
  -- hitbox is out RIGHT NOW". That is a BRIGHT, orange-leaning red at full
  -- alpha. So this is a deep, unlit red instead: same family, obviously not the
  -- same thing, and it never appears as a bar in its own right -- it is always
  -- an overlay across the full block height, which is a shape `active` never
  -- has.
  --
  -- ALPHA STAYS AT 0x70 so the phase underneath still shows through. These
  -- ticks are not a phase; they are a property OF the ticks a phase occupies,
  -- and painting over the phase would say the wrong thing.
  skip    = 0xC8141470,
  text    = 0xFFFFFFFF,
}

-- PREFIX MATCHES, longest first, because the model's labels are phrases:
-- `active 3/7` for a multi-hit window, `roll slide` and `roll recovery` for the
-- downed machine. Matching on the whole string would drop every one of them to
-- the fallback, and a multi-hit move's numbered windows would come out grey --
-- less visible for being better described, which is the wrong way round.
local LABEL_COL = {
  { "active",        "active"    },
  { "startup",       "startup"   },
  { "roll slide",    "slide"     },
  { "roll recovery", "recovery"  },
  { "recovery",      "recovery"  },
  { "reaction",      "hurt"      },
  { "pushback",      "pushback"  },
  { "blockstun",     "blockstun" },
  { "then a gap",    "gap"       },
  { "airborne",      "airborne"  },
  { "down",          "downtime"  },
  { "getup",         "getup"     },
  { "get-up",        "getup"     },
  { "reversal",      "reversal"  },
}

-- MARKING PREDICTED SEGMENTS IS A DEVELOPMENT FEATURE, AND IT IS OFF.
--
-- Every segment at `start > 0` has not happened yet, and this module used to
-- fade those. That is the right instinct for someone auditing the model and the
-- wrong information for someone playing: a player cares whether the number is
-- RIGHT, not whether it was derived before or after the fact. Fading half the
-- strip to say "this part is a projection" spends contrast on a distinction
-- they cannot act on.
--
-- It is kept because it is genuinely useful while checking the model by eye --
-- a faded segment that turns out wrong is a different bug from a solid one --
-- and it costs one flag.
--
-- HOW ACCURATE THE PREDICTIONS ARE, and what can still make them wrong, is
-- documented in docs/attack-phases-decoded.md ("What must be predicted").
-- Short version: a phase ahead in the SAME animation block is ROM arithmetic
-- and was measured exact on every tick of 358 attacking ticks across ten
-- characters. What is not covered is interruption -- a cancel, a hit landing,
-- or a move that chains into a second block -- and the model already withholds
-- rather than guessing wherever the branch is genuinely unknown.
PhaseStrip.mark_predicted = false

local PREDICTED_ALPHA = 0xC8

-- The COLOUR KEY a model label maps to -- "reaction" -> "hurt", "active 3/7" ->
-- "active". Same prefix table the colours come from, so a hue and its legend
-- entry cannot drift apart: there is one mapping, read two ways.
local function key_for(label)
  if type(label) == "string" then
    for _, row in ipairs(LABEL_COL) do
      if label:sub(1, #row[1]) == row[1] then return row[2] end
    end
  end
  return "fallback"
end

local function solid_for(label)
  return COL[key_for(label)] or COL.fallback
end

-- Returns {running, predicted} for a label. With the dev flag off these are the
-- SAME colour, which is the point: the phase's identity is the hue, and whether
-- it has started yet is already legible from where it sits on the axis.
--
-- Predicted is the same hue with the low byte replaced -- computed rather than
-- tabled, so a colour cannot be changed in one form and forgotten in the other.
local function colours_for(label)
  local c = solid_for(label)
  if not PhaseStrip.mark_predicted then return c, c end
  return c, (c - (c % 256)) + PREDICTED_ALPHA
end

PhaseStrip.colours_for = colours_for

local function box(x1, y1, x2, y2, fill)
  if x2 < x1 + 1 then x2 = x1 + 1 end
  pcall(gui.hiresbox, x1, y1, x2, y2, fill, fill)
end

-- A line of text with a dark plate under it. `y` is the TOP of the line box,
-- the same convention gui.hirestext uses, so a caller can reserve TEXT_H and
-- know exactly what it got. Declines rather than drawing off the top edge.
local function plate_text(x, y, s, colour)
  if not s or y < 0 then return false end
  box(x - 2, y, x + PhaseStrip.text_w(s), y + TEXT_H, COL.plate)
  pcall(gui.hirestext, x, y, s, colour or "white")
  return true
end

-- HOW TALL ONE PLAYER'S BLOCK IS, given how many rows it needs.
--
-- PURE, so the vertical budget is checkable without a screenshot. The surface
-- is whatever the window is -- 131x76 and 380x222 on the headless rig, 1136x662
-- in the training window this was last photographed in -- and two players'
-- blocks plus their labels have to fit above the game's own HUD. A per-row
-- height that is fine at 222 puts the second player off the bottom at 76.
--
-- THE CAP IS PROPORTIONAL NOW, and it used to be the flat `BAR_H = 9`. Nine
-- pixels is a readable bar on the 222px-tall surface it was photographed on and
-- a hairline on a 662px one -- which is the "P1 35 and its colour bar are a few
-- pixels tall" half of the screenshot this was fixed from. The floor stays
-- absolute, because below ~4px a phase has a colour but no shape.
local ROW_GAP = 1
function PhaseStrip.row_height(H, rows)
  rows = (rows and rows > 0) and rows or 1
  -- The whole strip area gets about a fifth of the surface, shared by two
  -- players and their label lines.
  local budget = math.floor((H or 0) * 0.09)
  local rh = math.floor(budget / rows) - ROW_GAP
  local cap = math.floor((H or 0) * 0.032)
  if cap < 6 then cap = 6 end
  if rh > cap then rh = cap end
  if rh < 2 then rh = 2 end          -- below this it is not a bar, it is a line
  return rh
end

function PhaseStrip.block_height(H, rows)
  rows = (rows and rows > 0) and rows or 1
  return rows * (PhaseStrip.row_height(H, rows) + ROW_GAP)
end

-- A TICK IS A FIXED NUMBER OF PIXELS. Configurable.
--
-- The axis is normalised 0..1, so scaling it to the full available width made a
-- tick's PIXEL width a function of how long the projection happened to be: the
-- same 3-tick active window was fat at the end of a move and thin at the start,
-- and the whole strip visibly breathed as `total` shrank. Two segments of equal
-- duration looked different, which is the one thing a timeline must not do.
--
-- Fixed pixels-per-tick moves the variation to where it belongs -- the strip
-- gets LONGER for a longer projection and shorter as it runs down, and a tick
-- is always the same size. That also makes the bar a real countdown: it drains
-- rightward at a constant rate.
PhaseStrip.TICK_PX = 6

-- SIX PIXELS IS NOT THE SAME STRIP ON EVERY WINDOW, though, and the constant
-- above quietly assumed it was. On the 380px surface it was chosen against, a
-- 56-tick knockdown at 6px wants 336 of the 336 available -- the whole width.
-- On the 1136px window this was last photographed in it wants 336 of 1000, so
-- the strip occupied a fifth of the screen and the same phases were a third the
-- size for no reason a player could see.
--
-- The invariant that matters is "a tick is the same width as every other tick
-- IN THIS FRAME", not "6 forever". So the size is derived from the surface, on
-- one rule: about 90 ticks across the drawable width. The longest thing the
-- model publishes is a knockdown in the fifties plus headroom, so a full
-- projection fits without truncation on any surface that can show one at all.
--
-- PURE, and clamped both ways: 2px is the point below which adjacent ticks
-- stop being distinguishable, 14 the point past which a short move sprawls.
function PhaseStrip.tick_px(W)
  local px = math.floor((W or 0) / 90)
  if px < 2 then px = 2 end
  if px > 14 then px = 14 end
  return px
end

-- Set false to pin the tick at PhaseStrip.TICK_PX instead -- for a probe that
-- wants the same pixel geometry on two differently sized windows.
PhaseStrip.tick_px_auto = true

-- How wide the strip WANTS to be, and how many of its ticks actually fit.
--
-- PURE, because the truncation matters: at TICK_PX 6 a 56-tick knockdown wants
-- 336px, which is most of a 380px surface and more than all of a 131px one. A
-- strip that silently compressed to fit would be back to a variable tick; one
-- that silently cut would look complete. So the caller gets both numbers and
-- reports the difference.
function PhaseStrip.axis_px(total, avail, tick_px)
  tick_px = tick_px or PhaseStrip.TICK_PX
  if tick_px < 1 then tick_px = 1 end
  total = total or 0
  local want    = total * tick_px
  local visible = math.floor((avail or 0) / tick_px)
  if visible > total then visible = total end
  if visible < 0 then visible = 0 end
  return want, visible
end

-- One player's strip at (x, y), with `h` the height of ONE ROW.
--
-- `w` is the SCALING width -- what the whole axis would occupy at the current
-- tick size -- and `clip_w` is how much room there actually is. They differ
-- when the projection is longer than the surface, and keeping them separate is
-- what makes the far end get CUT rather than squeezed.
--
-- `label_y` is the TOP of the label's line box. The caller owns it because the
-- caller owns the whole vertical stack (`PhaseStrip.stack`); computing it here
-- from `y` was how a 26px-tall line came to be placed 13px above the bar and
-- drawn straight through it.
function PhaseStrip.draw_one(g, x, y, w, h, label, clip_w, label_y)
  if not g then return end
  local rows = g.rows or 1
  local blockh = rows * (h + ROW_GAP)
  clip_w = clip_w or w
  local edge = x + math.min(w, clip_w)
  -- Clamp to the visible edge rather than the scaled one, so a bar running past
  -- the surface stops at it instead of being drawn off-screen.
  local function cbox(x1, y1, x2, y2, fill)
    if x1 >= edge then return end
    if x2 > edge then x2 = edge end
    box(x1, y1, x2, y2, fill)
  end
  box(x, y, edge, y + blockh, COL.track)

  for _, b in ipairs(g.bars) do
    local bx0 = x + w * b.x0
    local bx1 = x + w * b.x1
    local ry  = y + (b.row or 0) * (h + ROW_GAP)
    if not b.known then
      -- No length: a tick mark where it begins, never a bar of invented width.
      cbox(bx0, ry, bx0 + 2, ry + h, COL.pending)
    else
      local solid, predicted = colours_for(b.label)
      cbox(bx0, ry, bx1, ry + h, b.future and predicted or solid)
    end
  end

  -- BEFORE the skips and after the bars: it is committed time like a lane, so
  -- frameskip shading belongs on top of it exactly as it does on a phase.
  if g.tail then
    cbox(x + w * g.tail.x0, y, x + w * g.tail.x1, y + blockh, COL.tail)
  end

  -- Skips span every row: a tick the game never draws is not drawn for one
  -- phase and shown for another.
  for _, s in ipairs(g.skips) do
    cbox(x + w * s.x0, y, x + w * s.x1, y + blockh, COL.skip)
  end

  -- The marker is DROPPED rather than clamped when it falls past the visible
  -- edge. Clamping would park "you are free HERE" on the right-hand edge at a
  -- tick that is not the actionable one -- a confident wrong answer, where an
  -- absent marker is merely an incomplete one.
  if g.actionable then
    local ax = x + w * g.actionable
    if ax <= edge then
      pcall(gui.hiresline, ax, y - 2, ax, y + blockh + 2, "green", 2)
    end
  end

  -- ABOVE the bar with a full line of clearance. At `y - 11 - 2` the glyphs
  -- landed ON the bar -- the line box is 26px, not 11 -- which is the "P1 35
  -- sits in its own colour bar" half of the 2026-08-06 screenshot.
  if label then
    plate_text(x, label_y or (y - TEXT_H - TEXT_GAP), label, "white")
  end
end

-- Read the published stream for both players and draw. Safe to call every
-- frame; draws nothing when nothing is published, which is what a neutral
-- player should look like.
-- THE OVERLAY SURFACE VARIES BY AN ORDER OF MAGNITUDE, and BOTH ends of that
-- range have cost a bug in this file.
--
-- On the headless rig `gui.hiresresolution()` returns 131 x 76, and the hires
-- font is 11px per character there, so "P1  free in 23" wanted ~153px on a
-- 131px surface -- it overflowed by 32 and nothing in the numeric checks could
-- see it, because the geometry was all in 0..1 and perfectly correct. It took
-- a photograph.
--
-- The correction, made 2026-08-06 from a second photograph: the surface is the
-- game VIEWPORT in window pixels (vid_luaoverlay.cpp `VidLuaOverlayGetResolution`
-- returns `s_dest`), so a real training window reports 1136 x 662, not 131 x 76.
-- Every comment in this file that reasoned from "the overlay surface is 131px
-- wide and 76 tall, one row is 11px" was half right: the WIDTH varies, and the
-- 11px was never a row height at all -- it is the character advance. See the
-- font-metrics block above.
--
-- So the label is short, the clearance is real, and both are checked against
-- the surface actually reported rather than a default.
local function fits(text, w)
  return PhaseStrip.text_w(text) <= w
end

-- ------------------------------------------------------------- the stack --
--
-- WHERE EVERY LINE AND BLOCK GOES, in one pure function.
--
-- This did not exist, and the pieces disagreed. The strip's own label was
-- placed at `y - LINE_H - 2` inside draw_one; the FREE line and the coach
-- verdict were placed at `baseline - block_height(H, 1) * (2 - player)`, which
-- is a DIFFERENT y from the block they replace as soon as either player needs
-- more than one row; and the legend's ceiling was `tops[0] - (LINE_H + 2) * 2`,
-- a third arithmetic for the same two lines. Three formulas for one column is
-- how a 26px line came to be given 13px of space.
--
-- Bottom-up, because the baseline is the fixed thing -- it clears the game's
-- own life and meter bars:
--
--     adv line          TEXT_H
--     P1 label          TEXT_H
--     P1 block          rows * (row_h + ROW_GAP)
--     P2 label          TEXT_H
--     P2 block          rows * (row_h + ROW_GAP)
--     ------------------ baseline
--
-- A player with nothing published still gets a single-row block, so the stack
-- does not jump every time an exchange ends -- and so FREE and the coach's
-- verdict land exactly where the strip they replace was.
--
-- `rows` is { [0] = n or nil, [1] = n or nil }. Returns absolute y for every
-- element plus `legend_bottom`, the line the legend must stay above, and
-- `overflow`, true when the whole column does not fit on the surface at all
-- (the 131x76 rig: three 26px text lines is more than a third of 76px, and
-- pretending otherwise is what draws off the top edge).
function PhaseStrip.stack(H, rows)
  H = H or 0
  local baseline = H - math.floor(H * 0.14)
  local out = { H = H, baseline = baseline, text_h = TEXT_H, blocks = {} }

  for p = 0, 1 do
    local n = (rows and rows[p]) or 1
    if n < 1 then n = 1 end
    out.blocks[p] = { rows = n,
                      row_h = PhaseStrip.row_height(H, n),
                      h     = PhaseStrip.block_height(H, n),
                      live  = (rows and rows[p]) ~= nil }
  end

  local b1 = out.blocks[1]
  b1.y       = baseline - b1.h
  b1.label_y = b1.y - TEXT_H - TEXT_GAP

  local b0 = out.blocks[0]
  b0.y       = b1.label_y - TEXT_GAP - b0.h
  b0.label_y = b0.y - TEXT_H - TEXT_GAP

  out.adv_y         = b0.label_y - TEXT_H - TEXT_GAP
  out.legend_bottom = out.adv_y - TEXT_GAP
  out.top           = out.adv_y
  out.overflow      = out.top < 0
  return out
end

-- Per-player FREE countdown state. Module-level because `draw` is called once
-- per rendered frame with no memory of its own, and the transition this tracks
-- is an EDGE -- "the strip was up last frame and is not now" -- which cannot be
-- read from the current frame alone.
local FREE = { [0] = 0, [1] = 0 }

-- Legend rows still being held, key -> draws remaining. Module-level for the
-- same reason FREE is: `draw` has no memory of its own and this is about what
-- was on screen BEFORE now.
local LEGEND_HELD = {}

-- WHAT TO SAY, from facts that are exact.
--
-- PURE, and separate from drawing, for the same reason `layout` is: this is
-- where a wrong number would be believed, and the only way to check a string
-- built inside a gui call is to photograph it.
--
-- The free-at figure is unavailable for an attacker -- `phase-feed.lua` passes
-- only EXACT figures into `actionable` and whether the block's end IS the
-- actionable tick is still [OPEN]. That left the label reading just "P1" while
-- the most useful number on screen went unsaid, because it was attached to the
-- wrong question.
--
-- The ACTIVE WINDOW is exact, it is what an attacker is actually asking about,
-- and the strip already has it:
--
--    P1 hit 3   the box is out NOW, three ticks of it left
--    P1 in 5    it opens in five
--    P1 46      an exact free-at claim (a knockdown) -- unchanged
--    P1         nothing exact to say
--
-- Free-at wins when it exists: on a knockdown it IS the question, and two
-- numbers in eleven characters is one too many.
function PhaseStrip.label_for(pub, g, player)
  local txt = (player == 0 and "P1" or "P2")
  if not pub then return txt end

  if pub.actionable and pub.actionable.frames then
    return ("%s %d"):format(txt, pub.actionable.frames)
  end

  -- Nearest active window, which is the first one in lane order: `layout`
  -- preserves the model's ordering and the model emits windows in time order.
  for _, b in ipairs((g and g.bars) or {}) do
    if b.known and b.frames and b.label and b.label:sub(1, 6) == "active" then
      if b.start == 0 then return ("%s hit %d"):format(txt, b.frames) end
      return ("%s in %d"):format(txt, b.start)
    end
  end
  return txt
end

-- FRAME ADVANTAGE, as a line: whose it is, how much, and whether it is exact.
--
-- PURE, for the reason `label_for` is: this is a number a player would act on,
-- and a string built inside a gui call can only be checked with a camera.
--
--    ADV P1+2      P1 recovers two ticks first, and both terms are exact
--    ADV P2~-5     P2 is five ticks punishable, from at least one estimate
--
-- NO SPACE BEFORE THE SIGN, and that is a measurement, not a style choice. With
-- one, `ADV P2 ~-99` is 11 characters -- 121px against the 117px of usable
-- width on the 131px surface the headless rig reports. It overflowed, the spec
-- caught it, and closing the space brings the widest two-digit form to 110px.
-- Past two digits the draw path declines to draw rather than truncating; a
-- half-drawn "+1" reads as "+1" when the figure was "+12".
--
-- THE TILDE IS NOT DECORATION. `PhaseModel.advantage` marks the difference
-- exact only when BOTH sides are, and the defender's figure is `freeze + curve`
-- and NOT exact while hit-freeze counts. Dropping the mark would turn an
-- estimate into a claim, which is the specific thing `moves-panel.lua` refused
-- to do for years by calling its number "stun difference" instead.
--
-- Returns nil when there is nothing honest to say -- no exchange, a trade, or a
-- missing term -- and nil means draw nothing, never "0".
function PhaseStrip.advantage_text(adv)
  if not (adv and adv.frames and adv.attacker) then return nil end
  return ("ADV P%d%s%+d"):format(adv.attacker, adv.exact and "" or "~",
                                 adv.frames)
end

-- THE PERSISTING FIELD, read from one player's seat.
--
-- Two problems with the line above, as a thing to actually play with. It is
-- oriented to whoever ATTACKED, so its sign flips depending on who swung and it
-- cannot be glanced at. And it is gone the instant the exchange ends -- which
-- is precisely when you have the attention to read it.
--
-- This is the fix for both: always P1's seat (or whoever `player` names), and
-- it falls back to the last interaction rather than blanking.
--
--   ADV P1+5      live, and P1 is five ticks ahead
--   ADV P1~-5     live, five behind, one term estimated
--   WAS P1-5      nothing live -- this is what the previous exchange came to
--
-- WIDTH IS WHY IT IS `WAS` AND NOT `LAST`, and why there is no space before the
-- sign. Both were written the readable way first and both overflowed: `LAST P1
-- +99` is 11 characters = 121px against 117px of usable width, and closing the
-- space still leaves `LAST P1~+99` at 11. `WAS` brings the worst case to 10.
--
-- This is the SECOND time this exact overflow has been introduced in this file
-- -- `advantage_text` carries the same note two hundred lines up. The width
-- spec caught it both times, which is the argument for sweeping every form
-- rather than checking one string.
--
-- THE PREFIX IS THE WHOLE POINT OF SEPARATING THEM. A remembered figure shown
-- as though it were live is the same hazard `phase-feed.lua` expires
-- publications to avoid -- a frozen projection looks exactly like a live one.
-- `LAST` is that expiry made visible instead of silent.
--
-- PURE. `live` and `last` are `PhaseModel.exchange` results (either may be
-- nil); `player` is 1 or 2. Returns text, is_stale -- or nil when there is
-- nothing to say at all, which is a round that has not had an exchange yet.
function PhaseStrip.advantage_field(live, last, player)
  player = player or 1
  local ex, stale = live, false
  if not ex then ex, stale = last, true end
  local a = PhaseModel.advantage_for(ex, player)
  if not a then return nil end
  return ("%s P%d%s%+d"):format(stale and "WAS" or "ADV", player,
                                a.exact and "" or "~", a.frames), stale
end

-- ------------------------------------------------------------------ legend --

-- WHAT IS ON SCREEN RIGHT NOW, not a key to all fourteen colours.
--
-- A full legend does not fit: the overlay surface the headless rig reports is
-- 131px wide and 76 tall, one row is 11px, and fourteen rows is more than twice
-- the height of the whole strip area. It would also be mostly irrelevant --
-- an attacker never shows the wakeup model's five, a defender never shows
-- `startup`.
--
-- So the legend is derived from the layouts actually being drawn. It shrinks to
-- three or four rows in practice, it is never wrong about what a colour means
-- because it reads the same prefix table the bars do, and a phase that is not
-- on screen does not spend a row explaining itself.
--
-- THE TWO NON-LANE ENTRIES ARE THE POINT, and they are why this exists at all:
-- `free` (the green marker) and `skipped` (the red banding) are not lanes, have
-- no bar, and are exactly the two things that had to be asked about.
--
-- PURE. Returns an ordered, deduped array of { key, col }, so what the legend
-- claims is checkable without a photograph -- which is the only way the rest of
-- this file's geometry is checked.
PhaseStrip.legend_on  = true
-- Every known entry rather than the live ones. For auditing the palette, not
-- for play; it does not fit on a small surface and the draw path will drop the
-- rows that do not.
PhaseStrip.legend_all = false

local LEGEND_ORDER = {
  "startup", "active", "recovery",             -- attacker
  "hurt", "pushback", "blockstun", "gap",      -- defender
  "airborne", "downtime", "slide", "getup", "reversal",  -- downed
  "fallback",
}

-- One ordering, used by both the live set and the held set, so a row cannot
-- appear in a different place depending on which path produced it. `want` is
-- any table keyed by legend key with a truthy value.
local function ordered(want)
  local rows = {}
  for _, k in ipairs(LEGEND_ORDER) do
    if want[k] then rows[#rows + 1] = { key = k, col = COL[k] } end
  end
  -- Last, and in this order: they are properties OF the timeline rather than
  -- phases on it, so they read as a separate group without needing a rule.
  if want.committed then
    rows[#rows + 1] = { key = "committed", col = COL.tail }
  end
  if want.free    then rows[#rows + 1] = { key = "free",    col = COL.act  } end
  if want.skipped then rows[#rows + 1] = { key = "skipped", col = COL.skip } end
  return rows
end

function PhaseStrip.legend_rows(layouts, opts)
  local o = opts or PhaseStrip
  local want, rows = {}, {}

  if o.legend_all then
    for _, k in ipairs(LEGEND_ORDER) do want[k] = true end
    want.free, want.skipped, want.committed = true, true, true
  else
    -- NOT `ipairs`, AND THAT IS A BUG FIX RATHER THAN A STYLE CHOICE.
    --
    -- The caller has one layout per player and either may be absent -- a
    -- neutral player has none. Passing `{ gs[0], gs[1] }` with P1 neutral puts
    -- a nil at index 1, and `ipairs` STOPS AT THE FIRST NIL: it visits zero
    -- entries and the legend goes blank for a P2 that is mid-move. Measured,
    -- not reasoned about -- and it is the exact state in two of the four
    -- screenshots that prompted this legend.
    --
    -- The `if g then` guard below reads like it covers this. It cannot: with
    -- ipairs the loop body never runs at all.
    local n = 0
    for k in pairs(layouts or {}) do
      if type(k) == "number" and k > n then n = k end
    end
    for i = 1, n do
      local g = layouts[i]
      if g then
        for _, b in ipairs(g.bars or {}) do
          -- A bar with no length draws as a pending mark, not in its own hue,
          -- so it would be a legend entry for a colour that is not on screen.
          if b.known then want[key_for(b.label)] = true end
        end
        if g.actionable then want.free = true end
        if g.tail then want.committed = true end
        if #(g.skips or {}) > 0 then want.skipped = true end
      end
    end
  end

  return ordered(want)
end

-- ---------------------------------------------------------------- persistence

-- HOW LONG A ROW STAYS AFTER ITS COLOUR LEAVES THE SCREEN.
--
-- ~4 seconds at 60fps. Long enough to cover neutral between exchanges, which is
-- the whole point; short enough that a role you have stopped playing eventually
-- stops explaining itself.
PhaseStrip.LEGEND_HOLD = 240

-- KEEP THE LEGEND UP INSTEAD OF BLINKING IT.
--
-- Derived-from-what-is-drawn is the right SET -- fourteen rows do not fit and
-- most would be irrelevant -- but taken literally it means the legend vanishes
-- the moment both players are neutral, and rows pop in and out as phases change
-- mid-move. A key that is only present while you are too busy to read it is not
-- a key.
--
-- So each row is remembered for LEGEND_HOLD draws after it was last actually on
-- screen. The legend becomes stable: it fills in over the first exchange and
-- then stays, rather than flickering with the state it is describing.
--
-- IT IS STILL NOT A FIXED FOURTEEN-ROW KEY. A row only ever appears because its
-- colour really was drawn, so the legend can still never explain something you
-- have not seen. Set PhaseStrip.legend_all for the full palette instead.
--
-- PURE. `prev` is the previous held table (key -> draws remaining), `live` is
-- the rows on screen this draw. Returns the new held table.
function PhaseStrip.legend_hold(prev, live, hold)
  hold = hold or PhaseStrip.LEGEND_HOLD
  local out = {}
  for k, n in pairs(prev or {}) do
    if n > 1 then out[k] = n - 1 end
  end
  for _, r in ipairs(live or {}) do out[r.key] = hold end
  return out
end

-- The held table rendered back into ordered rows, so the display order does not
-- depend on when a colour happened to first appear.
function PhaseStrip.legend_held_rows(held)
  return ordered(held or {})
end

-- ------------------------------------------------------- legend geometry --
--
-- `[OPEN 2026-08-06]` NOTHING CALLS `legend_layout` ANY MORE. The legend moved
-- into the bottom margin band and the band computes its own chip geometry
-- (MarginLayout.chips, mirrored by margin_panels.cpp's DrawBand), so this
-- function and `PhaseStrip.LEGEND` below are the overlay renderer's geometry
-- with no renderer left.
--
-- Left in place rather than deleted in the same change because ~8 cases in
-- scripts/tests/phase_strip_spec.lua assert against it, and deleting a
-- specced pure function is a separate, larger edit than moving a renderer.
-- SAID OUT LOUD because this repo's standing failure is the opposite --
-- configurable-but-never-configured code that reads as live. It is dead;
-- delete it and its specs together, or wire it to something.
--
-- A ROW OF CHIPS THAT WRAPS, not a column.
--
-- The column was six stacked rows. At the real line height that is 6 * 29 =
-- 174px of a 662px surface -- a quarter of the screen spent on a key -- which
-- is the wrong trade even once it stops overlapping: the legend is not the
-- content. Laid out horizontally the same six entries are ONE row: the longest
-- live set ("startup active recovery committed free skipped") is 41 characters
-- and about 600px of the ~1000px drawable width.
--
-- It wraps rather than truncating, so a narrow surface costs rows instead of
-- silently losing entries -- and an entry too wide for the surface at all is
-- COUNTED in `dropped`, because a key that quietly says less than it means
-- reads as complete.
--
-- The swatch is centred on the text's INK, not on its line box: the font's
-- ascent and descent are not symmetric inside the 26px box, and a swatch
-- centred on the box sits visibly low against the letters.
--
-- PURE, and returns rectangles, which is the whole reason a spec can assert
-- that no two of them intersect at any surface size.
PhaseStrip.LEGEND = {
  swatch_w   = 10,
  swatch_h   = 12,
  swatch_gap = 5,    -- swatch to its own label
  chip_gap   = 14,   -- one chip to the next, along a row
  row_gap    = 3,    -- one wrapped row to the next
  pad        = 5,    -- the backing plate's inset
}

function PhaseStrip.legend_layout(rows, w, opts)
  local L = opts or PhaseStrip.LEGEND
  local sw, sh   = L.swatch_w, L.swatch_h
  local step     = TEXT_H + L.row_gap
  local swatch_top = PhaseStrip.FONT.ink_top
                     + math.floor((PhaseStrip.FONT.ink_h - sh) / 2)
  local out = { items = {}, rows = 0, w = 0, h = 0, dropped = 0,
                step = step, row_h = TEXT_H }
  w = w or 0

  local x, row = 0, 0
  for _, r in ipairs(rows or {}) do
    local cw = sw + L.swatch_gap + PhaseStrip.text_w(r.key)
    if cw > w then
      -- Not even alone on a row. Counted, never half-drawn.
      out.dropped = out.dropped + 1
    else
      if x > 0 and x + cw > w then
        row = row + 1
        x = 0
      end
      local y = row * step
      out.items[#out.items + 1] = {
        key = r.key, col = r.col, row = row,
        x = x, y = y, w = cw, h = TEXT_H,
        -- The swatch, vertically centred on the INK rather than on the line
        -- box: the box carries the font's leading at the top, so a swatch
        -- centred on it sits visibly low against the letters.
        sx0 = x, sy0 = y + swatch_top,
        sx1 = x + sw,
        sy1 = y + swatch_top + sh,
        text_x = x + sw + L.swatch_gap, text_y = y,
      }
      if x + cw > out.w then out.w = x + cw end
      x = x + cw + L.chip_gap
      if row + 1 > out.rows then out.rows = row + 1 end
    end
  end

  out.h = out.rows > 0 and (out.rows * step - L.row_gap) or 0
  return out
end

function PhaseStrip.draw()
  if type(vsav) ~= "table" or not vsav.publishedlanes then return false end
  if type(gui) ~= "table" or not gui.hiresbox then return false end

  local W, H = 384, 224
  if gui.hiresresolution then
    local ok, w, h = pcall(gui.hiresresolution)
    if ok and w and h and w > 0 then W, H = w, h end
  end

  local margin = math.floor(W * 0.06)
  if margin < 2 then margin = 2 end
  local w = W - margin * 2
  if w < 16 then return false end          -- nowhere to draw; say so by not drawing

  -- STACKED FROM THE BOTTOM UP, and each player's block is now a DIFFERENT
  -- HEIGHT, so the two cannot be placed with one fixed stride any more.
  --
  -- A player's block is as many rows as they have concurrent segments: an
  -- attacker's chain is one row, a defender's reaction / pushback / blockstun
  -- are three. Laying them out with the old `row * (2 - player)` put P1's block
  -- through P2's the moment either needed more than one.
  --
  -- So: resolve both first, then place P2 against the baseline and P1 above
  -- whatever P2 actually occupies.
  local drew = false
  local pubs, gs, nrows = {}, {}, {}
  for player = 0, 1 do
    pubs[player] = vsav.publishedlanes(player, 8)
    gs[player] = PhaseStrip.layout(pubs[player], PhaseStrip.filters)
    nrows[player] = gs[player] and gs[player].rows or nil
  end

  -- CLEAR OF THE GAME'S OWN HUD, and every y in one place. A 4px gap put the
  -- second strip straight through the life and meter bars along the bottom --
  -- legible in the numbers, unreadable on screen. See PhaseStrip.stack.
  local st = PhaseStrip.stack(H, nrows)
  local tick = PhaseStrip.tick_px_auto and PhaseStrip.tick_px(W)
               or PhaseStrip.TICK_PX

  for player = 0, 1 do
    local pub, g = pubs[player], gs[player]

    -- Advanced exactly once per player per draw, before anything reads it.
    FREE[player] = PhaseStrip.free_hold(FREE[player], g ~= nil)

    -- THE VERDICT, once the knockdown is over and the strip has nothing left to
    -- draw. This is the half that makes it a trainer rather than a readout: the
    -- countdown tells you when you WILL be free, and this tells you what you
    -- did about it. Shown where the strip was, so the eye does not move.
    local v = WakeupCoach.showing and WakeupCoach.showing(player) or nil
    if v and not g then
      -- EXACTLY WHERE THE STRIP WAS. `stack` reserves a single-row block for a
      -- player with nothing published, so this is the same label line the bar
      -- had -- the old `baseline - block_height(H, 1) * (2 - player)` was a
      -- second formula and put it somewhere else whenever a block was taller
      -- than one row.
      local txt = ("P%d  %s"):format(player + 1, v.text)
      if v.policy then txt = ("%s  [%s]"):format(txt, v.policy) end
      if fits(txt, w) and plate_text(margin, st.blocks[player].label_y, txt,
                                     v.outcome == "exact" and "green" or "white") then
        drew = true
      end
    end

    if g then
      local y  = st.blocks[player].y
      local rh = st.blocks[player].row_h

      -- SHORT. "P1 23" is five characters; the long form did not fit and there
      -- is no width to spend on prose over a game.
      --
      -- THE NUMBER ONLY APPEARS FOR AN EXACT CLAIM, and for the attacker and
      -- the defender that means it usually does not appear at all. That is
      -- correct rather than a gap:
      --
      --   * a DEFENDER has no time-to-actionable claim, because the gap after
      --     the pushback curve is unencoded (phase-model.lua's rule 4);
      --   * an ATTACKER has a figure but it is flagged not-exact, because
      --     whether the block ending IS the actionable tick is [OPEN], and
      --     phase-feed.lua passes only exact figures through to `frames`.
      --
      -- The lanes still carry every phase length exactly. What is withheld is
      -- the one number that would read as "you are free HERE", which is the
      -- claim that cannot yet be made -- so the label says what IS exact
      -- instead of nothing. See PhaseStrip.label_for.
      local txt = PhaseStrip.label_for(pub, g, player)
      if (pub.dropped or 0) > 0 then txt = txt .. ("+%d"):format(pub.dropped) end
      -- Rather than run off the edge, say less. A truncated label is a wrong
      -- label, and a number half off the screen is worse than no number.
      if not fits(txt, w) then txt = (player == 0 and "P1" or "P2") end
      if not fits(txt, w) then txt = nil end

      -- FIXED PIXELS PER TICK: the axis is scaled to what it WANTS at the
      -- current tick size, and clipped to what there is. Passing `w` for both
      -- is what made a tick's width depend on the projection's length.
      local want_px, vis = PhaseStrip.axis_px(g.total, w, tick)
      PhaseStrip.draw_one(g, margin, y, want_px, rh, txt, w,
                          st.blocks[player].label_y)
      -- What the last draw actually decided, for a probe to read back. The
      -- geometry is checkable offline; WHERE it was put on a surface of a size
      -- only the running emulator knows is not, and that is where the label
      -- ended up through the bar and off the edge.
      --
      -- `h` is the BLOCK height now, not one row's -- the probes assert the
      -- block is inside the surface, and a per-row figure would let a
      -- three-row block hang off the bottom while the check passed.
      PhaseStrip.last = { W = W, H = H, x = margin, y = y, w = w,
                           h = st.blocks[player].h, rows = g.rows, row_h = rh,
                           label = txt, player = player,
                           text_y = txt and st.blocks[player].label_y or nil,
                           -- The line box the label really occupies, so a probe
                           -- can assert clearance against the font instead of
                           -- against a literal that was 11 and should have been
                           -- 26.
                           text_h = TEXT_H,
                           -- What the fixed tick size wanted, and what fit. A
                           -- strip cut off at the surface edge looks exactly
                           -- like a complete one, so the difference is recorded
                           -- rather than left for a photograph to reveal.
                           tick_px = tick,
                           axis_px = want_px, ticks_total = g.total,
                           ticks_visible = vis,
                           truncated = math.max(0, (g.total or 0) - vis) }
      drew = true

    elseif not v and (FREE[player] or 0) > 0 then
      -- FREE, where the strip just was. Only when the coach has no verdict of
      -- its own for this player -- it owns this line and says something more
      -- specific when it speaks.
      local fy = st.blocks[player].label_y
      local ftxt = ("P%d FREE"):format(player + 1)
      if fits(ftxt, w) and plate_text(margin, fy, ftxt, "green") then
        -- MONOTONIC, for a probe to assert against. FREE is up for FREE_HOLD
        -- draws -- about a fifth of a second -- so a `sleep N; screenshot`
        -- catches it by luck and not otherwise. A counter turns "did this ever
        -- reach the screen" from a photograph into a check.
        PhaseStrip.free_count = (PhaseStrip.free_count or 0) + 1
        PhaseStrip.last_free  = { player = player, text = ftxt, y = fy }
        drew = true
      end
    end
  end

  -- THE LEGEND IS NOT DRAWN HERE ANY MORE. It is HANDED OVER.
  --
  -- It used to sit on the game: first at 22% down the surface, then
  -- bottom-aligned just above the ADV line. Both placements were arguments
  -- about where on the play area a key does the least damage, and the answer
  -- to that argument is "nowhere". The shell composites the game inside a dock
  -- node, so there is room AROUND it, and the bottom margin band is a place a
  -- key costs the play area nothing at all.
  --
  -- WHAT MOVED IS THE RENDERER, NOT THE MODEL. `legend_rows`, `legend_hold`
  -- and `legend_held_rows` are untouched and still run here, on this draw's
  -- cadence, because they are about what is ON SCREEN right now and this is
  -- what draws it. Only the rectangles-and-glyphs half went away.
  --
  -- THE CONSTRAINT ALSO CHANGED, and that is the point of the move. On the
  -- overlay the key had to be small because it was covering the thing it
  -- explained, and it was still too big. In a band it is not covering
  -- anything, so the band renderer (margin_panels.cpp's DrawBand, via
  -- MarginLayout.chips) can lay it out to be READ -- real proportional text at
  -- the shell's own font size, wrapping into as many rows as the band has,
  -- with the overflow counted rather than silently dropped.
  --
  -- Nothing is gated on the band existing. If the margins are off, or a build
  -- has no margin seam, `Margin.set_legend` is pure bookkeeping and the rows
  -- simply go unpublished -- which is the same as today's "the legend did not
  -- fit", minus the guessing.
  if PhaseStrip.legend_on then
    -- COMPACTED, not `{ gs[0], gs[1] }`. legend_hold's own loop tolerates a
    -- hole, but building the list densely means the caller cannot reintroduce
    -- the ipairs bug by passing it somewhere else later.
    local live = {}
    for p = 0, 1 do if gs[p] then live[#live + 1] = gs[p] end end
    LEGEND_HELD = PhaseStrip.legend_hold(LEGEND_HELD,
                                         PhaseStrip.legend_rows(live))
    local rows = PhaseStrip.legend_held_rows(LEGEND_HELD)
    Margin.set_legend(rows)
    -- What the legend last handed over, for a probe to read back. `drawn` is
    -- gone on purpose: this module no longer knows how many chips reached the
    -- screen, and reporting a number it cannot observe is worse than reporting
    -- none. The band's own overflow is counted by the renderer and readable
    -- through margin.published().
    PhaseStrip.last_legend = { rows = #rows, published = true }
  else
    -- Explicitly empty, not "never called": an empty band and an absent
    -- publisher are different facts and the band draws them differently.
    Margin.set_legend({})
    PhaseStrip.last_legend = nil
  end

  -- P1'S ADVANTAGE FIELD, above both blocks.
  --
  -- Read from the feed rather than recomputed, for the reason at the top of
  -- this file: the strip and the panel disagreeing would be a bug nobody could
  -- see was a bug. Only the SEAT changes here, through
  -- `PhaseModel.advantage_for`, and that is a model rule rather than a display
  -- one.
  --
  -- PERSISTS, so it is NOT gated on both publications being fresh any more.
  -- That gate was right for a live-only line -- no publication, no exchange to
  -- report -- but this field's whole job is to survive the exchange ending, and
  -- the exchange ending is exactly when the publications go away.
  --
  -- Staleness is carried in the TEXT (`LAST`) rather than by withholding it,
  -- which is the honest version of the same caution.
  local adv_txt, adv_stale =
    PhaseStrip.advantage_field(PhaseFeed.advantage, PhaseFeed.last_exchange, 1)
  if adv_txt then
    -- Above P1's own label line, and only if the surface actually has the room
    -- above it -- on the 131x76 headless rig three 26px text lines plus two
    -- blocks is more height than exists, and `stack` says so via `overflow`.
    local ay = st.adv_y
    if ay >= 0 and fits(adv_txt, w) then
      -- THE SIGN IS P1'S, so the colour has to be too. Colouring from the
      -- attacker-oriented figure would paint "P1 -5" green whenever P2 was the
      -- one plus, which is the single most misleading thing this line could do.
      local mine = PhaseModel.advantage_for(
        PhaseFeed.advantage or PhaseFeed.last_exchange, 1)
      -- Live is green/red; a remembered one is white. Two channels saying the
      -- same thing as the LAST prefix, because a stale number read as live is
      -- the hazard this whole field is built around.
      local col = adv_stale and "white"
                  or (((mine and mine.frames) or 0) >= 0 and "green" or "red")
      plate_text(margin, ay, adv_txt, col)
      PhaseStrip.last_advantage = { text = adv_txt, x = margin, y = ay,
                                    stale = adv_stale }
      drew = true
    else
      -- Say nothing rather than truncate. A half-drawn "+1" reads as "+1" when
      -- the figure was "+12", and this is the number a player acts on.
      PhaseStrip.last_advantage = nil
    end
  else
    PhaseStrip.last_advantage = nil
  end
  return drew
end

-- Attach to the hires overlay layer. Returns the previous callback, or nil when
-- there is nothing to attach to.
function PhaseStrip.attach()
  if type(gui) ~= "table" or not gui.registerlayer then return nil end
  return gui.registerlayer("overlay", function() PhaseStrip.draw() end)
end

return PhaseStrip
