--[[
  Spec for scripts/ui/transport-rows.lua -- the tape deck's row list.

    lua scripts/tests/run.lua

  PASS: the whole suite green, including the 47 `deck-rows:` cases.

  WHAT IS AT RISK, in the order it would hurt:

  1. THE FALSE CURSOR. The list points at a row and says the machine is there.
     If the frame join is wrong -- and its predecessor ("row r is ring index
     base + r") was wrong for five days without a single red test -- the deck
     confidently indicts the wrong frame of a take. The join is driven here in
     BOTH clock regimes, including one where the two counters disagree, which
     is the case that separates `MacroTake.base_cframe_of` from the naive
     `ring.current - macro.base_frame()`.
  2. ABSENCE READING AS A CLAIM. Four different nothings -- no binding, no
     take, a row the document lost, and a machine that is nowhere near the take
     -- must produce four different lines. Collapsing any two of them is this
     repo's recurring defect, and each pair is asserted distinct by TEXT rather
     than by "it produced something".
  3. THE WIDTH. Rows are drawn in a floating ImGui window with the deck's lamps
     above them. A row that changes width shifts every row under it; a line
     wider than the deck's permanent disclosure grows the plate for a caption.
     Every line every state can emit is swept for exact width.
  4. THE SLOT ORDER. A mask that draws MK where the engine injects HP is worse
     than no mask. The letters are derived from `MacroOracle.BUTTONS` and the
     derivation is checked against the C++ order read out of macro_data.h.
  5. OPEN. An open row does not press what it shows -- it declines to answer
     and lets live input through. If the `*` is lost, a scenario's open region
     reads as a plan the take will execute.

  MADE TO FAIL. Eleven perturbations, each applied ALONE to a restored copy of
  the module, run, and restored again. `[MEASURED 2026-08-08]`, control 47/0.
  Counts and case names below are the runner's own output, not a prediction:

     #  perturbation                                    result  case that caught it
     1  `cursor` returns row 0 when there is no take      46/1  no take is not row 0
     2  `read` sets `base_cframe = mb` -- the naive       44/3  the join survives the two
        one-clock rule the frame join replaces                 clocks disagreeing (+2)
     3  a past-the-end playhead clamps to `rows - 1`      46/1  a playhead past the end is
                                                                refused, not clamped
     4  `row_text` pads an unreadable row with ""         45/2  an unreadable row is loud
        instead of "-- UNREADABLE --"                           and keeps its width (+1)
     5  an out-of-range dir clamps to 5                   46/1  a bad direction draws ?
     6  `cell_text` drops the `open` star                 46/1  open is drawn, and only on
                                                                the player it applies to
     7  `STRENGTH` retyped as a literal, LK/MK swapped    46/1  the slot letters come from
                                                                MacroOracle.BUTTONS
     8  `window` centres with `n`, not `n/2`              41/6  the window centres on the
                                                                cursor (+5)
     9  `lines` omits the summary line                    46/1  every state emits a summary
    10  an ABSENT dir draws "?" instead of neutral        46/1  a bad direction draws ?
        -- the real defect this spec found                      and is not clamped
    11  `lines` omits the legend                          46/1  the legend is permanent

  #2 is the one worth reading twice: it is the rule that shipped in the deleted
  Timeline panel and tested clean for five days, and it costs THREE cases here
  because the fixtures drive both clock regimes rather than only game_speed 0.

  #8 is the widest blast radius (6) because a mis-centred window changes which
  rows are on screen, so every case that asserts about a particular row's
  colour fails too -- which is what a window bug really looks like.
]]

local H = require("harness")
local R = require("scripts.ui.transport-rows")
local MO = require("scripts.state.macro-oracle")

local eq, ok = H.assert.eq, H.assert.ok

-- ------------------------------------------------------------- fixtures ----

-- A row in macro.get_row's shape. `b` is a list of 1-based slot indices to
-- press, in MacroOracle.BUTTONS order.
local function row(dir1, b1, dir2, b2, opts)
  opts = opts or {}
  local function side(d, list, open)
    local buttons = {}
    for i = 1, 6 do buttons[i] = false end
    for _, i in ipairs(list or {}) do buttons[i] = true end
    return { dir = d, buttons = buttons, open = open or false }
  end
  return { p1 = side(dir1, b1, opts.p1open), p2 = side(dir2, b2, opts.p2open),
           drawn = (opts.drawn ~= false) }
end

-- A getter over a 0-based document of `n` identical neutral rows.
local function doc(n, override)
  override = override or {}
  return function(i)
    if i < 0 or i >= n then return nil end
    if override[i] ~= nil then
      -- `false` is how a case says "this in-range row is UNREADABLE".
      if override[i] == false then return nil end
      return override[i]
    end
    return row(5, {}, 5, {})
  end
end

-- Every state the list can be asked to draw, for the sweeps.
local function every_state()
  local out = {}
  local function add(t) out[#out + 1] = R.read(t) end
  add{}                                                          -- nothing at all
  add{ binding = true }                                          -- binding, no take
  add{ binding = true, rows = 1 }                                -- a one-row take
  add{ binding = true, rows = 60, playhead = 0, recording = true }
  add{ binding = true, rows = 60, playhead = 30, playing = true }
  add{ binding = true, rows = 60, playhead = 59, playing = true }
  add{ binding = true, rows = 60, playhead = 99 }                -- past the end
  add{ binding = true, rows = 60, playhead = -1,
       cframe = 1000, mframe = 1000, mbase = 940, current = 970 } -- machine inside
  add{ binding = true, rows = 60, playhead = -1,
       cframe = 1000, mframe = 1000, mbase = 940, current = 900 } -- before
  add{ binding = true, rows = 60, playhead = -1,
       cframe = 1000, mframe = 1000, mbase = 940, current = 1200 } -- past
  add{ binding = true, rows = 3600, playhead = 1234, playing = true, mismatch = true }
  add{ binding = true, rows = 9999, playhead = 9998, playing = true }
  return out
end

-- ------------------------------------------------------------ the shape ----

H.test("deck-rows: the slot letters come from MacroOracle.BUTTONS, in order", function()
  -- macro_data.h:37 -- `bool btn[MACRO_PLAYERS][6]; // LP MP HP LK MK HK`.
  -- The letters must be that order's initials, and the divider must fall where
  -- the punches stop.
  eq(#R.STRENGTH, 6, "six slots")
  for i, name in ipairs(MO.BUTTONS) do
    eq(R.STRENGTH[i], name:sub(1, 1),
       "slot " .. i .. " is " .. name .. "'s strength letter")
  end
  eq(R.SPLIT, 3, "the divider falls after the three punches")
end)

H.test("deck-rows: a cell is exactly CELL_CHARS wide, whatever it holds", function()
  local cases = {
    { dir = 5, buttons = {}, open = false },
    { dir = 1, buttons = { true, true, true, true, true, true }, open = true },
    { dir = 9, buttons = { false, false, false, false, false, true }, open = false },
    { },                                     -- everything absent
    { dir = 0 }, { dir = 12 }, { dir = 4.5 },  -- malformed directions
  }
  for _, c in ipairs(cases) do
    eq(#R.cell_text(c), R.CELL_CHARS, "cell width for dir=" .. tostring(c.dir))
  end
end)

H.test("deck-rows: a pressed slot shows its strength letter, an unpressed one a dot",
function()
  -- MP and HK, which is slots 2 and 6.
  local c = R.cell_text{ dir = 6, buttons = { false, true, false, false, false, true } }
  eq(c, " 6 .M.|..H", "MP and HK, in slot order, with the punch/kick divider")
end)

H.test("deck-rows: a bad direction draws ? and is not clamped to neutral", function()
  -- 5 IS A REAL DIRECTION. A malformed row that drew as 5 would be
  -- indistinguishable from a row that really is neutral, which is the exact
  -- shape of "absence reading as a claim".
  ok(R.cell_text{ dir = 0 }:find("?", 1, true) ~= nil, "dir 0 draws ?")
  ok(R.cell_text{ dir = 12 }:find("?", 1, true) ~= nil, "dir 12 draws ?")
  ok(R.cell_text{ dir = 5 }:find("?", 1, true) == nil, "a real neutral does NOT draw ?")
  eq(R.cell_text{ dir = 5 }, R.cell_text{}, "absent dir defaults to neutral, per readRow")
end)

H.test("deck-rows: open is drawn, and only on the player it applies to", function()
  local a = R.cell_text{ dir = 5, buttons = {}, open = true }
  local b = R.cell_text{ dir = 5, buttons = {}, open = false }
  eq(a:sub(1, 1), "*", "an open cell is starred")
  eq(b:sub(1, 1), " ", "a closed cell is not")
  eq(#a, #b, "the star does not change the width")
end)

H.test("deck-rows: a row is exactly LINE_CHARS wide, readable or not", function()
  local cases = {
    row(5, {}, 5, {}),
    row(1, { 1, 2, 3, 4, 5, 6 }, 9, { 1 }, { p1open = true, p2open = true, drawn = false }),
    {},                                        -- an empty table is a legal partial row
    nil,                                       -- unreadable
  }
  for i = 1, 4 do
    for _, idx in ipairs({ 0, 7, 999, 3599 }) do
      eq(#R.row_text(cases[i], idx, 7), R.LINE_CHARS,
         "row width, case " .. i .. " at index " .. idx)
    end
  end
end)

H.test("deck-rows: an unreadable row is loud and keeps its width", function()
  local t = R.row_text(nil, 12, nil)
  ok(t:find("UNREADABLE", 1, true) ~= nil, "it says so: " .. t)
  eq(#t, R.LINE_CHARS, "and it is still a full-width line")
  -- THE CHECK CAN FAIL: a blank of the right width would pass the width case
  -- above on its own, so the wording is asserted separately.
  ok(t:find("%S") ~= nil, "an unreadable row is not drawn as blank space")
end)

H.test("deck-rows: the cursor row is marked and nothing else is", function()
  local marked = R.row_text(row(5, {}, 5, {}), 7, 7)
  local plain  = R.row_text(row(5, {}, 5, {}), 8, 7)
  eq(marked:sub(1, 1), ">", "the cursor row carries the marker")
  eq(plain:sub(1, 1), " ", "a non-cursor row does not")
  eq(#marked, #plain, "the marker does not change the width")
  -- A nil cursor marks NOTHING. A list with no playhead that marked row 0
  -- would be claiming a position it does not have.
  eq(R.row_text(row(5, {}, 5, {}), 0, nil):sub(1, 1), " ",
     "no cursor means no marker anywhere")
end)

H.test("deck-rows: an undrawn frame is flagged, a drawn one is quiet", function()
  local d = R.row_text(row(5, {}, 5, {}, { drawn = true }), 0, nil)
  local u = R.row_text(row(5, {}, 5, {}, { drawn = false }), 0, nil)
  eq(u:sub(-1), "~", "an undrawn frame is flagged")
  eq(d:sub(-1), " ", "a drawn one is not")
  -- readRow leaves `drawn` true when absent, and so must this.
  eq(R.row_text({}, 0, nil):sub(-1), " ", "absent `drawn` means drawn, per readRow")
end)

H.test("deck-rows: the column heads land on their columns", function()
  local line = R.row_text(row(5, {}, 5, {}), 0, nil)
  local h    = R.HEADER
  eq(#h <= #line, true, "the header is not wider than a row")
  eq(h:find("P1", 1, true), 8, "P1 heads the first cell")
  eq(h:find("P2", 1, true), 8 + R.CELL_CHARS + 2, "P2 heads the second cell")
end)

-- --------------------------------------------------------- the cursor -----

H.test("deck-rows: no take is not row 0", function()
  local c = R.cursor(R.read{ binding = true, rows = 0 })
  eq(c.row, nil, "there is no cursor in an empty take")
  eq(c.how, nil, "and no rule claims to have found one")
  ok(c.why:find("no take", 1, true) ~= nil, "and it says why: " .. c.why)
end)

H.test("deck-rows: the playhead wins, and -1 is not a row", function()
  local c = R.cursor(R.read{ binding = true, rows = 60, playhead = 12, playing = true })
  eq(c.row, 12, "the engine's own playhead")
  eq(c.how, "playhead", "reached by the playhead rule")
  -- -1 IS A SENTINEL, not row -1. lua_macro.cpp:261 -- "or -1 when idle".
  local idle = R.read{ binding = true, rows = 60, playhead = -1 }
  eq(idle.playhead, nil, "-1 normalises to nil at read time")
  eq(R.cursor(idle).row, nil, "and produces no cursor")
end)

H.test("deck-rows: a playhead past the end is refused, not clamped", function()
  -- Clamping would point at a REAL row and be wrong about it, which is worse
  -- than pointing at nothing.
  local c = R.cursor(R.read{ binding = true, rows = 60, playhead = 60 })
  eq(c.row, nil, "no cursor")
  ok(c.why:find("past this take", 1, true) ~= nil, "and it names the problem: " .. c.why)
end)

H.test("deck-rows: recording and playing are told apart in the wording", function()
  local rec  = R.cursor(R.read{ binding = true, rows = 60, playhead = 4, recording = true })
  local play = R.cursor(R.read{ binding = true, rows = 60, playhead = 4, playing = true })
  eq(rec.row, play.row, "the same row")
  ok(rec.why ~= play.why, "but not the same claim about it")
  ok(rec.why:find("recording", 1, true) ~= nil, "recording says so")
  ok(play.why:find("playing", 1, true) ~= nil, "playing says so")
end)

H.test("deck-rows: idle, the machine's own position places the cursor", function()
  -- base_cframe = cframe - (mframe - mbase) = 1000 - (1000 - 940) = 940.
  -- current 970 -> row 30.
  local c = R.cursor(R.read{ binding = true, rows = 60, playhead = -1,
                             cframe = 1000, mframe = 1000, mbase = 940, current = 970 })
  eq(c.row, 30, "the machine is 30 frames into the take")
  eq(c.how, "machine", "reached by the machine rule, not the playhead one")
end)

H.test("deck-rows: the join survives the two clocks disagreeing", function()
  -- THE CASE THE NAIVE RULE FAILS. The macro clock (nCurrentFrame) sits 7
  -- frames ahead of the confirmed clock, which is what run-ahead and rollback
  -- re-advance produce. `ring.current - mbase` would say row 37; the frame
  -- join says row 30, because base_cframe absorbs the shift.
  local st = R.read{ binding = true, rows = 60, playhead = -1,
                     cframe = 1000, mframe = 1007, mbase = 947, current = 970 }
  eq(st.base_cframe, 940, "base_cframe = 1000 - (1007 - 947)")
  eq(R.cursor(st).row, 30, "the frame join, not the one-clock subtraction")
  -- And the naive rule really would have differed, so this case is not vacuous.
  ok(970 - 947 ~= 30, "the naive `current - mbase` gives a different answer (23)")
end)

H.test("deck-rows: a shifted macro clock still lands the cursor", function()
  -- The shift the OTHER way: the macro clock 7 frames BEHIND the confirmed
  -- one, so a sign error in base_cframe_of shows up as a cursor 14 rows out
  -- rather than cancelling.
  local st = R.read{ binding = true, rows = 60, playhead = -1,
                     cframe = 1000, mframe = 993, mbase = 933, current = 985 }
  eq(st.base_cframe, 940, "base_cframe = 1000 - (993 - 933)")
  eq(R.cursor(st).row, 45, "985 - 940")
  -- NOT VACUOUS: the naive one-clock subtraction would have said 52.
  ok(985 - 933 ~= 45, "the naive `current - mbase` gives 52, not 45")
end)

H.test("deck-rows: before and past the take are different findings", function()
  local before = R.cursor(R.read{ binding = true, rows = 60, playhead = -1,
                                  cframe = 1000, mframe = 1000, mbase = 940, current = 900 })
  local past   = R.cursor(R.read{ binding = true, rows = 60, playhead = -1,
                                  cframe = 1000, mframe = 1000, mbase = 940, current = 1200 })
  eq(before.row, nil, "no cursor before the take")
  eq(past.row, nil, "no cursor past it")
  ok(before.why ~= past.why, "and the two say different things")
  ok(before.why:find("before", 1, true) ~= nil, before.why)
  ok(past.why:find("past", 1, true) ~= nil, past.why)
end)

H.test("deck-rows: base_frame of -1 does not manufacture a base", function()
  -- macro.base_frame() is -1 "before anything has run". Subtracting it would
  -- give a plausible-looking base one frame past the take.
  local st = R.read{ binding = true, rows = 60, cframe = 1000, mframe = 1000,
                     mbase = -1, current = 1000 }
  eq(st.base_cframe, nil, "no base at all")
  eq(R.cursor(st).row, nil, "and therefore no cursor")
end)

H.test("deck-rows: a missing ring leaves the cursor unfound, not at zero", function()
  local st = R.read{ binding = true, rows = 60, cframe = 1000, mframe = 1000, mbase = 940 }
  eq(st.current, nil, "no ring reading")
  eq(R.cursor(st).row, nil, "and no cursor invented from its absence")
end)

-- --------------------------------------------------------- the window -----

H.test("deck-rows: the window centres on the cursor", function()
  local w = R.window(R.read{ binding = true, rows = 60, playhead = 30, playing = true })
  eq(w.count, R.ROWS_SHOWN, "a full window")
  eq(w.first, 30 - math.floor(R.ROWS_SHOWN / 2), "centred")
  eq(w.last, w.first + R.ROWS_SHOWN - 1, "and contiguous")
  ok(w.cursor.row >= w.first and w.cursor.row <= w.last, "the cursor is inside it")
end)

H.test("deck-rows: the window clamps at the head rather than showing blanks", function()
  local w = R.window(R.read{ binding = true, rows = 60, playhead = 0, recording = true })
  eq(w.first, 0, "it stops at row 0")
  eq(w.count, R.ROWS_SHOWN, "and still shows a full window")
end)

H.test("deck-rows: the window clamps at the tail rather than showing blanks", function()
  local w = R.window(R.read{ binding = true, rows = 60, playhead = 59, playing = true })
  eq(w.last, 59, "it stops at the last row")
  eq(w.first, 60 - R.ROWS_SHOWN, "backing up to keep the window full")
  eq(w.count, R.ROWS_SHOWN, "a full window")
end)

H.test("deck-rows: a take shorter than the window shows all of it and no more",
function()
  for n = 1, R.ROWS_SHOWN do
    local w = R.window(R.read{ binding = true, rows = n, playhead = 0, playing = true })
    eq(w.first, 0, "starts at 0 for a " .. n .. "-row take")
    eq(w.last, n - 1, "ends at the last real row")
    eq(w.count, n, "and shows exactly the rows that exist")
  end
end)

H.test("deck-rows: with no cursor the window sits at the head", function()
  local w = R.window(R.read{ binding = true, rows = 60 })
  eq(w.first, 0, "the head")
  eq(w.cursor.row, nil, "and it is honest that there is no cursor")
end)

H.test("deck-rows: an empty take has an empty window, not a window of nothing",
function()
  local w = R.window(R.read{ binding = true, rows = 0 })
  eq(w.count, 0, "no rows")
  eq(w.last, -1, "and last < first, so no loop body runs")
end)

H.test("deck-rows: the window never leaves the document, over a full sweep", function()
  local n = 0
  for _, st in ipairs(every_state()) do
    local w = R.window(st)
    if w.count > 0 then
      n = n + 1
      ok(w.first >= 0, "first is in range")
      ok(w.last <= w.rows - 1, "last is in range")
      eq(w.count, w.last - w.first + 1, "count agrees with the bounds")
      ok(w.count <= R.ROWS_SHOWN, "never more than the window holds")
    end
  end
  -- NON-VACUITY: a sweep that produced no windows would pass every assertion
  -- above by saying nothing.
  ok(n >= 8, "the sweep produced real windows, not zero: " .. n)
end)

-- ---------------------------------------------------------- the lines -----

H.test("deck-rows: no binding is a different line from no take", function()
  local nobind = R.lines(R.read{ binding = false }, nil)
  local notake = R.lines(R.read{ binding = true, rows = 0 }, doc(0))
  eq(#nobind, 1, "one line for a build that cannot answer")
  eq(nobind[1].kind, "bad", "and it is red -- recording will not fix it")
  ok(nobind[1].text:find("get_row", 1, true) ~= nil, nobind[1].text)
  ok(notake[1].text ~= nobind[1].text, "an empty take says something else")
  eq(notake[1].kind, "dim", "and it is dim -- it is a normal state")
  ok(notake[1].text:find("(o)", 1, true) ~= nil,
     "and it names the key that fixes it: " .. notake[1].text)
end)

H.test("deck-rows: an empty take says so and draws no rows", function()
  local ls = R.lines(R.read{ binding = true, rows = 0 }, doc(0))
  for _, l in ipairs(ls) do
    ok(l.text:find("^%s*>?%s*%d") == nil, "no row line was drawn: " .. l.text)
  end
end)

H.test("deck-rows: the four nothings are four different lines", function()
  local seen = {}
  local function first(ls) return ls[1].text end
  seen[1] = first(R.lines(R.read{ binding = false }, nil))
  seen[2] = first(R.lines(R.read{ binding = true, rows = 0 }, doc(0)))
  -- A machine nowhere near the take, and a playhead past the end: both draw
  -- rows, so their distinguishing line is the summary.
  local w3 = R.window(R.read{ binding = true, rows = 60, cframe = 1000, mframe = 1000,
                              mbase = 940, current = 1200 })
  local w4 = R.window(R.read{ binding = true, rows = 60, playhead = 99 })
  seen[3] = R.cursor_text(w3)
  seen[4] = R.cursor_text(w4)
  for i = 1, 4 do
    for j = i + 1, 4 do
      ok(seen[i] ~= seen[j],
         ("nothing #%d and nothing #%d read the same: %s"):format(i, j, seen[i]))
    end
  end
end)

H.test("deck-rows: an unreadable row inside a take is red, and only that row",
function()
  local ls = R.lines(R.read{ binding = true, rows = 20, playhead = 10, playing = true },
                     doc(20, { [10] = false }))
  local bad, rows_seen = 0, 0
  for _, l in ipairs(ls) do
    if l.text:find("UNREADABLE", 1, true) then bad = bad + 1; eq(l.kind, "bad", "it is red") end
    if l.text:match("^[>%s]%s*%d+%s") then rows_seen = rows_seen + 1 end
  end
  eq(bad, 1, "exactly the one row the document lost")
  eq(rows_seen, R.ROWS_SHOWN, "and the rest of the window still drew")
end)

H.test("deck-rows: an open row is coloured as a claim about ownership", function()
  -- Row 11 is INSIDE the window for a playhead at 10 (6..14). Putting it
  -- outside was this case's own first bug, and it looked exactly like the
  -- colouring being broken.
  local rows = {}
  rows[11] = row(5, {}, 5, {}, { p1open = true })
  local st = R.read{ binding = true, rows = 20, playhead = 10, playing = true }
  local w  = R.window(st)
  ok(11 >= w.first and 11 <= w.last, "the open row is on screen at all")
  local warned = 0
  for _, l in ipairs(R.lines(st, doc(20, rows))) do
    if l.kind == "warn" and l.text:match("^%s+11%s") then warned = warned + 1 end
  end
  eq(warned, 1, "the open row is warned about")
end)

H.test("deck-rows: the cursor row is the accented one", function()
  local ls = R.lines(R.read{ binding = true, rows = 60, playhead = 30, playing = true },
                     doc(60))
  -- A ROW line, discriminated by its fixed width -- the cursor SUMMARY line
  -- also opens with ">" and is also accented, which is deliberate (it echoes
  -- the marker) and is why this counts rows rather than ">" characters.
  local accents = 0
  for _, l in ipairs(ls) do
    if l.kind == "accent" and #l.text == R.LINE_CHARS and l.text:sub(1, 1) == ">" then
      accents = accents + 1
    end
  end
  eq(accents, 1, "exactly one row is the cursor")
end)

H.test("deck-rows: no cursor means no accented row at all", function()
  local ls = R.lines(R.read{ binding = true, rows = 60 }, doc(60))
  for _, l in ipairs(ls) do
    ok(l.text:sub(1, 1) ~= ">", "nothing is marked: " .. l.text)
  end
end)

H.test("deck-rows: the summary names counts a vacuous list would show differently",
function()
  local w = R.window(R.read{ binding = true, rows = 60, playhead = 30, playing = true })
  local s = R.summary_text(w)
  eq(s, "ROWS 26-34 of 60", "first, last and the take's real length")
  -- The cursor is a SEPARATE line, so the counts do not move when its reason
  -- changes. Both halves are still present in the output.
  ok(R.cursor_text(w):find("30", 1, true) ~= nil, "the cursor: " .. R.cursor_text(w))
end)

H.test("deck-rows: every state emits a summary", function()
  local n = 0
  for _, st in ipairs(every_state()) do
    local ls = R.lines(st, doc(math.max(0, st.rows)))
    local found = false
    for _, l in ipairs(ls) do
      if l.text:find("ROWS", 1, true) == 1 then found = true end
    end
    ok(found, "a summary line in every state")
    n = n + 1
  end
  ok(n >= 12, "the sweep really ran: " .. n)
end)

H.test("deck-rows: a timing mismatch is said out loud, and only then", function()
  local warn = R.lines(R.read{ binding = true, rows = 60, playhead = 30,
                               playing = true, mismatch = true }, doc(60))
  local quiet = R.lines(R.read{ binding = true, rows = 60, playhead = 30,
                                playing = true }, doc(60))
  local function has(ls)
    for _, l in ipairs(ls) do
      if l.text == R.MISMATCH then return true end
    end
    return false
  end
  ok(has(warn), "a mismatched take warns")
  ok(not has(quiet), "a matched one does not")
  eq(#warn, #quiet + 1, "and that is the only difference in line count")
end)

H.test("deck-rows: the legend is permanent whenever rows are drawn", function()
  local ls = R.lines(R.read{ binding = true, rows = 60, playhead = 0, playing = true },
                     doc(60))
  local found = false
  for _, l in ipairs(ls) do if l.text == R.LEGEND then found = true end end
  ok(found, "the legend is there")
  -- It names every mark the rows can carry, so a reader never has to guess.
  for _, mark in ipairs({ "*", "~", "|", "LP", "HK" }) do
    ok(R.LEGEND:find(mark, 1, true) ~= nil, "the legend explains " .. mark)
  end
end)

-- ----------------------------------------------------------- the width ----

H.test("deck-rows: no line any state can emit is wider than the deck's plate",
function()
  local n = 0
  for _, st in ipairs(every_state()) do
    for _, l in ipairs(R.lines(st, doc(math.max(0, st.rows)))) do
      n = n + 1
      ok(#l.text <= R.MAX_CHARS,
         ("%d chars > %d: %s"):format(#l.text, R.MAX_CHARS, l.text))
    end
  end
  ok(n >= 100, "the sweep produced real lines, not zero: " .. n)
end)

H.test("deck-rows: every ROW line in every state is exactly LINE_CHARS", function()
  local n = 0
  for _, st in ipairs(every_state()) do
    local w = R.window(st)
    for i = w.first, w.last do
      n = n + 1
      eq(#R.row_text(doc(math.max(0, st.rows))(i), i, w.cursor.row), R.LINE_CHARS,
         "row " .. i .. " keeps the width")
    end
  end
  ok(n >= 80, "the sweep produced real rows, not zero: " .. n)
end)

H.test("deck-rows: the widths are derived, not three copies of a number", function()
  eq(R.CELL_CHARS, 3 + #R.STRENGTH + 1, "cell = flag + dir + space + slots + divider")
  eq(R.LINE_CHARS, 1 + R.INDEX_CHARS + 2 + R.CELL_CHARS + 2 + R.CELL_CHARS + 1,
     "line = marker + index + gap + cell + gap + cell + drawn flag")
end)

-- ------------------------------------------------------------ plumbing ----

H.test("deck-rows: read normalises without an emulator, and totally", function()
  local st = R.read(nil)
  eq(st.rows, 0, "no rows")
  eq(st.binding, false, "no binding")
  eq(st.playhead, nil, "no playhead")
  eq(st.base_cframe, nil, "no base")
  -- And it must not raise on rubbish, because it runs inside an ImGui callback
  -- where a raise unbalances Begin/End.
  ok(pcall(R.read, { rows = "twelve", playhead = {}, cframe = "x" }),
     "read survives a garbage env")
end)

H.test("deck-rows: draw is a no-op without imgui and still reports nothing drawn",
function()
  local saved = rawget(_G, "imgui")
  rawset(_G, "imgui", nil)
  R.reset()
  local n = R.draw(R.read{ binding = true, rows = 60 }, doc(60))
  rawset(_G, "imgui", saved)        -- RESTORED BEFORE ASSERTING, per docs/harness.md §7
  eq(n, 0, "nothing drawn")
  eq(R.draws, 0, "and the counter did not move")
end)

H.test("deck-rows: draw emits one Text call per line and counts them", function()
  local saved = rawget(_G, "imgui")
  local drawn = {}
  rawset(_G, "imgui", {
    TextColored = function(_, _, _, _, s) drawn[#drawn + 1] = s end,
  })
  R.reset()
  local st = R.read{ binding = true, rows = 60, playhead = 30, playing = true }
  local n = R.draw(st, doc(60))
  local lines = R.lines(st, doc(60))
  local draws, shown = R.draws, R.shown
  rawset(_G, "imgui", saved)        -- RESTORED BEFORE ASSERTING
  eq(n, #lines, "one call per line")
  eq(#drawn, #lines, "and every line reached the surface")
  eq(draws, 1, "the callback ran once")
  eq(shown, #lines, "and `shown` is the line count, not the callback count")
  ok(#lines >= R.ROWS_SHOWN + 2, "header, rows, summary, legend: " .. #lines)
end)

H.test("deck-rows: getter returns nil rather than a function that raises", function()
  local saved = rawget(_G, "macro")
  rawset(_G, "macro", nil)
  local g1 = R.getter()
  rawset(_G, "macro", { row_count = function() return 5 end })   -- no get_row
  local g2 = R.getter()
  rawset(_G, "macro", saved)        -- RESTORED BEFORE ASSERTING
  eq(g1, nil, "no macro table at all")
  eq(g2, nil, "a macro table with no get_row is still no binding")
end)

H.test("deck-rows: reset takes no arguments and clears the counters", function()
  R.draws, R.shown, R.state = 7, 7, {}
  R.reset()
  eq(R.draws, 0, "draws cleared")
  eq(R.shown, 0, "shown cleared")
  eq(R.state, nil, "state cleared")
end)

-- --------------------------------------------------- the shared formula ----

H.test("deck-rows: the join comes from MacroTake, not from a second derivation",
function()
  local MT = require("scripts.state.macro-take")
  local obs = { cframe = 1000, mframe = 1007, mbase = 947 }
  eq(MT.row_of(obs), 60, "row_of is MacroUpdate's own pos")
  eq(MT.base_cframe_of(obs), 940, "base_cframe_of carries it into the confirmed clock")
  eq(R.read{ binding = true, rows = 60, cframe = obs.cframe, mframe = obs.mframe,
             mbase = obs.mbase }.base_cframe,
     MT.base_cframe_of(obs),
     "the row list uses that function rather than re-deriving it")
end)

-- ---------------------------------------------------------------------
-- THE EMPTY SUMMARY CARRIES A REASON, BECAUSE "no take" IS SIX FACTS.
--
-- `summary_text` used to print one sentence -- "no take is loaded; record one
-- with (o)" -- for a session that has loaded no savestate, a savestate carrying
-- no take, one carrying a take with no rows, one whose take did not decode, and
-- a build with no macro bindings. Those want different responses, and one
-- sentence sends the reader to the wrong one four times out of five.
--
-- `scripts/state/savestate-take.lua`'s `headline(take)` words all six; this
-- module takes it as an ARGUMENT rather than computing a second opinion, since
-- it does not know what a savestate contains and must not start guessing.

H.test("deck-rows: an empty summary uses the caller's reason when it has one",
function()
  local empty = R.window(R.read{ binding = true, rows = 0 })
  eq(R.summary_text(empty, "this savestate carries no take"),
     "ROWS -- this savestate carries no take",
     "the caller's sentence, not this module's guess")
  eq(R.summary_text(empty, "no savestate loaded yet this session"),
     "ROWS -- no savestate loaded yet this session",
     "a DIFFERENT reason produces a DIFFERENT line -- which is the whole point")
end)

H.test("deck-rows: with no reason given it still says something true",
function()
  local empty = R.window(R.read{ binding = true, rows = 0 })
  eq(R.summary_text(empty), "ROWS -- no take is loaded; record one with (o)",
     "the live-macro case, where there genuinely is only one thing to say")
  eq(R.summary_text(empty, ""), "ROWS -- no take is loaded; record one with (o)",
     "an empty string is not a reason and must not print as one")
  eq(R.summary_text(empty, 42), "ROWS -- no take is loaded; record one with (o)",
     "nor is a non-string -- a caller passing the wrong thing gets the default,"
     .. " not a concatenation error inside a draw callback")
end)

H.test("deck-rows: a non-empty take ignores the reason entirely", function()
  -- THE CHECK CAN FAIL: a naive implementation that prefers the headline
  -- whenever one is present would hide the counts, which are the non-vacuity
  -- line. The reason only ever explains an ABSENCE.
  local w = R.window(R.read{ binding = true, rows = 60, playhead = 30, playing = true })
  eq(R.summary_text(w, "this savestate carries no take"), "ROWS 26-34 of 60",
     "counts win when there are rows, whatever the caller passes")
end)

H.test("deck-rows: the empty line keeps its ROWS prefix in every form", function()
  -- A reader scans the plate for the row block by that prefix; a reason that
  -- dropped it would move the block out from under them.
  local empty = R.window(R.read{ binding = true, rows = 0 })
  for _, reason in ipairs({ "this savestate carries no take", "", nil }) do
    ok(R.summary_text(empty, reason):sub(1, 5) == "ROWS ",
       "prefixed: " .. R.summary_text(empty, reason))
  end
end)
