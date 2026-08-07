--[[
  provenance-row -- the RULE behind the "Input Provenance" developer view:
  given one frame's reading of the driver inputs at every LANE, what does the
  row say, and did the lanes agree?

  WHAT A LANE IS. Between the pad and the emulated machine there are several
  writers -- FBA_LuaReadJoypad (`joypad.set`), MacroUpdate, movie replay -- and
  when they disagree with the human the loser is silent. A lane is a NAMED
  POINT IN THE FRAME at which the driver bytes were read (fbneo-rr's
  src/burner/input_history_data.h, `enum InputLane`). Two exist today:

    human    after GetInput(true), before any writer -- what the hands did
    script   after joypad.set, before the spec ring applies
    engine   after SpecInputApply -- what the CPU actually ran

  THERE WERE TWO WHEN THIS WAS WRITTEN, AND THE THIRD ARRIVING IS THE POINT.
  `engine` used to mean "after joypad.set and the macro layer", which was true
  only of the half that WRITES BYTES: the macro layer stages a control block
  into the spec ring and nothing lands until SpecInputApply, so macro playback
  was invisible to both lanes. Splitting it into `script` and `engine` fixed
  that, and this module needed no change -- everything here loops over the
  lane list it is handed. That is the property to preserve; the C++ mirror's
  fixtures did NOT have it and broke silently the day the lane landed.

  A LIST, NOT A PAIR. The user's shape for this view is

      Frame : Player input : Engine Transform x N : Engine Output

  and the `x N` is the load-bearing part. Everything here loops over
  `#row.lanes`, so a third lane ("after Lua, before macro") is one more entry
  in the capture and zero changes here. Nothing may hardcode "the other lane".

  WHY THE RULE LIVES IN LUA. The panel is drawn by C++ in a window this suite
  cannot open, and the second window renders blank headless -- so a verdict or
  formatting bug there is not catchable by any test. Same argument, and the
  same seam, as scripts/ui/margin-layout.lua: the decision lives here where it
  has a spec, and the renderer mirrors it because it has to draw at render
  time. src/intf/video/win32/input_provenance_panel.cpp carries the mirror and
  a static-init self-test over the same cases as this module's spec.

  THREE VERDICTS, NOT TWO, and the third is the whole reason this file is
  careful. A lane that has NO SAMPLE for a frame and a lane that sampled "the
  player pressed nothing" are completely different facts:

    agree       every lane sampled this frame, and they all match lane 1
    diverge     every lane sampled it, and at least one differs from lane 1
    incomplete  at least one lane has no sample for this frame at all

  Rendering `incomplete` as either of the other two is the single easiest way
  for this view to lie: "they agreed" over a missing sample is a claim nobody
  measured, and "they disagreed" over one is a disagreement that never
  happened. `InputHistoryCaptureLane` already refuses to count that as a
  disagreement for the same reason -- this module is the display half of it.

  A DIVERGENCE IS NOT A DEFECT. During macro playback or a scripted drive the
  lanes are SUPPOSED to differ -- that is what an input writer IS. The count is
  a fact about how much the engine changed the human's input, not an error
  count, and the panel says so.

  COLOUR IS NEVER THE ONLY CUE. Every verdict carries a `label` ("OK" / "DIFF"
  / "GAP") and every cell a `marker` ("", "!", "?"), so the row reads the same
  in a screenshot, in a log, and to someone who cannot tell the two greens
  apart. Same lesson as the button icons in macro_editor_panel.cpp:58-61.

  Presence rule, stated once: a lane sampled a frame IFF its entry exists and
  its `frame` equals the row's `frame`. The capture stamps every lane with the
  same SpecConfirmedFrame(), so an entry carrying any other frame is a stale
  live value left over from an earlier frame, i.e. this lane did not sample
  this one.

  ROW SHAPE (mirrors InputProvRow):

    { frame = 4211,
      lanes = { { frame = 4211, direction = 6, buttons = { false, false, true,
                                                           false, false, false } },
                { frame = 4211, direction = 5, buttons = {} } } }

  `direction` is 1-9 numpad notation, 5 = neutral. `buttons` is LP MP HP LK MK
  HK in that fixed order; a missing entry is "not pressed".

  Specced in scripts/tests/provenance_row_spec.lua -- run with
  `lua scripts/tests/run.lua`.
]]

local Prov = {}

-- LP MP HP LK MK HK, the order input_history_data.h's InputHistoryEntry uses.
Prov.BUTTON_NAMES = { 'LP', 'MP', 'HP', 'LK', 'MK', 'HK' }

-- Verdict codes. Strings rather than numbers so a failing assertion in the
-- spec, and a line in a log, both say what happened without a lookup table.
Prov.AGREE      = 'agree'
Prov.DIVERGE    = 'diverge'
Prov.INCOMPLETE = 'incomplete'

-- The non-colour cue for each verdict, and for each cell state. Three
-- characters at most: the panel draws them ahead of the text so a row is
-- classifiable from its left edge while scrolling.
Prov.VERDICT_LABEL = {
  [Prov.AGREE]      = 'OK',
  [Prov.DIVERGE]    = 'DIFF',
  [Prov.INCOMPLETE] = 'GAP',
}

Prov.CELL_BASE    = 'base'      -- lane 1: what everything else is measured against
Prov.CELL_AGREE   = 'agree'
Prov.CELL_DIVERGE = 'diverge'
Prov.CELL_ABSENT  = 'absent'
-- This lane sampled the frame but lane 1 did not, so there is nothing to
-- compare it against. It is NOT absent (it has a value, and the value is
-- shown) and it is NOT agreement (nothing agreed with anything). Folding it
-- into either would be inventing a measurement.
Prov.CELL_UNCOMPARED = 'uncompared'

Prov.CELL_MARKER = {
  [Prov.CELL_BASE]       = '',
  [Prov.CELL_AGREE]      = '',
  [Prov.CELL_DIVERGE]    = '!',
  [Prov.CELL_ABSENT]     = '?',
  [Prov.CELL_UNCOMPARED] = '?',
}

-- What an absent cell says. WORDS, not a punctuation glyph, and deliberately
-- nothing that could be read as an input: "pressed nothing" is `5 -`, and if
-- absence rendered as any arrangement of dashes the two would be one pixel
-- apart in meaning and identical on screen.
Prov.ABSENT_TEXT = 'no sample'

-- Neutral direction, and what an idle frame's button field says.
Prov.NEUTRAL_DIR = 5
Prov.NO_BUTTONS  = '-'

local function is_pressed(entry, i)
  local b = entry.buttons
  return type(b) == 'table' and b[i] == true
end

-- Numpad digit, or '?' for anything outside 1..9. An out-of-range direction is
-- a corrupt sample, and printing the raw number would let it pass as a
-- direction that exists.
function Prov.dir_text(d)
  if type(d) ~= 'number' or d < 1 or d > 9 or d ~= math.floor(d) then return '?' end
  return tostring(d)
end

-- 'HP+LK', or '-' when nothing is held.
function Prov.buttons_text(entry)
  local held = {}
  for i = 1, #Prov.BUTTON_NAMES do
    if is_pressed(entry, i) then held[#held + 1] = Prov.BUTTON_NAMES[i] end
  end
  if #held == 0 then return Prov.NO_BUTTONS end
  return table.concat(held, '+')
end

-- Did `lane_index` sample `row.frame`? See the presence rule in the header.
function Prov.sampled(row, lane_index)
  local e = row and row.lanes and row.lanes[lane_index]
  if type(e) ~= 'table' then return false end
  return e.frame == row.frame
end

-- Do two entries hold the same input? Direction and the six buttons only --
-- the same comparison EntriesEqual() makes on the C++ side, and for the same
-- reason it excludes `frame`: this asks "is the input the same", not "is it
-- the same sample".
function Prov.entries_equal(a, b)
  if type(a) ~= 'table' or type(b) ~= 'table' then return false end
  if Prov.dir_text(a.direction) ~= Prov.dir_text(b.direction) then return false end
  for i = 1, #Prov.BUTTON_NAMES do
    if is_pressed(a, i) ~= is_pressed(b, i) then return false end
  end
  return true
end

-- What one lane changed, relative to the base lane: 'dir 5>6, +HP, -LK'.
-- Returns '' when they hold the same input.
--
-- NAMED, NOT JUST COLOURED. "red" alone sends the reader back to guessing
-- which of seven fields moved; this is the line that makes the panel worth
-- opening instead of a diff you do by eye.
function Prov.delta_text(base, other)
  if type(base) ~= 'table' or type(other) ~= 'table' then return '' end
  local parts = {}
  local bd, od = Prov.dir_text(base.direction), Prov.dir_text(other.direction)
  if bd ~= od then parts[#parts + 1] = 'dir ' .. bd .. '>' .. od end
  for i = 1, #Prov.BUTTON_NAMES do
    local was, now = is_pressed(base, i), is_pressed(other, i)
    if was ~= now then
      parts[#parts + 1] = (now and '+' or '-') .. Prov.BUTTON_NAMES[i]
    end
  end
  return table.concat(parts, ', ')
end

-- The name to print for lane `i`. `lane_names` comes from the capture side
-- (InputLaneName), so a lane added there names itself here; the fallback
-- exists so a build whose name list is shorter than its lane count still
-- renders a row rather than a nil.
function Prov.lane_name(lane_names, i)
  local n = lane_names and lane_names[i]
  if type(n) == 'string' and n ~= '' then return n end
  return 'lane' .. tostring(i)
end

-- One cell: what to print for lane `i` on this row, and how it relates to the
-- base lane.
function Prov.cell(row, lane_index, base_present)
  if not Prov.sampled(row, lane_index) then
    return { state = Prov.CELL_ABSENT,
             marker = Prov.CELL_MARKER[Prov.CELL_ABSENT],
             text = Prov.ABSENT_TEXT }
  end
  local e = row.lanes[lane_index]
  local text = Prov.dir_text(e.direction) .. ' ' .. Prov.buttons_text(e)
  local state
  if lane_index == 1 then
    state = Prov.CELL_BASE
  elseif not base_present then
    -- The base lane did not sample this frame, so nothing here can be called
    -- agreement or disagreement. Rendering it as either would be a claim
    -- nobody measured.
    state = Prov.CELL_UNCOMPARED
  elseif Prov.entries_equal(row.lanes[1], e) then
    state = Prov.CELL_AGREE
  else
    state = Prov.CELL_DIVERGE
  end
  return { state = state, marker = Prov.CELL_MARKER[state] or '', text = text }
end

-- The whole row, ready to draw: one cell per lane, plus the verdict.
--
-- `lane_count` is passed rather than derived from `#row.lanes` so a lane that
-- is absent on EVERY row of a burst still gets a column -- a lane that stopped
-- capturing must show as a column of "no sample", not vanish from the table.
function Prov.build(row, lane_names, lane_count)
  local n = lane_count or (row.lanes and #row.lanes) or 0
  local base_present = Prov.sampled(row, 1)

  local cells, diverged, absent = {}, {}, {}
  for i = 1, n do
    local c = Prov.cell(row, i, base_present)
    c.lane = Prov.lane_name(lane_names, i)
    if c.state == Prov.CELL_ABSENT then
      absent[#absent + 1] = c.lane
    elseif c.state == Prov.CELL_DIVERGE then
      diverged[#diverged + 1] = c.lane
      c.delta = Prov.delta_text(row.lanes[1], row.lanes[i])
    end
    cells[#cells + 1] = c
  end

  -- INCOMPLETE WINS. A row missing a sample cannot honestly claim either of
  -- the other two verdicts for the frame as a whole, even if the lanes that
  -- DID sample it agreed -- so the detail below still names both.
  local code = Prov.AGREE
  if #absent > 0 then code = Prov.INCOMPLETE
  elseif #diverged > 0 then code = Prov.DIVERGE end

  local detail = {}
  for _, c in ipairs(cells) do
    if c.state == Prov.CELL_ABSENT then
      detail[#detail + 1] = c.lane .. ': ' .. Prov.ABSENT_TEXT
    elseif c.state == Prov.CELL_DIVERGE then
      local d = c.delta
      detail[#detail + 1] = c.lane .. ': ' .. ((d ~= '' and d) or 'differs')
    end
  end

  return {
    frame = row.frame,
    cells = cells,
    verdict = {
      code = code,
      label = Prov.VERDICT_LABEL[code],
      diverged = diverged,
      absent = absent,
      detail = table.concat(detail, '; '),
    },
  }
end

-- Totals over a run of rows. The counter the user asked for is
-- `summary.diverge`; `gap` is beside it rather than folded into it, because
-- "the lanes differed" and "a lane was not there" are the two facts this view
-- exists to keep apart, and one counter for both would hide the worse one.
--
-- `by_lane` is what turns the counter into a lead: a number alone says
-- something happened, a per-lane breakdown says where to look.
function Prov.summary(rows, lane_names, lane_count)
  local s = { frames = 0, agree = 0, diverge = 0, gap = 0, by_lane = {} }
  for _, row in ipairs(rows or {}) do
    local built = Prov.build(row, lane_names, lane_count)
    s.frames = s.frames + 1
    if built.verdict.code == Prov.AGREE then s.agree = s.agree + 1
    elseif built.verdict.code == Prov.DIVERGE then s.diverge = s.diverge + 1
    else s.gap = s.gap + 1 end
    for _, c in ipairs(built.cells) do
      local b = s.by_lane[c.lane] or { diverge = 0, gap = 0 }
      if c.state == Prov.CELL_DIVERGE then b.diverge = b.diverge + 1
      elseif c.state == Prov.CELL_ABSENT then b.gap = b.gap + 1 end
      s.by_lane[c.lane] = b
    end
  end
  return s
end

return Prov
