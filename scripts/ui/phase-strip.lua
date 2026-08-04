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
    }
  end
  if act then out.actionable = act / total end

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
-- WHY ACTIVE GETS ITS OWN HUE. A photograph of Morrigan's 5HP held at its first
-- active tick showed one flat amber band: every phase shared `bar`/`ghost`, so
-- the only visual difference between "my hitbox is out RIGHT NOW" and "I am
-- 24 ticks of recovery" was opacity. For an attacker the active window is the
-- entire question, and it was the least visible thing on screen.
local COL = {
  -- Darker and more opaque than 0x...A0: the ghosted segments sit ON this, and
  -- a translucent bar over a translucent track over bright stage art was the
  -- muddy middle grey the photograph showed.
  track   = 0x0A0D12D0,

  -- The default phase colour, and its future/ghost form.
  bar     = 0xE0B040FF,
  -- 0xC0, WAS 0x70. At 44% alpha a 24-tick recovery -- 83% of an attack bar --
  -- read as background rather than as a segment.
  ghost   = 0xE0B040C0,

  -- ACTIVE. Hot, and deliberately near-solid even when it has not opened yet:
  -- "when do I hit" is the question a player is asking, so that segment stays
  -- legible in both states rather than fading like the rest.
  active       = 0xFF5A28FF,
  active_ghost = 0xFF5A28D8,

  pending = 0x9AA0ADC0,
  act     = 0x64E68CFF,
  skip    = 0x785A1E70,
  text    = 0xFFFFFFFF,
}

-- Which colour pair a segment draws in. Matched on the label's STEM so
-- `active 3/7` colours like `active` -- a multi-hit move's windows are numbered
-- and would otherwise fall through to the default.
local function colours_for(label)
  if type(label) == "string" and label:sub(1, 6) == "active" then
    return COL.active, COL.active_ghost
  end
  return COL.bar, COL.ghost
end

PhaseStrip.colours_for = colours_for

local function box(x1, y1, x2, y2, fill)
  if x2 < x1 + 1 then x2 = x1 + 1 end
  pcall(gui.hiresbox, x1, y1, x2, y2, fill, fill)
end

-- One player's strip at (x, y), `w` wide and `h` tall.
function PhaseStrip.draw_one(g, x, y, w, h, label)
  if not g then return end
  box(x, y, x + w, y + h, COL.track)

  for _, b in ipairs(g.bars) do
    local bx0 = x + w * b.x0
    local bx1 = x + w * b.x1
    if not b.known then
      -- No length: a tick mark where it begins, never a bar of invented width.
      box(bx0, y, bx0 + 2, y + h, COL.pending)
    else
      local solid, ghost = colours_for(b.label)
      -- ACTIVE IS DRAWN FULL HEIGHT, every other phase is inset by a pixel top
      -- and bottom. That inset is what makes the track read as a track; giving
      -- the active window the whole bar makes it stand proud of the others
      -- without needing more width, which it does not have -- 4 ticks of a
      -- 29-tick span is 14% of the bar however it is coloured.
      local hot = solid == COL.active
      local inset = hot and 0 or 1
      box(bx0, y + inset, bx1, y + h - inset, b.future and ghost or solid)
    end
  end

  for _, s in ipairs(g.skips) do
    box(x + w * s.x0, y, x + w * s.x1, y + h, COL.skip)
  end

  if g.actionable then
    local ax = x + w * g.actionable
    pcall(gui.hiresline, ax, y - 2, ax, y + h + 2, "green", 2)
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

  -- Two rows from the bottom, each a bar plus its label line above it. Built
  -- upward from H so the strip sits over the health bars rather than under the
  -- screen.
  local row  = BAR_H + LINE_H + 3
  local drew = false

  for player = 0, 1 do
    local pub = vsav.publishedlanes(player, 8)
    local g = PhaseStrip.layout(pub, PhaseStrip.filters)

    -- THE VERDICT, once the knockdown is over and the strip has nothing left to
    -- draw. This is the half that makes it a trainer rather than a readout: the
    -- countdown tells you when you WILL be free, and this tells you what you
    -- did about it. Shown where the strip was, so the eye does not move.
    local v = WakeupCoach.showing and WakeupCoach.showing(player) or nil
    if v and not g then
      local y = H - math.floor(H * 0.14) - (BAR_H + LINE_H + 3) * (2 - player)
      local txt = ("P%d  %s"):format(player + 1, v.text)
      if v.policy then txt = ("%s  [%s]"):format(txt, v.policy) end
      if fits(txt, w) then
        pcall(gui.hirestext, margin, y - LINE_H - 2, txt,
              v.outcome == "exact" and "green" or "white")
        drew = true
      end
    end

    if g then
      -- CLEAR OF THE GAME'S OWN HUD. A 4px gap put the second strip straight
      -- through the life and meter bars along the bottom -- legible in the
      -- numbers, unreadable on screen. Proportional to the surface because the
      -- window is whatever size it is: measured at 131x76 and at 515x300 in two
      -- runs of the same harness.
      local y = H - math.floor(H * 0.14) - row * (2 - player)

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

      PhaseStrip.draw_one(g, margin, y, w, BAR_H, txt)
      -- What the last draw actually decided, for a probe to read back. The
      -- geometry is checkable offline; WHERE it was put on a surface of a size
      -- only the running emulator knows is not, and that is where the label
      -- ended up through the bar and off the edge.
      PhaseStrip.last = { W = W, H = H, x = margin, y = y, w = w,
                           h = BAR_H, label = txt, player = player,
                           text_y = txt and (y - LINE_H - 2) or nil }
      drew = true
    end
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
