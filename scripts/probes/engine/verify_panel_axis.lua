--[[
  The timeline panel's two AXIS rules, checked with literals.

  WHY THESE AND NOT A SCREENSHOT. Both rules decide what a pixel MEANS, and a
  wrong one does not look wrong -- it draws a clean bar of the wrong length. The
  panel's lane rules were wrong four separate times and every one of them
  rendered beautifully. So the rules were moved into vsav_timeline_model.cpp
  where literals can reach them, and this is the half that was still missing:
  `vsav.tickaxis` has been shipping since the strip was built and had no check
  at all.

  RULE ONE: vsav.tickaxis -- ticks, not samples.
  The recorder stores one sample per emulated FRAME. Above game_speed 0 VSAV
  computes more logic ticks than that, so one sample can cover several ticks and
  laying the strip out one-cell-per-sample compresses time silently: a 20-tick
  window drawn 15 cells wide with "20" printed beside it.

  RULE TWO: vsav.panelaxis -- one axis for everything on the panel.
  The strip, both players' lane rows and the playhead were three different
  scales at two different origins, so a vertical line through the panel meant
  three different moments. The axis now spans
  `max(strip_span, cursor_tick + projection)`, and every bar is drawn against it.

  THE CONTROL is the identity case: at game_speed 0 one frame IS one tick, so
  the tick axis must be exactly one cell per sample. If that came out spaced,
  the spacing would be an artefact rather than the frameskip.

    lemalta test --alongside --lua scripts/probes/engine/verify_panel_axis.lua \
      --log panel_axis.log --marker PANEL_AXIS_DONE --timeout 200

  EXPECT: `SUMMARY: 18 passed, 0 failed`. Every case here is a hand-built
  literal, so there is nothing to measure vacuously -- what the log carries is
  four shapes, and they are the claims:

    # speed 0     offs 0,1,2,3  widths 1,1,1,1  total 4
    # turbo       offs 0,1,3    widths 1,2,2    total 5
    # byte wrap   offs 0,1,2,3  widths 1,1,1,1  seams 0,0,0,0
    # seam        offs 0,1,2    widths 1,1,1    seams 0,0,1

  READ THE WIDTHS, NOT THE COUNT. The turbo row is the whole point: three
  samples spanning five ticks must be laid out `widths 1,2,2` covering
  `total 5`, because a sample that covered two ticks is two cells wide. The
  failure this replaces drew one cell per SAMPLE, which renders as
  `widths 1,1,1 total 3` -- a timeline that silently compresses turbo.

  The byte-wrap row is the other half: the tick counter rolling past 255 must
  produce `seams 0,0,0,0`, not a 194-tick gap.

  [MEASURED 2026-08-02] `panel_axis.log` beside this file: 18 passed, 0 failed,
  with exactly the four rows above.

  FAIL LOOKS LIKE: `turbo ... widths 1,1,1` (compression back to one cell per
  sample). `byte wrap ... seams 0,0,0,1` (a rollover misread as a clock break).
  `an empty axis is one tick wide, never zero (0)` -- a zero-width axis divides
  by zero downstream. `past the end, the axis grows to fit (300, expected 338)`
  -- a projection clipped at the live edge, which on screen looks like a move
  that ends early rather than an axis that stopped.

]]
local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "the panel's tick axis and its shared panel axis",
  log = "panel_axis.log", marker = "PANEL_AXIS_DONE",
}
if not run then return end
local log = run.log

if type(vsav) ~= "table" or not vsav.tickaxis or not vsav.panelaxis then
  Dev.check(run, false, "this build exposes vsav.tickaxis / vsav.panelaxis")
  Dev.finish(run); return
end

-- ---------------------------------------------------------------- tickaxis --

-- Build {frame, tick} pairs from two plain lists, so each case below reads as
-- its two clocks rather than as a table literal.
local function axis(frames, ticks)
  local rows = {}
  for i = 1, #frames do rows[i] = { frame = frames[i], tick = ticks[i] } end
  return vsav.tickaxis(rows)
end

local function offs(a)
  local t = {}
  for i, s in ipairs(a.spans) do t[i] = s.off end
  return table.concat(t, ",")
end
local function widths(a)
  local t = {}
  for i, s in ipairs(a.spans) do t[i] = s.width end
  return table.concat(t, ",")
end
local function seams(a)
  local t = {}
  for i, s in ipairs(a.spans) do t[i] = s.seam and 1 or 0 end
  return table.concat(t, ",")
end

-- THE CONTROL. One frame, one tick: the axis must not space anything.
local a = axis({ 10, 11, 12, 13 }, { 5, 6, 7, 8 })
log(("# speed 0     offs %s  widths %s  total %d"):format(offs(a), widths(a), a.total))
Dev.check(run, offs(a) == "0,1,2,3" and widths(a) == "1,1,1,1",
  "at one tick per frame the axis is one cell per sample")
Dev.check(run, a.total == 4, ("and the total is the sample count (%d)"):format(a.total))
Dev.check(run, seams(a) == "0,0,0,0", "with no seam anywhere")

-- TURBO. Two ticks per frame: each sample covers two ticks, and the tick the
-- recorder never saw is spacing rather than being absorbed.
local b = axis({ 10, 11, 12 }, { 5, 7, 9 })
log(("# turbo       offs %s  widths %s  total %d"):format(offs(b), widths(b), b.total))
Dev.check(run, widths(b) == "1,2,2",
  "a sample covering two ticks is two cells wide")
Dev.check(run, offs(b) == "0,1,3",
  "and the one after it starts two ticks later, not one")
Dev.check(run, b.total == 5,
  ("three samples span five ticks, not three (%d)"):format(b.total))

-- THE WRAP. The tick counter is a BYTE (0xFF8081), so it rolls over roughly
-- every four seconds. If the rollover were read as a huge delta it would be
-- classified as a seam and the strip would show a clock break four times a
-- minute, in the middle of ordinary play.
local c = axis({ 10, 11, 12, 13 }, { 254, 255, 0, 1 })
log(("# byte wrap   offs %s  widths %s  seams %s"):format(offs(c), widths(c), seams(c)))
Dev.check(run, seams(c) == "0,0,0,0",
  "the tick counter wrapping past 255 is NOT a seam")
Dev.check(run, widths(c) == "1,1,1,1", "and is spaced as the one tick it is")

-- THE SEAM. A rewind seek or a savestate load moves the machine while the
-- recorder's clock carries on, so the elapsed time across that sample is not
-- real and cannot be used as a width.
local d = axis({ 10, 11, 12 }, { 5, 6, 200 })
log(("# seam        offs %s  widths %s  seams %s"):format(offs(d), widths(d), seams(d)))
Dev.check(run, seams(d) == "0,0,1", "a tick delta frameskip cannot explain is a seam")
Dev.check(run, widths(d) == "1,1,1", "and it gets ONE cell, not a 194-tick gap")

-- --------------------------------------------------------------- panelaxis --

local function pax(span, cursor, proj)
  local x = vsav.panelaxis(span, cursor, proj)
  return x.total, x.cursor
end

-- THE LIVE VIEW. No recording, no playhead: the axis is the longest projection
-- on screen, which is what stops a 20-tick block being drawn the same width as
-- a 48-tick knockdown beside it.
local t, cur = pax(0, 0, 48)
Dev.check(run, t == 48 and cur == 0,
  ("live: the axis IS the projection (total %d, cursor %d)"):format(t, cur))

-- A PROJECTION THAT FITS. The playhead sits mid-recording and the chain lands
-- on ticks that are already recorded, so the axis must NOT grow -- the whole
-- point is that the prediction overlays its own outcome.
t, cur = pax(300, 150, 48)
Dev.check(run, t == 300 and cur == 150,
  ("a projection inside the recording does not stretch the axis (%d)"):format(t))

-- A PROJECTION THAT RUNS PAST THE END. At the live edge there is nothing
-- recorded to the right, so the axis grows to hold the chain instead of
-- clipping it away where nobody can see it was clipped.
t, cur = pax(300, 290, 48)
Dev.check(run, t == 338 and cur == 290,
  ("past the end, the axis grows to fit (%d, expected 338)"):format(t))

-- NOTHING TO DRAW still needs a divisor. Every call site divides by `total`.
t, cur = pax(0, 0, 0)
Dev.check(run, t == 1 and cur == 0,
  ("an empty axis is one tick wide, never zero (%d)"):format(t))

-- A PLAYHEAD CANNOT SIT OUTSIDE THE RECORDING IT INDEXES. Clamped, because the
-- alternative is a projection anchored off the right edge with no clue why.
t, cur = pax(100, 999, 10)
Dev.check(run, cur == 100 and t == 110,
  ("a cursor past the end is clamped to it (cursor %d, total %d)"):format(cur, t))

-- Negatives are a caller bug. They must not become negative widths, which draw
-- as bars growing leftwards out of the panel.
t, cur = pax(-5, -5, -5)
Dev.check(run, t == 1 and cur == 0,
  ("negatives clamp rather than inverting the axis (%d, %d)"):format(t, cur))

-- THE TWO RULES MEET HERE, and this is the claim the panel makes on screen: the
-- strip's own elapsed ticks are the LEFT part of the shared axis, at the same
-- scale. Feed a real turbo window through both and check the strip still ends
-- where its own total says, with the projection beyond it.
local strip = axis({ 10, 11, 12 }, { 5, 7, 9 })     -- 3 samples, 5 ticks
t, cur = pax(strip.total, strip.spans[3].off, 20)
log(("# joined      strip total %d, cursor %d, axis total %d")
  :format(strip.total, strip.spans[3].off, t))
Dev.check(run, cur == 3 and t == 23,
  ("the last sample sits at tick 3 and the axis runs to 23 (%d, %d)"):format(cur, t))
Dev.check(run, t > strip.total,
  "the axis reaches past the recording, so the projection has somewhere to go")

Dev.finish(run)
