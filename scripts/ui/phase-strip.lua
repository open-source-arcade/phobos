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
local CHAR_W  = 11    -- measured against the hires font
local LINE_H  = 11
-- 9, WAS 7. The bar is drawn on a ~222px-tall surface and then scaled down to
-- whatever the window is; at 7 it survived the numbers and disappeared into the
-- stage art. Photographed before and after.
local BAR_H   = 9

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

-- HOW TALL ONE PLAYER'S BLOCK IS, given how many rows it needs.
--
-- PURE, so the vertical budget is checkable without a screenshot. The surface
-- is whatever the window is -- measured at 131x76 and at 380x222 in runs of the
-- same harness -- and two players' blocks plus their labels have to fit above
-- the game's own HUD. A per-row height that is fine at 222 puts the second
-- player off the bottom at 76.
local ROW_GAP = 1
function PhaseStrip.row_height(H, rows)
  rows = (rows and rows > 0) and rows or 1
  -- The whole strip area gets about a fifth of the surface, shared by two
  -- players and their label lines.
  local budget = math.floor(H * 0.09)
  local rh = math.floor(budget / rows) - ROW_GAP
  if rh > BAR_H then rh = BAR_H end  -- never taller than the single-row bar was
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
function PhaseStrip.draw_one(g, x, y, w, h, label, clip_w)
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

  -- ABOVE the bar with a full line of clearance. At y - 11 the glyphs landed
  -- on the bar: the font is about that tall, so the text's own body ran into
  -- the row below it.
  if label then pcall(gui.hirestext, x, y - LINE_H - 2, label, "white") end
end

-- Read the published stream for both players and draw. Safe to call every
-- frame; draws nothing when nothing is published, which is what a neutral
-- player should look like.
-- THE OVERLAY SURFACE IS NOT BIG, and assuming it was is what put the label
-- through the bar and off the right edge of the game.
--
-- Measured on the headless rig: gui.hiresresolution() returns 131 x 76. The
-- hires font is roughly 11px per character there, so "P1  free in 23" wants
-- ~153px on a 131px surface -- it overflowed by 32 and nothing in the numeric
-- checks could see it, because the geometry was all in 0..1 and perfectly
-- correct. It took a photograph.
--
-- So the label is short, the clearance is real, and both are checked against
-- the surface actually reported rather than a default.
local function fits(text, w)
  return (#text * CHAR_W) <= w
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
  local pubs, gs, blocks = {}, {}, {}
  for player = 0, 1 do
    pubs[player] = vsav.publishedlanes(player, 8)
    gs[player] = PhaseStrip.layout(pubs[player], PhaseStrip.filters)
    blocks[player] = gs[player]
      and PhaseStrip.block_height(H, gs[player].rows) or 0
  end

  -- CLEAR OF THE GAME'S OWN HUD. A 4px gap put the second strip straight
  -- through the life and meter bars along the bottom -- legible in the numbers,
  -- unreadable on screen. Proportional to the surface because the window is
  -- whatever size it is: measured at 131x76 and at 380x222 in runs of the same
  -- harness.
  local baseline = H - math.floor(H * 0.14)
  local tops = {}
  tops[1] = baseline - blocks[1]
  tops[0] = tops[1] - LINE_H - 2 - blocks[0]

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
      -- No block of its own to sit above, so it takes the place a single-row
      -- block would have had.
      local y = baseline - PhaseStrip.block_height(H, 1) * (2 - player)
      local txt = ("P%d  %s"):format(player + 1, v.text)
      if v.policy then txt = ("%s  [%s]"):format(txt, v.policy) end
      if fits(txt, w) then
        pcall(gui.hirestext, margin, y - LINE_H - 2, txt,
              v.outcome == "exact" and "green" or "white")
        drew = true
      end
    end

    if g then
      local y  = tops[player]
      local rh = PhaseStrip.row_height(H, g.rows)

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
      local want_px, vis = PhaseStrip.axis_px(g.total, w)
      PhaseStrip.draw_one(g, margin, y, want_px, rh, txt, w)
      -- What the last draw actually decided, for a probe to read back. The
      -- geometry is checkable offline; WHERE it was put on a surface of a size
      -- only the running emulator knows is not, and that is where the label
      -- ended up through the bar and off the edge.
      --
      -- `h` is the BLOCK height now, not one row's -- the probes assert the
      -- block is inside the surface, and a per-row figure would let a
      -- three-row block hang off the bottom while the check passed.
      PhaseStrip.last = { W = W, H = H, x = margin, y = y, w = w,
                           h = blocks[player], rows = g.rows, row_h = rh,
                           label = txt, player = player,
                           text_y = txt and (y - LINE_H - 2) or nil,
                           -- What the fixed tick size wanted, and what fit. A
                           -- strip cut off at the surface edge looks exactly
                           -- like a complete one, so the difference is recorded
                           -- rather than left for a photograph to reveal.
                           tick_px = PhaseStrip.TICK_PX,
                           axis_px = want_px, ticks_total = g.total,
                           ticks_visible = vis,
                           truncated = math.max(0, (g.total or 0) - vis) }
      drew = true

    elseif not v and (FREE[player] or 0) > 0 then
      -- FREE, where the strip just was. Only when the coach has no verdict of
      -- its own for this player -- it owns this line and says something more
      -- specific when it speaks.
      local fy = baseline - PhaseStrip.block_height(H, 1) * (2 - player)
      local ftxt = ("P%d FREE"):format(player + 1)
      if fits(ftxt, w) then
        pcall(gui.hirestext, margin, fy - LINE_H - 2, ftxt, "green")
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

  -- THE LEGEND, top-left, above everything it explains.
  --
  -- Placed at 22% down rather than at the top: the game's own life bars own the
  -- first tenth, and this stack's other overlays ("Controlling:", "PB Count:")
  -- sit just under them. Proportional because the window is whatever size it is.
  if PhaseStrip.legend_on then
    -- COMPACTED, not `{ gs[0], gs[1] }`. legend_hold's own loop tolerates a
    -- hole, but building the list densely means the caller cannot reintroduce
    -- the ipairs bug by passing it somewhere else later.
    local live = {}
    for p = 0, 1 do if gs[p] then live[#live + 1] = gs[p] end end
    LEGEND_HELD = PhaseStrip.legend_hold(LEGEND_HELD,
                                         PhaseStrip.legend_rows(live))
    local rows = PhaseStrip.legend_held_rows(LEGEND_HELD)
    local SW = 6
    local ly = math.floor(H * 0.22)
    -- A legend that runs into the strip it explains is worse than no legend, so
    -- it stops at whatever the ADV line and P1's block have already claimed.
    local ceiling = tops[0] - (LINE_H + 2) * 2
    local drawn = 0
    for _, r in ipairs(rows) do
      local y = ly + drawn * LINE_H
      if y + LINE_H > ceiling then break end
      if (SW + 3 + #r.key * CHAR_W) <= w then
        if r.key == "free" then
          -- THE SAME CALL THE MARKER ITSELF USES, deliberately. The marker is
          -- drawn with the literal "green" rather than COL.act, so a swatch
          -- filled from COL.act would be a legend showing a colour the strip
          -- never draws -- the exact failure a legend exists to prevent.
          pcall(gui.hiresline, margin + 2, y + 1, margin + 2, y + LINE_H - 2,
                "green", 2)
        else
          box(margin, y + 2, margin + SW, y + LINE_H - 2, r.col)
        end
        pcall(gui.hirestext, margin + SW + 3, y, r.key, "white")
        drawn = drawn + 1
      end
    end
    -- What the legend actually managed to say, for a probe to read back: `rows`
    -- is what it wanted to show, `drawn` is what the surface allowed. Those
    -- differing is the bounded-view case, and a legend that silently drops
    -- entries reads as a complete key.
    PhaseStrip.last_legend = { rows = #rows, drawn = drawn,
                               x = margin, y = ly }
  else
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
    -- above it -- the overlay was measured at 131x76 on the headless rig, where
    -- two label lines plus two blocks is most of the height there is.
    local ay = tops[0] - (LINE_H + 2) * 2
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
      pcall(gui.hirestext, margin, ay, adv_txt, col)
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
