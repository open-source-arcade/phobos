--[[
  The timeline, drawn on the hires overlay canvas.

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

  READABILITY IS NOT DECORATION HERE. The first version drew bare text over the
  stage and was unreadable against Demitri's castle -- pale text on pale
  masonry, and it collided with the health bars and the training HUD. VSAV
  backgrounds are high-contrast and busy everywhere, so an overlay without its
  own backdrop is illegible on some stages and fine on others, which is worse
  than consistently bad. Hence: an opaque-enough panel, a border, and an origin
  chosen to clear both the health bars above and the input display below.

  Colours are {r,g,b,a} TABLES, not "#RRGGBB" strings -- the string form has no
  alpha (gui.parsecolor), and alpha is the whole point of the backdrop.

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

local C = {
  backdrop = {  14,  16,  22, 232 },
  border   = {  70,  76,  92, 255 },
  track    = {  34,  37,  46, 255 },
  grid     = {  52,  57,  70, 255 },
  label    = { 155, 161, 174, 255 },
  title    = { 205, 210, 222, 255 },
  freeze   = {  89, 176, 255, 255 },
  stun     = { 255, 107, 107, 255 },
  exact    = { 255, 176,  59, 255 },
  pending  = { 120, 124, 138, 255 },
  invuln   = { 198, 149, 255, 255 },
  neutral  = { 110, 190, 130, 255 },
}

-- Presentation only. The model's names are precise but long; a lane label has
-- to fit a fixed column or it runs into the track, which is what the first
-- screenshot showed. Keep the model's vocabulary, shorten the rendering.
local SHORT = {
  ["hitfreeze"]          = "freeze",
  ["blockstun"]          = "blockstun",
  ["hitstun"]            = "hitstun",
  ["proximity block"]    = "prox block",
  ["until actionable"]   = "ACTIONABLE",
  ["pushback (pending)"] = "pushback  ?",
  ["down (invuln)"]      = "down inv",
  ["waking (invuln)"]    = "wake inv",
}

local function lane_colour(l)
  if l.kind == "hitfreeze" then return C.freeze end
  if l.kind:find("invuln") then return C.invuln end
  if l.envelope then
    return l.certainty == "exact" and C.exact or C.pending
  end
  return C.stun
end

TimelineCanvas.PAD      = 7
TimelineCanvas.LABEL_W  = 84
TimelineCanvas.ROW_H    = 10
TimelineCanvas.GAP      = 4
TimelineCanvas.TITLE_H  = 13
TimelineCanvas.SIDE_GAP = 7

-- Height a side will occupy. Measured BEFORE drawing so the backdrop can be
-- sized to the content -- a fixed-height panel either clips a busy defender or
-- leaves a slab of dead ink over the match.
function TimelineCanvas.side_height(model)
  local rows = math.max(#model.lanes, 1)
  return TimelineCanvas.TITLE_H + rows * (TimelineCanvas.ROW_H + TimelineCanvas.GAP)
end

function TimelineCanvas.draw_side(label, model, x, y, w)
  local rowx = x + TimelineCanvas.LABEL_W
  local roww = w - TimelineCanvas.LABEL_W

  local head = label
  local act = model.actionable
  if act and act.certainty == "exact" then
    head = ("%s   actionable in %d"):format(label, act.frames)
  elseif act then
    -- Never a number here. The pinned curve length is not an estimate of the
    -- answer -- measured at 11 while the truth was 19 -- so the panel says it
    -- does not know yet rather than showing a figure that is out by 8.
    head = label .. "   actionable in ?"
  end
  gui.hirestext(x, y, head, act and C.title or C.neutral)
  y = y + TimelineCanvas.TITLE_H

  if #model.lanes == 0 then
    gui.hirestext(rowx, y, "neutral", C.neutral)
    return y + TimelineCanvas.ROW_H + TimelineCanvas.GAP
  end

  local rects, frame_px = MovesPanel.layout(
    model, rowx, y, roww, TimelineCanvas.ROW_H, TimelineCanvas.GAP)
  local bottom = y + #rects * (TimelineCanvas.ROW_H + TimelineCanvas.GAP)

  -- A tick every 5 frames, so a duration can be READ off the bar and not only
  -- from the number beside it.
  for f = 5, math.max(model.span, 1), 5 do
    local gx = rowx + math.floor(f * frame_px + 0.5)
    gui.hiresline(gx, y, gx, bottom - TimelineCanvas.GAP, C.grid)
  end

  for _, r in ipairs(rects) do
    local col = lane_colour(r)
    -- Track behind the bar, so a lane that has just expired reads as
    -- "finished" rather than as "absent".
    gui.hiresbox(rowx, r.y1, rowx + roww, r.y2, C.track, C.track)
    gui.hiresbox(r.x1, r.y1, r.x2, r.y2, col, col)
    gui.hirestext(x, r.y1 + 1, SHORT[r.kind] or r.kind, col)
    gui.hirestext(rowx + roww + 5, r.y1 + 1, tostring(r.frames), C.label)
  end
  return bottom
end

-- `sides` is { {label=..., model=...}, ... }.
function TimelineCanvas.draw(sides)
  if not sides or #sides == 0 then return end
  local SW, SH = gui.hiresresolution()

  -- Anchored as a FRACTION of the screen, not in absolute pixels, so it lands
  -- in the same place at any window scale. The top ~16% is health bars and the
  -- training HUD; the bottom ~12% is the input display. Sit between them.
  local x = math.floor(SW * 0.012)
  local y = math.floor(SH * 0.175)
  local w = math.floor(SW * 0.44)

  local total = 0
  for i, s in ipairs(sides) do
    total = total + TimelineCanvas.side_height(s.model)
    if i > 1 then total = total + TimelineCanvas.SIDE_GAP end
  end

  local P = TimelineCanvas.PAD
  local x2 = x + w + P * 2 + 22          -- +22 for the frame-count column
  local y2 = y + total + P * 2
  gui.hiresbox(x, y, x2, y2, C.backdrop, C.border)

  local cy = y + P
  for i, s in ipairs(sides) do
    if i > 1 then cy = cy + TimelineCanvas.SIDE_GAP end
    cy = TimelineCanvas.draw_side(s.label, s.model, x + P, cy, w)
  end
end

-- Register, chaining whatever was already there.
function TimelineCanvas.install(get_sides)
  local prev = gui.registerhires(function()
    local ok, err = pcall(function() TimelineCanvas.draw(get_sides()) end)
    if not ok then
      -- Never let a draw error kill the overlay silently; say it on screen.
      gui.hirestext(8, 8, "timeline draw error: " .. tostring(err), C.stun)
    end
    if prev then prev() end
  end)
  return prev
end

return TimelineCanvas
