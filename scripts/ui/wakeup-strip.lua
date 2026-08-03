--[[
  The slim in-game strip: what the panel shows, on the game screen.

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

local WakeupStrip = {}

-- WHAT TO SHOW. Filters are by LABEL, not by the panel's kind enum -- kind is
-- about colour (four bands) and several unrelated segments share one. The label
-- is the thing a person means when they say "hide the recovery".
--
-- An empty `only` means "everything"; `hide` wins over `only`.
WakeupStrip.filters = {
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
function WakeupStrip.layout(pub, filters)
  if not pub or not pub.lanes then return nil end
  local f = filters or WakeupStrip.filters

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

local COL = {
  track   = 0x101418A0,
  bar     = 0xE0B040FF,
  ghost   = 0xE0B04070,
  pending = 0x9AA0AD90,
  act     = 0x64E68CFF,
  skip    = 0x785A1E70,
  text    = 0xFFFFFFFF,
}

local function box(x1, y1, x2, y2, fill)
  if x2 < x1 + 1 then x2 = x1 + 1 end
  pcall(gui.hiresbox, x1, y1, x2, y2, fill, fill)
end

-- One player's strip at (x, y), `w` wide and `h` tall.
function WakeupStrip.draw_one(g, x, y, w, h, label)
  if not g then return end
  box(x, y, x + w, y + h, COL.track)

  for _, b in ipairs(g.bars) do
    local bx0 = x + w * b.x0
    local bx1 = x + w * b.x1
    if not b.known then
      -- No length: a tick mark where it begins, never a bar of invented width.
      box(bx0, y, bx0 + 2, y + h, COL.pending)
    else
      box(bx0, y + 1, bx1, y + h - 1, b.future and COL.ghost or COL.bar)
    end
  end

  for _, s in ipairs(g.skips) do
    box(x + w * s.x0, y, x + w * s.x1, y + h, COL.skip)
  end

  if g.actionable then
    local ax = x + w * g.actionable
    pcall(gui.hiresline, ax, y - 2, ax, y + h + 2, "green", 2)
  end

  if label then pcall(gui.hirestext, x, y - 11, label, "white") end
end

-- Read the published stream for both players and draw. Safe to call every
-- frame; draws nothing when nothing is published, which is what a neutral
-- player should look like.
function WakeupStrip.draw()
  if type(vsav) ~= "table" or not vsav.publishedlanes then return false end
  if type(gui) ~= "table" or not gui.hiresbox then return false end

  local W, H = 640, 448
  if gui.hiresresolution then
    local ok, w, h = pcall(gui.hiresresolution)
    if ok and w and h and w > 0 then W, H = w, h end
  end

  local margin = math.floor(W * 0.08)
  local w = W - margin * 2
  local h = 7
  local drew = false

  for player = 0, 1 do
    local pub = vsav.publishedlanes(player, 8)
    local g = WakeupStrip.layout(pub, WakeupStrip.filters)
    if g then
      local y = (player == 0) and (H - 46) or (H - 28)
      local txt = (player == 0 and "P1" or "P2")
      if pub.actionable and pub.actionable.frames then
        txt = ("%s  free in %d"):format(txt, pub.actionable.frames)
      end
      -- Lanes that did not fit are said out loud rather than absorbed.
      if (pub.dropped or 0) > 0 then
        txt = ("%s  (+%d not shown)"):format(txt, pub.dropped)
      end
      WakeupStrip.draw_one(g, margin, y, w, h, txt)
      drew = true
    end
  end
  return drew
end

-- Attach to the hires overlay layer. Returns the previous callback, or nil when
-- there is nothing to attach to.
function WakeupStrip.attach()
  if type(gui) ~= "table" or not gui.registerlayer then return nil end
  return gui.registerlayer("overlay", function() WakeupStrip.draw() end)
end

return WakeupStrip
