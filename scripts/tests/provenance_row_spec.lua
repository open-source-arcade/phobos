--[[
  Spec for scripts/ui/provenance-row.lua -- the rule behind the "Input
  Provenance" developer view (fbneo-rr
  src/intf/video/win32/input_provenance_panel.cpp, tab "Input Provenance").

  WHY EVERY DECISION IS TESTED HERE. The panel is drawn by C++ in a window this
  suite cannot open, and no probe can read what it drew, so a verdict or
  formatting bug there is invisible to every automated check in either repo.
  The same argument margin_layout_spec.lua makes: push the decision into a pure
  module, test it with literals, and leave the renderer with nothing but
  rectangles and colours.

  THE ASSERTION THAT CARRIES THE MOST WEIGHT is absent_is_not_idle(). A
  provenance view whose lanes are silently identical passes every check by
  saying nothing, and a view that renders "this lane had no sample" the same as
  "this lane sampled a neutral frame" is the same failure wearing a costume:
  both look like a healthy green row. So the two are asserted to differ in
  TEXT, in MARKER and in VERDICT, not merely in colour -- colour is not a thing
  a spec can see, and neither is it a thing a screenshot proves.

  MADE TO FAIL, ON PURPOSE. The last two tests are gate 5: one drives the
  divergence counter to zero on lanes that agree and to a known non-zero on
  lanes that do not, so a counter wired to a constant cannot pass both; the
  other feeds a row that is BOTH short a lane and divergent, so a verdict that
  collapsed the three codes into two would report the wrong one.
]]

local H = require("harness")
local P = require("scripts.ui.provenance-row")

local A = H.assert

local LANES = { 'human', 'engine' }

-- A lane entry. `frame` defaults to the row's frame, i.e. "this lane sampled
-- this frame"; pass an older one to model a lane that did not.
local function entry(frame, dir, ...)
  local buttons = {}
  for _, name in ipairs({ ... }) do
    for i, b in ipairs(P.BUTTON_NAMES) do
      if b == name then buttons[i] = true end
    end
  end
  return { frame = frame, direction = dir, buttons = buttons }
end

local function row(frame, ...)
  return { frame = frame, lanes = { ... } }
end

-- ---------------------------------------------------------------------
-- Cell text: what a lane's reading looks like
-- ---------------------------------------------------------------------

H.test("cell text is the numpad direction and the held buttons", function()
  local r = row(100, entry(100, 6, 'HP'), entry(100, 6, 'HP'))
  local built = P.build(r, LANES, 2)
  A.eq(built.cells[1].text, "6 HP", "base cell")
  A.eq(built.cells[2].text, "6 HP", "second lane cell")
end)

H.test("several held buttons keep the LP MP HP LK MK HK order", function()
  local r = row(1, entry(1, 5, 'HK', 'LP', 'MP'), entry(1, 5, 'HK', 'LP', 'MP'))
  A.eq(P.build(r, LANES, 2).cells[1].text, "5 LP+MP+HK")
end)

H.test("a frame with nothing held reads '5 -', not blank", function()
  local r = row(7, entry(7, 5), entry(7, 5))
  A.eq(P.build(r, LANES, 2).cells[1].text, "5 -")
end)

H.test("a direction outside 1..9 is '?' rather than printed as a direction",
function()
  A.eq(P.dir_text(0), "?", "0")
  A.eq(P.dir_text(10), "?", "10")
  A.eq(P.dir_text(nil), "?", "nil")
  A.eq(P.dir_text(4.5), "?", "not an integer")
  A.eq(P.dir_text(4), "4", "a real direction still prints")
end)

-- ---------------------------------------------------------------------
-- Agreement
-- ---------------------------------------------------------------------

H.test("identical lanes are OK, with no marker on any cell", function()
  local built = P.build(row(3, entry(3, 6, 'LP'), entry(3, 6, 'LP')), LANES, 2)
  A.eq(built.verdict.code, P.AGREE, "code")
  A.eq(built.verdict.label, "OK", "label")
  A.eq(built.verdict.detail, "", "detail")
  A.eq(#built.verdict.diverged, 0, "diverged lanes")
  A.eq(built.cells[2].marker, "", "an agreeing cell carries no marker")
end)

-- ---------------------------------------------------------------------
-- Divergence, and NAMING it
-- ---------------------------------------------------------------------

H.test("a lane that adds a button is DIFF and says which button", function()
  local built = P.build(row(9, entry(9, 5), entry(9, 5, 'HP')), LANES, 2)
  A.eq(built.verdict.code, P.DIVERGE, "code")
  A.eq(built.verdict.label, "DIFF", "label")
  A.same(built.verdict.diverged, { 'engine' }, "which lane")
  A.eq(built.verdict.detail, "engine: +HP", "detail names the lane and the change")
  A.eq(built.cells[2].marker, "!", "a diverging cell is marked, not only coloured")
end)

H.test("a lane that drops a button reports it as a removal", function()
  local built = P.build(row(9, entry(9, 5, 'LK'), entry(9, 5)), LANES, 2)
  A.eq(built.verdict.detail, "engine: -LK")
end)

H.test("a direction change reads 'dir a>b' and comes before the buttons",
function()
  local built = P.build(row(9, entry(9, 5, 'LK'), entry(9, 6, 'HP')), LANES, 2)
  A.eq(built.verdict.detail, "engine: dir 5>6, +HP, -LK")
end)

H.test("the base lane is never itself a divergence", function()
  local built = P.build(row(9, entry(9, 5), entry(9, 5, 'HP')), LANES, 2)
  A.eq(built.cells[1].state, P.CELL_BASE, "lane 1 state")
  A.eq(built.cells[1].marker, "", "lane 1 marker")
end)

-- ---------------------------------------------------------------------
-- Absence -- the one that stops this view lying
-- ---------------------------------------------------------------------

H.test("absent_is_not_idle: a lane with no sample differs from a neutral one "
    .. "in text, marker and verdict", function()
  -- Same row number, but the engine lane's entry is stamped with an older
  -- frame: that is a stale live value, i.e. this lane did not sample this
  -- frame. Compare it against a lane that DID sample and found nothing held.
  local absent = P.build(row(50, entry(50, 5), entry(49, 5)), LANES, 2)
  local idle   = P.build(row(50, entry(50, 5), entry(50, 5)), LANES, 2)

  A.ok(absent.cells[2].text ~= idle.cells[2].text,
    "absent and idle must not print the same text (got '"
    .. absent.cells[2].text .. "' for both)")
  A.eq(absent.cells[2].text, P.ABSENT_TEXT, "absent text")
  A.eq(idle.cells[2].text, "5 -", "idle text")

  A.eq(absent.cells[2].marker, "?", "absent marker")
  A.eq(idle.cells[2].marker, "", "idle marker")

  A.eq(absent.verdict.code, P.INCOMPLETE, "absent verdict")
  A.eq(idle.verdict.code, P.AGREE, "idle verdict")
  A.eq(absent.verdict.label, "GAP", "absent label")
  A.eq(absent.verdict.detail, "engine: no sample", "absent detail")
end)

H.test("a missing sample is not counted as a disagreement", function()
  local s = P.summary({ row(50, entry(50, 5), entry(49, 5, 'HP')) }, LANES, 2)
  A.eq(s.diverge, 0, "a lane that did not sample cannot have disagreed")
  A.eq(s.gap, 1, "it is a gap")
  A.eq(s.by_lane.engine.gap, 1, "attributed to the lane that was missing")
  A.eq(s.by_lane.engine.diverge, 0, "and not to the divergence count")
end)

H.test("a lane the row has no entry for at all is a column of 'no sample'",
function()
  -- lane_count 3 over a two-lane row: a lane that stopped capturing must show
  -- as a column, not vanish from the table.
  local built = P.build(row(4, entry(4, 5), entry(4, 5)),
                        { 'human', 'engine', 'movie' }, 3)
  A.eq(#built.cells, 3, "one cell per lane, not per present lane")
  A.eq(built.cells[3].text, P.ABSENT_TEXT, "the missing lane's cell")
  A.eq(built.cells[3].lane, "movie", "and it is named")
  A.eq(built.verdict.code, P.INCOMPLETE)
end)

H.test("when the BASE lane is missing, a present lane is uncompared -- neither "
    .. "agreeing nor disagreeing", function()
  local built = P.build(row(60, entry(59, 5), entry(60, 6, 'HP')), LANES, 2)
  A.eq(built.cells[1].state, P.CELL_ABSENT, "the base lane itself")
  A.eq(built.cells[2].state, P.CELL_UNCOMPARED, "the lane that did sample")
  A.eq(built.cells[2].text, "6 HP", "its value is still shown")
  A.eq(built.verdict.code, P.INCOMPLETE, "verdict")
  local s = P.summary({ row(60, entry(59, 5), entry(60, 6, 'HP')) }, LANES, 2)
  A.eq(s.diverge, 0, "nothing may be counted as a disagreement here")
  A.eq(s.by_lane.engine.gap, 0, "and the engine lane was not the missing one")
end)

-- ---------------------------------------------------------------------
-- x N -- a list of lanes, never a pair
-- ---------------------------------------------------------------------

H.test("three lanes: the middle one agrees, the last diverges, and both are "
    .. "named individually", function()
  local three = { 'human', 'script', 'engine' }
  local r = { frame = 12, lanes = {
    entry(12, 5),
    entry(12, 5),
    entry(12, 5, 'MK'),
  } }
  local built = P.build(r, three, 3)
  A.eq(#built.cells, 3, "cells")
  A.eq(built.cells[2].state, P.CELL_AGREE, "lua lane")
  A.eq(built.cells[3].state, P.CELL_DIVERGE, "engine lane")
  A.same(built.verdict.diverged, { 'engine' }, "only the one that changed")
  A.eq(built.verdict.detail, "engine: +MK")
end)

H.test("two lanes diverging are both named, in lane order", function()
  local three = { 'human', 'script', 'engine' }
  local r = { frame = 12, lanes = {
    entry(12, 5),
    entry(12, 4),
    entry(12, 5, 'MK'),
  } }
  local built = P.build(r, three, 3)
  A.same(built.verdict.diverged, { 'script', 'engine' })
  A.eq(built.verdict.detail, "script: dir 5>4; engine: +MK")
end)

H.test("a lane with no name falls back to a positional one rather than nil",
function()
  local built = P.build(row(1, entry(1, 5), entry(1, 5, 'LP')), { 'human' }, 2)
  A.eq(built.cells[2].lane, "lane2")
  A.eq(built.verdict.detail, "lane2: +LP")
end)

-- ---------------------------------------------------------------------
-- The counter
-- ---------------------------------------------------------------------

H.test("summary counts frames, agreements, divergences and gaps separately",
function()
  local rows = {
    row(1, entry(1, 5), entry(1, 5)),               -- agree
    row(2, entry(2, 5), entry(2, 5, 'HP')),         -- diverge
    row(3, entry(3, 5), entry(3, 5, 'HP')),         -- diverge
    row(4, entry(4, 5), entry(3, 5)),               -- gap
  }
  local s = P.summary(rows, LANES, 2)
  A.eq(s.frames, 4, "frames")
  A.eq(s.agree, 1, "agree")
  A.eq(s.diverge, 2, "diverge")
  A.eq(s.gap, 1, "gap")
  A.eq(s.by_lane.engine.diverge, 2, "per-lane divergence")
  A.eq(s.by_lane.engine.gap, 1, "per-lane gap")
  A.eq(s.by_lane.human.diverge, 0, "the base lane never disagrees with itself")
end)

-- GATE 5, made to fail once: a counter wired to a constant passes exactly one
-- of these two. Both are asserted in one test so neither can be deleted
-- without the other noticing.
H.test("the divergence counter can be BOTH zero and non-zero -- a constant "
    .. "cannot satisfy both halves", function()
  local agreeing = {}
  local differing = {}
  for f = 1, 10 do
    agreeing[f]  = row(f, entry(f, 5, 'LP'), entry(f, 5, 'LP'))
    differing[f] = row(f, entry(f, 5, 'LP'), entry(f, 5, 'LP', 'HK'))
  end
  A.eq(P.summary(agreeing, LANES, 2).diverge, 0,
    "ten identical frames must count ZERO divergences")
  A.eq(P.summary(differing, LANES, 2).diverge, 10,
    "ten changed frames must count TEN")
end)

H.test("a row that is both short a lane AND divergent reports GAP, and still "
    .. "names the divergence", function()
  local three = { 'human', 'script', 'engine' }
  local r = { frame = 20, lanes = {
    entry(20, 5),
    entry(19, 5),          -- did not sample
    entry(20, 5, 'HP'),    -- and this one changed
  } }
  local built = P.build(r, three, 3)
  A.eq(built.verdict.code, P.INCOMPLETE,
    "a missing sample outranks a divergence for the frame's verdict")
  A.eq(built.verdict.label, "GAP")
  A.same(built.verdict.diverged, { 'engine' }, "the divergence is still recorded")
  A.same(built.verdict.absent, { 'script' }, "and so is the gap")
  A.eq(built.verdict.detail, "script: no sample; engine: +HP",
    "both facts survive into the text -- one must not swallow the other")
end)

-- THE BUG THAT HIT THE C++ MIRROR, WRITTEN DOWN AS A TEST.
--
-- The panel's fixtures were built by a two-argument helper that filled lanes 0
-- and 1 and left the rest of the array zeroed. When INPUT_LANE_COUNT went 2 ->
-- 3 (the applied lane), every fixture silently grew a lane stamped frame 0 --
-- which is UNSAMPLED -- so nine assertions broke at once and the self-test sat
-- at 16/25 until somebody photographed the panel.
--
-- This module never had that bug, because it is handed a lane count instead of
-- assuming one. The test pins that difference rather than trusting it: the same
-- row read at two lane counts must give two different verdicts, and the extra
-- lane must be a GAP rather than quietly agreeing with nothing.
H.test("a two-lane row evaluated at three lanes is a GAP, not an agreement",
function()
  local r = row(5, entry(5, 5, 'LP'), entry(5, 5, 'LP'))
  local names = { 'human', 'script', 'engine' }

  A.eq(P.build(r, names, 2).verdict.code, P.AGREE,
    "at the lane count it was built for, it agrees")

  local wider = P.build(r, names, 3)
  A.eq(wider.verdict.code, P.INCOMPLETE,
    "a lane the row has no entry for must not read as agreement")
  A.eq(wider.cells[3].text, P.ABSENT_TEXT, "the new lane says 'no sample'")
  A.eq(wider.verdict.detail, "engine: no sample",
    "and it is named, so the reason is legible rather than a bare colour")
end)
