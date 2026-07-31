--[[
  The timeline, drawn on the hires overlay canvas instead of as text.

  WHY A CANVAS. The old renderer emitted one row of '#' and '.' per player and
  summed the segments into a single number. Both halves were wrong:

    * the composition is CONCURRENT -- hitfreeze, blockstun and the pushback
      curve all run from the moment of impact -- and one row of glyphs cannot
      express three simultaneous windows. Summing them overstated
      time-to-actionable by up to +7 frames (Phase 31), always in the direction
      that makes the defender look more helpless than they are.
    * character-cell glyphs quantise every duration to whole columns, so a
      1-frame difference is invisible at the exact moment it decides a punish.

  gui.hiresbox draws in REAL SCREEN PIXELS (gui.hiresresolution), not game
  pixels, so lanes stay crisp at any window scale.

  DRAWING IS DELIBERATELY THIN. MovesPanel.lanes() and MovesPanel.layout() are
  pure and specced; this file turns rectangles into boxes and nothing else. If
  it grows logic, that logic belongs upstairs where a test can reach it -- the
  read path spent its whole life untestable inside an entry point for exactly
  this reason.

  CHAINS, never replaces. gui.registerhires returns the previous callback and
  this calls it -- the same trap as emu.registerbefore, which silently drops
  whatever was registered first (CLAUDE.md).
]]

local MovesPanel = require 'scripts.dev.moves-panel'

local TimelineCanvas = {}

-- Colour by certainty, matching the panel's text legend so the two agree:
-- live is bright, derived is amber, a lower bound is deliberately dimmer than
-- an exact figure. The eye should land on what is known.
local COLOUR = {
  live      = "#F2F4F8",
  derived   = "#FFB03B",
  estimate  = "#787C8A",
  bound     = "#B0842A",   -- derived, but only a lower bound
  invuln    = "#C695FF",
  freeze    = "#59B0FF",
  stun      = "#FF6B6B",
  track     = "#1A1C22",
  grid      = "#2E323C",
  label     = "#9BA1AE",
}

local function lane_colour(l)
  if l.kind == "hitfreeze" then return COLOUR.freeze end
  if l.kind:find("invuln") then return COLOUR.invuln end
  if l.envelope then
    return l.certainty == "exact" and COLOUR.derived or COLOUR.bound
  end
  if l.how == "live" then return COLOUR.stun end
  return COLOUR[l.how] or COLOUR.live
end

TimelineCanvas.PAD_X = 8
TimelineCanvas.LABEL_W = 92
TimelineCanvas.ROW_H = 9
TimelineCanvas.GAP = 3

-- Draw one player's lanes at `y`. Returns the y below what it drew, so the
-- caller can stack two players without either knowing the other's height.
function TimelineCanvas.draw_player(label, model, x, y, w)
  gui.hirestext(x, y, label, COLOUR.label)
  y = y + 10
  if #model.lanes == 0 then
    gui.hirestext(x + TimelineCanvas.LABEL_W, y, "neutral", COLOUR.label)
    return y + TimelineCanvas.ROW_H + TimelineCanvas.GAP
  end

  local track_x = x + TimelineCanvas.LABEL_W
  local track_w = w - TimelineCanvas.LABEL_W
  local rects, frame_px = MovesPanel.layout(
    model, track_x, y, track_w, TimelineCanvas.ROW_H, TimelineCanvas.GAP)

  -- A tick grid every 5 frames, so a duration can be READ off the bar rather
  -- than only from the number beside it.
  local bottom = y + #rects * (TimelineCanvas.ROW_H + TimelineCanvas.GAP)
  for f = 0, math.max(model.span, 1), 5 do
    local gx = track_x + math.floor(f * frame_px + 0.5)
    gui.hiresline(gx, y - 2, gx, bottom, COLOUR.grid)
  end

  for _, r in ipairs(rects) do
    -- Track behind the bar: an empty lane still shows its extent, so a lane
    -- that has just expired reads as "finished" rather than as "absent".
    gui.hiresbox(track_x, r.y1, track_x + track_w, r.y2, COLOUR.track, COLOUR.track)
    gui.hiresbox(r.x1, r.y1, r.x2, r.y2, lane_colour(r), lane_colour(r))
    local name = r.kind
    if r.envelope and r.certainty == "at_least" then name = ">= " .. name end
    gui.hirestext(x, r.y1, name, lane_colour(r))
    gui.hirestext(r.x2 + 4, r.y1, tostring(r.frames), COLOUR.label)
  end
  return bottom
end

-- `sides` is { {label=..., model=...}, ... }.
function TimelineCanvas.draw(sides)
  local W = select(1, gui.hiresresolution())
  local x = TimelineCanvas.PAD_X
  local w = W - TimelineCanvas.PAD_X * 2
  local y = TimelineCanvas.PAD_X
  for _, s in ipairs(sides) do
    y = TimelineCanvas.draw_player(s.label, s.model, x, y, w) + 6
  end
end

-- Register, chaining whatever was already there.
function TimelineCanvas.install(get_sides)
  local prev = gui.registerhires(function()
    local ok, err = pcall(function() TimelineCanvas.draw(get_sides()) end)
    if not ok then
      -- Never let a draw error kill the overlay silently; say it on screen.
      gui.hirestext(8, 8, "timeline draw error: " .. tostring(err), "#FF6B6B")
    end
    if prev then prev() end
  end)
  return prev
end

return TimelineCanvas
