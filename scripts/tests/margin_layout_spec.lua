--[[
  Spec for scripts/ui/margin-layout.lua.

  The margin panels are drawn by C++ in a window this suite cannot open, so
  every DECISION they make has been pushed into the pure module and is checked
  here. What is left on the other side is placement of rectangles this file
  computed.

  Two assertions carry most of the weight, and both are written so they can
  fail:

    no_overlap()  -- no shown margin region touches the game, and no two
                     regions touch each other. Swept over window sizes rather
                     than asserted at one, because a layout is usually correct
                     at the size its author was looking at.
    violations()  -- inside an input row, no two items occupy the same x range
                     on the same line. This is the one that catches a wrong
                     FONT metric: the count's slot width comes from METRICS
                     and its occupied width comes from the glyph advance, so
                     the two sides of the comparison are independent. The last
                     test in this file shrinks the reserve and asserts the
                     check bites -- gate 5, made to fail once, on purpose.
]]

local H = require("harness")
local ML = require("scripts.ui.margin-layout")

local A = H.assert

-- Every pair of shown regions, and every shown region against the game.
local function no_overlap(L, label)
  local shown = {}
  for _, key in ipairs(L.order) do
    local r = L.regions[key]
    if r.shown then shown[#shown + 1] = { key = key, r = r } end
  end
  for i = 1, #shown do
    if ML.overlaps(shown[i].r, L.game) then
      error((label or "no_overlap") .. ": region '" .. shown[i].key
        .. "' overlaps the game "
        .. string.format("(region %.2f,%.2f %.2fx%.2f vs game %.2f,%.2f %.2fx%.2f)",
             shown[i].r.x, shown[i].r.y, shown[i].r.w, shown[i].r.h,
             L.game.x, L.game.y, L.game.w, L.game.h), 2)
    end
    for j = i + 1, #shown do
      if ML.overlaps(shown[i].r, shown[j].r) then
        error((label or "no_overlap") .. ": regions '" .. shown[i].key
          .. "' and '" .. shown[j].key .. "' overlap", 2)
      end
    end
  end
end

-- Items on the same line of the same row must not share x, and nothing may
-- leave the column.
local function violations(rowset, region_w)
  local bad = {}
  for _, row in ipairs(rowset.rows) do
    for i = 1, #row.items do
      local a = row.items[i]
      if a.x < -1e-9 or a.x + a.w > region_w + 1e-9 then
        bad[#bad + 1] = string.format("%s leaves the column (x=%.2f w=%.2f, region %.2f)",
          a.kind, a.x, a.w, region_w)
      end
      for j = i + 1, #row.items do
        local b = row.items[j]
        if a.line == b.line and a.x < b.x + b.w - 1e-9 and b.x < a.x + a.w - 1e-9 then
          bad[#bad + 1] = string.format("%s(x=%.2f w=%.2f) overlaps %s(x=%.2f w=%.2f)",
            a.kind, a.x, a.w, b.kind, b.x, b.w)
        end
      end
    end
  end
  return bad
end

local function entry(dir, buttons, hold)
  local b = { false, false, false, false, false, false }
  for _, i in ipairs(buttons or {}) do b[i] = true end
  return { direction = dir, buttons = b, hold = hold }
end

-- Every button pressed and a three-digit hold: the widest row that exists.
local function widest_entry() return entry(3, { 1, 2, 3, 4, 5, 6 }, 999) end

local INPUT_W = ML.default_input_margin_px()

-- ---------------------------------------------------------------- geometry

H.test("margins: the game never sits under a shown margin, at any window size", function()
  -- The assertion the whole design rests on. Swept, because the interesting
  -- failures are at sizes nobody looked at: a very wide window (margins are
  -- free), a square one (the game is height-limited and the pillarbox is
  -- huge), and one barely above the floors.
  local sizes = {
    { 1136, 662 }, { 1920, 1080 }, { 1280, 720 }, { 800, 600 },
    { 700, 700 }, { 640, 480 }, { 520, 420 }, { 460, 380 },
    { 2560, 1080 }, { 900, 1400 },
  }
  for _, s in ipairs(sizes) do
    local L = ML.compute{
      avail_w = s[1], avail_h = s[2],
      want = { left = INPUT_W, right = INPUT_W, top = 0, bottom = 60 },
    }
    no_overlap(L, string.format("%dx%d", s[1], s[2]))
    -- and the game is inside the content region at all
    A.ok(L.game.x >= -1e-9 and L.game.y >= -1e-9,
      string.format("%dx%d: game starts off-region", s[1], s[2]))
    A.ok(L.game.x + L.game.w <= s[1] + 1e-9 and L.game.y + L.game.h <= s[2] + 1e-9,
      string.format("%dx%d: game runs off-region", s[1], s[2]))
  end
end)

H.test("margins: a wide window pays NOTHING for its side columns", function()
  -- The free allowance. 2560x1080 against a 384:224 game is pillarboxed by
  -- hundreds of pixels before anyone asks for a margin, so asking for one
  -- must not shrink the game by a single pixel.
  local bare = ML.compute{ avail_w = 2560, avail_h = 1080 }
  local with = ML.compute{ avail_w = 2560, avail_h = 1080,
                           want = { left = INPUT_W, right = INPUT_W } }
  A.ok(math.abs(bare.game.w - with.game.w) < 1e-6,
    string.format("game width changed: %.3f -> %.3f", bare.game.w, with.game.w))
  A.ok(with.regions.left.shown and with.regions.right.shown, "side columns hidden")
  A.ok(with.regions.left.w >= INPUT_W,
    string.format("left column %.2f < asked %.2f", with.regions.left.w, INPUT_W))
end)

H.test("margins: past the free allowance the GAME SHRINKS -- and that is the trade", function()
  -- 700x700 is taller than the game's aspect, so the game is width-limited and
  -- there is no free pillarbox to spend. Asking for side columns here must
  -- come out of the game, and the test says so explicitly rather than letting
  -- a future reader assume margins are free.
  local bare = ML.compute{ avail_w = 700, avail_h = 700 }
  local with = ML.compute{ avail_w = 700, avail_h = 700,
                           want = { left = INPUT_W, right = INPUT_W } }
  A.ok(with.game.w < bare.game.w - 1.0,
    string.format("expected the game to shrink, %.2f -> %.2f", bare.game.w, with.game.w))
  A.ok(math.abs((with.game.w + with.regions.left.w + with.regions.right.w) - 700) < 1e-6,
    "the columns plus the game should account for the whole width")
  no_overlap(with, "700x700")
end)

H.test("margins: shrinking the game sideways cannot smuggle it under the HEIGHT floor", function()
  -- The coupling the first draft of compute() missed. The game is aspect-fit,
  -- so a horizontal reserve budgeted only against min_game_w took a 384x224
  -- game to 320x186 -- past a 200px height floor that nothing was checking,
  -- because nothing horizontal appeared to be about height.
  for _, s in ipairs({ { 700, 700 }, { 640, 900 }, { 560, 1200 }, { 900, 1400 } }) do
    local L = ML.compute{ avail_w = s[1], avail_h = s[2],
                          want = { left = INPUT_W, right = INPUT_W, bottom = 60 },
                          min_game_w = 320, min_game_h = 200 }
    local label = string.format("%dx%d", s[1], s[2])
    A.ok(L.game.w + 1e-6 >= 320, label .. ": game width " .. L.game.w .. " under the floor")
    A.ok(L.game.h + 1e-6 >= 200, label .. ": game height " .. L.game.h .. " under the floor")
    no_overlap(L, label)
  end
end)

H.test("margins: a side with no room is DROPPED and says why", function()
  -- 380 wide cannot hold a 320px game and two ~100px columns. The failure must
  -- be "the column is not there", never "the column is half-drawn over the
  -- play area".
  local L = ML.compute{ avail_w = 380, avail_h = 300,
                        want = { left = INPUT_W, right = INPUT_W } }
  A.eq(L.regions.left.shown, false, "left should be dropped")
  A.eq(L.regions.right.shown, false, "right should be dropped")
  A.eq(L.regions.left.reason, "no room")
  no_overlap(L, "380x300")
  -- and the game got everything back
  local bare = ML.compute{ avail_w = 380, avail_h = 300 }
  A.ok(math.abs(bare.game.w - L.game.w) < 1e-6, "dropping a side must return its space")
end)

H.test("margins: 'not requested' and 'no room' are different facts", function()
  local L = ML.compute{ avail_w = 1280, avail_h = 720, want = { bottom = 60 } }
  A.eq(L.regions.top.shown, false)
  A.eq(L.regions.top.reason, "not requested", "an unasked-for side is not a squeezed one")
  A.eq(L.regions.bottom.shown, true)
  A.eq(L.regions.left.reason, "not requested")
end)

H.test("margins: top and bottom bands own the corners, side columns run between them", function()
  local L = ML.compute{ avail_w = 1280, avail_h = 720,
                        want = { left = INPUT_W, right = INPUT_W, top = 30, bottom = 60 } }
  A.eq(L.regions.top.x, 0);            A.eq(L.regions.top.w, 1280)
  A.eq(L.regions.bottom.w, 1280)
  A.eq(L.regions.left.y, 30, "the left column starts below the top band")
  A.eq(L.regions.left.h, 720 - 30 - 60, "and ends above the bottom one")
  no_overlap(L, "corners")
end)

H.test("margins: a squeezed pair degrades in proportion, not first-come", function()
  -- 500 wide, 320 floor for the game: 180px of reserve to share between a 200
  -- and a 100 request. Proportional means 120/60, not 180/0.
  local L = ML.compute{ avail_w = 500, avail_h = 400,
                        want = { left = 200, right = 100 },
                        min = { left = 10, right = 10 } }
  A.ok(L.regions.left.shown and L.regions.right.shown, "neither should be starved out")
  A.ok(L.regions.right.w > 40, string.format("right starved to %.2f", L.regions.right.w))
  A.ok(L.regions.left.w > L.regions.right.w, "the larger request should still be larger")
  no_overlap(L, "squeeze")
end)

H.test("margins: the default side width is DERIVED from the metrics, not a literal", function()
  -- The LINE_H lesson pointed the other way: if this were a magic number, an
  -- icon size change would silently make the row overflow the column it was
  -- sized for.
  local M = ML.METRICS
  -- The three fields, spelled out: dir | gap | six buttons | gap | count.
  local by_hand = M.dir_px + ML.GROUP_GAP_PX
                + 6 * M.btn_px + 5 * M.icon_gap_px
                + ML.GROUP_GAP_PX + M.count_reserve_px
  A.ok(math.abs(ML.widest_row_px() - by_hand) < 1e-9, "widest_row_px drifted from its parts")
  -- And the FLOOR is the inline row plus its padding, not the widest one.
  local want = ML.row_px_for(ML.INPUT_INLINE_BUTTONS, true) + 2 * ML.EDGE_PAD_PX
  A.ok(math.abs(ML.default_input_margin_px(ML.VIEWER_FULL) - want) < 1e-9,
    "the floor width drifted from row_px_for + padding")
end)

H.test("margins: the default column fits EXACTLY the buttons it was sized for", function()
  -- THE TWO SIDES OF THIS COMPARISON NEVER TOUCH, which is the whole reason it
  -- can fail. `default_input_margin_px` computes a WIDTH from the metrics;
  -- `input_rows` independently computes HOW MANY BUTTONS FIT in a width, using
  -- its own packing arithmetic. Sizing a column for three buttons and then
  -- having the packer fit two is a silent off-by-one that no amount of
  -- eyeballing the constant would catch -- it is the same shape as the
  -- reserve-vs-advance check further down.
  local n = ML.INPUT_INLINE_BUTTONS
  for mode = 1, ML.VIEWER_COUNT do
    local w = ML.default_input_margin_px(mode)
    local rs = ML.input_rows{
      region_w = w, region_h = 600, mode = mode,
      entries = { entry(3, { 1, 2, 3, 4 }, 999) },
    }
    local inline = 0
    for _, it in ipairs(rs.rows[1].items) do
      if it.kind == "btn" and it.line == 0 then inline = inline + 1 end
    end
    A.eq(inline, n, ML.VIEWER_MODES[mode].key
      .. ": the Auto width fits a different number of buttons than it budgeted for")
    A.eq(rs.rows[1].wrap_lines, 0,
      ML.VIEWER_MODES[mode].key .. ": the row it was sized for should not wrap")
  end
end)

H.test("margins: SIX buttons at the default width WRAP -- they are not lost, and they do not overlap", function()
  -- The trade the narrower default makes, stated as a test rather than left in
  -- a comment. The column is no longer wide enough for every button on one
  -- line; the promise is that the rare wide row costs a SECOND LINE and
  -- nothing else -- not a dropped button, and not a glyph outside the column.
  for mode = 1, ML.VIEWER_COUNT do
    local w = ML.default_input_margin_px(mode)
    local rs = ML.input_rows{ region_w = w, region_h = 600, mode = mode,
                              entries = { widest_entry() } }
    A.eq(#rs.rows, 1)
    A.ok(rs.rows[1].wrap_lines > 0,
      ML.VIEWER_MODES[mode].key .. ": expected the extra buttons to wrap")
    A.eq(rs.rows[1].dropped, 0,
      ML.VIEWER_MODES[mode].key .. ": no button may be dropped when wrapping is possible")
    local btns = 0
    for _, it in ipairs(rs.rows[1].items) do
      if it.kind == "btn" then btns = btns + 1 end
    end
    A.eq(btns, 6, ML.VIEWER_MODES[mode].key .. ": all six buttons must still be laid out")
    A.same(violations(rs, w), {},
      ML.VIEWER_MODES[mode].key .. ": a wrapped row left the column")
  end
end)

H.test("margins: the column is still narrower than sizing for the WIDEST row", function()
  -- WHAT THIS CLAIM IS NOW. It used to assert a 60px saving against a column
  -- sized for all six buttons, back when the fixed width was 152. The column
  -- has since been widened to 176 to hold the arcade pad's stick and START at
  -- a legible size, so the saving is smaller -- but the principle it protects
  -- is unchanged and is the reason the width is not simply "whatever fits":
  -- sizing for the row that NEVER HAPPENS (all six at once) spends margin on
  -- both sides of the game permanently to avoid one wrapped line.
  --
  -- Pinned as a real inequality rather than deleted, because the failure it
  -- catches is somebody "fixing" a wrap by widening to the six-button row.
  local old_style = ML.row_px_for(6, true) + 2 * ML.EDGE_PAD_PX
  local now = ML.default_input_margin_px(ML.VIEWER_FULL)
  A.ok(now < old_style,
    string.format("expected the column to stay under the widest-row width, %.0f -> %.0f",
      old_style, now))
  A.ok(ML.FIXED_INPUT_COLUMN_PX < old_style,
    string.format("the FIXED width %.0f reached the widest-row width %.0f -- that is "
      .. "the trade this module exists to refuse", ML.FIXED_INPUT_COLUMN_PX, old_style))

  local wide = ML.compute{ avail_w = 1286, avail_h = 620,
                           want = { left = old_style, right = old_style, bottom = 60 } }
  local slim = ML.compute{ avail_w = 1286, avail_h = 620,
                           want = { left = now, right = now, bottom = 60 } }
  A.ok(slim.game.w > wide.game.w,
    string.format("the game did not grow: %.1f -> %.1f", wide.game.w, slim.game.w))
  no_overlap(slim, "slim default")
end)

-- ------------------------------------------------------------- input rows

H.test("rows: nothing in a row overlaps anything else, at the pinned metrics", function()
  local rs = ML.input_rows{
    region_w = INPUT_W, region_h = 600,
    entries = { widest_entry(), entry(5, {}, 7), entry(2, { 3 }, 12),
                entry(6, { 1, 4 }, 120), entry(8, { 1, 2, 3 }, 1200) },
  }
  A.ok(rs.capacity == 5, "expected all five rows to fit, got " .. rs.capacity)
  A.same(violations(rs, INPUT_W), {}, "row items overlap at the pinned metrics")
end)

H.test("rows: a right-hand column is a true reflection", function()
  local ents = { widest_entry(), entry(4, { 2, 5 }, 33) }
  local l = ML.input_rows{ region_w = INPUT_W, region_h = 600, entries = ents, align = "left" }
  local r = ML.input_rows{ region_w = INPUT_W, region_h = 600, entries = ents, align = "right" }
  A.same(violations(r, INPUT_W), {}, "mirrored rows overlap")
  A.eq(#l.rows, #r.rows)
  -- A reflection preserves widths and reverses order along x.
  for i = 1, #l.rows do
    A.eq(#l.rows[i].items, #r.rows[i].items, "row " .. i .. " item count")
    for k = 1, #l.rows[i].items do
      local a, b = l.rows[i].items[k], r.rows[i].items[k]
      A.eq(a.w, b.w, "item width changed under mirroring")
      A.ok(math.abs((a.x + a.w) - (INPUT_W - b.x)) < 1e-9,
        "item " .. k .. " is not the reflection of its twin")
    end
  end
end)

H.test("rows: a column too narrow for a direction and a count draws NOTHING", function()
  local rs = ML.input_rows{ region_w = 20, region_h = 400, entries = { widest_entry() } }
  A.eq(rs.too_narrow, true)
  A.eq(#rs.rows, 0, "a too-narrow column must emit no rows, not clipped ones")
end)

H.test("rows: buttons that do not fit inline WRAP, and the row grows to hold them", function()
  -- A column just wide enough for the direction icon, the count and two
  -- buttons. Six pressed buttons must not run off the edge.
  local narrow = ML.METRICS.dir_px + ML.METRICS.icon_gap_px
    + ML.METRICS.count_reserve_px + 2 * (ML.METRICS.btn_px + ML.METRICS.icon_gap_px)
  local rs = ML.input_rows{ region_w = narrow, region_h = 600, entries = { widest_entry() } }
  A.eq(#rs.rows, 1)
  A.ok(rs.rows[1].wrap_lines > 0, "expected the extra buttons to wrap")
  A.ok(rs.rows[1].h > math.max(ML.METRICS.dir_px, ML.METRICS.text_line_h_px),
    "a wrapped row must be taller than an unwrapped one")
  A.same(violations(rs, narrow), {}, "wrapped buttons left the column")
  A.eq(rs.rows[1].dropped, 0, "nothing should be dropped when wrapping is possible")
end)

H.test("rows: the column stops at its height instead of drawing past it", function()
  local ents = {}
  for i = 1, 40 do ents[i] = entry(5, {}, i) end
  local rs = ML.input_rows{ region_w = INPUT_W, region_h = 100, entries = ents }
  A.ok(rs.capacity < 40, "expected the column to run out of height")
  A.ok(rs.used_h <= 100 + 1e-9,
    string.format("rows used %.2f of a %.2f column", rs.used_h, 100))
end)

H.test("rows: the count column holds three digits AT THE PINNED FONT METRIC", function()
  -- The independent-source check, in the spec rather than only in the tool:
  -- the slot is METRICS.count_reserve_px, the glyphs are digit_advance_px, and
  -- the layout is only correct because the first is at least three of the
  -- second. tools/font_metrics.py --check re-derives the same floor from the
  -- TTF, so a font change is caught even if this constant is never touched.
  local M = ML.METRICS
  A.ok(M.count_reserve_px >= 3 * M.digit_advance_px,
    string.format("reserve %.2f cannot hold three %.2fpx digits",
      M.count_reserve_px, M.digit_advance_px))
  local rs = ML.input_rows{ region_w = INPUT_W, region_h = 200,
                            entries = { entry(5, {}, 999) } }
  local count
  for _, it in ipairs(rs.rows[1].items) do if it.kind == "count" then count = it end end
  A.eq(count.text, "999")
  A.ok(count.x >= count.slot_x - 1e-9, "the count spilled out of its slot to the left")
  A.ok(count.x + count.w <= count.slot_x + count.slot_w + 1e-9,
    "the count spilled out of its slot to the right")
end)

-- Every column width from "too narrow to draw" up to a generous one. A layout
-- is usually correct at the width its author was looking at; the bug lives at
-- the packing boundaries, where one more button fits inline.
local function sweep_widths(metrics)
  local worst = {}
  local w = 40
  while w <= 260 do
    local rs = ML.input_rows{
      region_w = w, region_h = 400, metrics = metrics,
      entries = { entry(5, { 1, 2, 3, 4, 5, 6 }, 999),
                  entry(3, { 1, 2, 3, 4, 5 }, 120),
                  entry(7, { 6 }, 4) },
    }
    local v = violations(rs, w)
    if #v > 0 then worst[#worst + 1] = string.format("w=%.0f: %s", w, v[1]) end
    w = w + 1
  end
  return worst
end

H.test("rows: no overlap at ANY column width, at the pinned metrics", function()
  A.same(sweep_widths(nil), {}, "the pinned metrics overlap at some column width")
end)

H.test("rows: A WRONG FONT METRIC IS CAUGHT -- the overlap check bites", function()
  -- Gate 5. A check that cannot fail reads exactly like a passing one, so make
  -- this one fail on purpose. The count reserve is the number the layout uses
  -- to decide how many buttons fit beside the count; understate it and the
  -- packing puts a button where the glyphs are going to land. Swept, because
  -- at a comfortable width an understated reserve is invisible -- which is
  -- exactly how a wrong font metric survives review.
  local bad = {}
  for k, v in pairs(ML.METRICS) do bad[k] = v end
  bad.count_reserve_px = 12.0            -- 1.5 digits' worth of a 3-digit promise
  local found = sweep_widths(bad)
  A.ok(#found > 0,
    "a count column too narrow for its own text was NOT detected at any width")
end)

H.test("rows: an understated GLYPH ADVANCE is caught too", function()
  -- The other direction of the same defect, and the one the legend actually
  -- shipped: the reserve is fine, the per-character advance is wrong, so the
  -- text is wider than anything computed from that advance believes. Here the
  -- reserve stays at its pinned 26 while the advance claims 16px digits.
  local bad = {}
  for k, v in pairs(ML.METRICS) do bad[k] = v end
  bad.digit_advance_px = 16.0
  local found = sweep_widths(bad)
  A.ok(#found > 0, "a 3x16=48px count in a 26px slot was NOT detected at any width")
end)

-- ------------------------------------------------- the fixed column, and
-- ------------------------------------------------- its three fields

H.test("fixed: the DEFAULT column width is fixed, and clears the floor in every mode",
  function()
    -- The one way "a designed constant" can go wrong: a number chosen for how
    -- it looks that is narrower than the row it has to hold, which clips
    -- silently. The derivation did not go to waste -- it is this floor.
    for mode = 1, ML.VIEWER_COUNT do
      local floor = ML.default_input_margin_px(mode)
      A.ok(ML.FIXED_INPUT_COLUMN_PX + 1e-9 >= floor,
        string.format("%s: fixed %.0f is under its own floor %.0f",
          ML.VIEWER_MODES[mode].key, ML.FIXED_INPUT_COLUMN_PX, floor))
    end
    -- And it is the grid it claims to be: pad + dir + gap + 3 buttons + gap +
    -- count + pad, rounded up to the 8px UI grid.
    local M = ML.METRICS
    local n = ML.INPUT_INLINE_BUTTONS
    local grid = 2 * ML.EDGE_PAD_PX + M.dir_px + ML.GROUP_GAP_PX
               + n * M.btn_px + (n - 1) * M.icon_gap_px
               + ML.GROUP_GAP_PX + M.count_reserve_px
    A.ok(ML.FIXED_INPUT_COLUMN_PX >= grid,
      string.format("fixed %.0f is under its own grid %.0f",
        ML.FIXED_INPUT_COLUMN_PX, grid))
    A.ok(ML.FIXED_INPUT_COLUMN_PX - grid < 8,
      "the fixed width should be the grid rounded to 8, not padded arbitrarily")
    A.eq(ML.FIXED_INPUT_COLUMN_PX % 8, 0, "the fixed width should sit on the 8px grid")
  end)

H.test("fixed: an untouched config gets the FIXED width, not a content-derived one",
  function()
    -- The change of default. Someone who never opens the menu must get the
    -- constant, because the whole point is that their layout does not move.
    local cfg = ML.resolve(nil, nil, ML.VIEWER_FULL)
    A.eq(cfg.want.left, ML.FIXED_INPUT_COLUMN_PX)
    A.eq(cfg.want.right, ML.FIXED_INPUT_COLUMN_PX)
    -- Auto is still reachable, and is the OTHER number.
    local auto = ML.resolve({ margin_thick_left = ML.THICK_AUTO }, nil, ML.VIEWER_FULL)
    A.eq(auto.want.left, ML.default_input_margin_px(ML.VIEWER_FULL))
    A.ok(auto.want.left ~= ML.FIXED_INPUT_COLUMN_PX,
      "Auto and Default must not be the same number, or one of them is a lie")
  end)

H.test("fixed: the width does NOT move when the viewer mode changes", function()
  -- The property the whole decision buys. `motion` needs less room, and gets
  -- the slack as another inline button slot rather than as a narrower margin --
  -- a column that changed width when you changed mode would resize the game.
  local widths = {}
  for mode = 1, ML.VIEWER_COUNT do
    widths[mode] = ML.resolve(nil, nil, mode).want.left
  end
  for mode = 2, ML.VIEWER_COUNT do
    A.eq(widths[mode], widths[1],
      ML.VIEWER_MODES[mode].key .. " changed the fixed column width")
  end
  -- and the game rect therefore does not move either
  local a = ML.plan{ avail_w = 1286, avail_h = 620, viewer_mode = ML.VIEWER_FULL }
  local b = ML.plan{ avail_w = 1286, avail_h = 620, viewer_mode = ML.VIEWER_MOTION }
  A.ok(math.abs(a.layout.game.w - b.layout.game.w) < 1e-9,
    "switching viewer mode resized the game")
end)

H.test("fields: a row's columns are at fixed x, whatever the row CONTAINS", function()
  -- THE FORMATTING PROPERTY, stated so it can fail. Each field's x must be a
  -- function of the column width and the mode only. If it were a function of
  -- the row, the icons would not line up down the column and the panel would
  -- read as a list of glyphs -- which is what it did.
  local W = ML.FIXED_INPUT_COLUMN_PX
  local rows = {
    entry(5, {}, 1), entry(2, { 1 }, 12), entry(6, { 1, 2, 3 }, 999),
    entry(8, { 4, 5 }, 7), entry(1, { 1, 2, 3, 4, 5, 6 }, 3),
  }
  local rs = ML.input_rows{ region_w = W, region_h = 900, entries = rows }
  local dir_x, count_x, btn_x
  for _, row in ipairs(rs.rows) do
    for _, it in ipairs(row.items) do
      if it.kind == "dir" then
        dir_x = dir_x or it.x
        A.eq(it.x, dir_x, "a direction icon left its column")
      elseif it.kind == "count" then
        count_x = count_x or it.slot_x
        A.eq(it.slot_x, count_x, "a hold count left its column")
      elseif it.kind == "btn" and it.line == 0 then
        btn_x = btn_x or it.x
        A.ok(it.x >= btn_x - 1e-9, "a button started left of the button field")
      end
    end
  end
  A.eq(dir_x, rs.columns.dir_x)
  A.eq(count_x, rs.columns.count_x)
  A.eq(btn_x, rs.columns.btn_x)
  A.same(violations(rs, W), {}, "the grid overlaps itself")
end)

H.test("fields: the row is ONE COMPACT GROUP, not pinned to both edges", function()
  -- THE REGRESSION TEST FOR THE PHOTOGRAPH. Measured off
  -- ~/Documents/screencaps4claude/2026-08-06_12-03.png: the direction glyph was
  -- hard against the window edge, the hold count hard against the game edge,
  -- and ~185px of empty black lay between them on every row. Every number in
  -- that layout was individually correct, which is why only a photograph found
  -- it -- and why this assertion is about the SHAPE rather than about any one
  -- coordinate.
  --
  -- The group must be compact: its total width is the fields plus their gaps,
  -- and it must NOT scale with the column. Widen the column and the slack goes
  -- to the edge, never inside the row.
  local M = ML.METRICS
  for mode = 1, ML.VIEWER_COUNT do
    local key = ML.VIEWER_MODES[mode].key
    local narrow = ML.columns(ML.FIXED_INPUT_COLUMN_PX, mode)
    local wide   = ML.columns(ML.FIXED_INPUT_COLUMN_PX + 200, mode)
    A.eq(wide.group_w, narrow.group_w,
      key .. ": the group stretched with the column -- that is `space-between`")
    A.eq(wide.btn_w, narrow.btn_w,
      key .. ": the button field stretched with the column")
    -- The count's distance from the direction icon is a property of the
    -- CONTENT, not of the margin's width.
    A.eq(wide.count_x - wide.dir_x, narrow.count_x - narrow.dir_x,
      key .. ": the gap between the glyph and the count grew with the column")
  end

  -- NOTHING TOUCHES EITHER EDGE. The other half of the same complaint: the
  -- count was not near the game edge by accident, it was anchored to it.
  local W = ML.FIXED_INPUT_COLUMN_PX
  local C = ML.columns(W, ML.VIEWER_FULL)
  A.ok(C.dir_x >= C.pad - 1e-9,
    "the direction icon must keep a gutter from the window edge")
  A.ok(C.count_x + C.count_w <= W - C.pad + 1e-9,
    string.format("the count ends at %.1f on a %.1f column -- no clearance from the game",
      C.count_x + C.count_w, W))

  -- And the same is true of the items a real row actually emits, mirrored or
  -- not: a reflection of a compact group is still compact.
  for _, align in ipairs({ "left", "right" }) do
    local rs = ML.input_rows{ region_w = W, region_h = 400, align = align,
                              entries = { entry(6, {}, 237), entry(4, { 1 }, 5) } }
    for _, row in ipairs(rs.rows) do
      for _, it in ipairs(row.items) do
        A.ok(it.x >= C.pad - 1e-9,
          string.format("%s %s item at x=%.1f is inside the gutter", align, it.kind, it.x))
        A.ok(it.x + it.w <= W - C.pad + 1e-9,
          string.format("%s %s item ends at %.1f, past the %.1f gutter",
            align, it.kind, it.x + it.w, W - C.pad))
      end
    end
  end
end)

H.test("fields: a 3-digit hold does not move the count column", function()
  -- The digits are tabular in M+ 1p (all ten advance 8.000px, pinned in
  -- METRICS and audited against the TTF), and the count is right-aligned in a
  -- reserved slot -- so 237, 11 and 5, which were all live in the photograph,
  -- share a right edge instead of shuffling the column.
  local W = ML.FIXED_INPUT_COLUMN_PX
  local rs = ML.input_rows{ region_w = W, region_h = 400,
                            entries = { entry(6, {}, 237), entry(6, {}, 11),
                                        entry(6, {}, 5) } }
  local right, slot
  for _, row in ipairs(rs.rows) do
    for _, it in ipairs(row.items) do
      if it.kind == "count" then
        slot = slot or it.slot_x
        A.eq(it.slot_x, slot, "the count SLOT moved between rows")
        local r = it.x + it.w
        right = right or r
        A.ok(math.abs(r - right) < 1e-9,
          string.format("a %s-wide count did not share the right edge", it.text))
      end
    end
  end
  A.ok(right ~= nil, "no counts were emitted -- the check would be vacuous")
end)

H.test("fields: a wrapped line continues UNDER the buttons, not under the direction",
  function()
    -- A continuation line is more buttons, so it belongs in the buttons
    -- column. It used to restart at x = 0, which put it under the direction
    -- icon -- a different column from the thing it continues.
    local W = ML.FIXED_INPUT_COLUMN_PX
    local rs = ML.input_rows{ region_w = W, region_h = 900,
                              entries = { widest_entry() } }
    A.ok(rs.rows[1].wrap_lines > 0, "expected a wrap at the fixed width")
    for _, it in ipairs(rs.rows[1].items) do
      if it.kind == "btn" and it.line > 0 then
        A.ok(it.x >= rs.columns.btn_x - 1e-9,
          string.format("wrapped button at x=%.1f is left of the field at %.1f",
            it.x, rs.columns.btn_x))
      end
    end
    A.same(violations(rs, W), {}, "a wrapped line left its field")
  end)

H.test("fixed: a column that does NOT fit is dropped or clamped, and says which",
  function()
    -- THE INTERESTING CASE for a fixed width, and the one an Auto width could
    -- not produce: the number is a constant now, so it can be wider than the
    -- window has room for. It must never resolve by overlapping.
    --
    -- 380px cannot hold a 320px game and two 144px columns.
    local tight = ML.plan{ avail_w = 380, avail_h = 300 }
    A.eq(tight.layout.regions.left.shown, false, "expected the column to be dropped")
    A.eq(tight.layout.regions.left.reason, "no room")
    no_overlap(tight.layout, "380x300 fixed")
    -- and the game got the space back
    local bare = ML.compute{ avail_w = 380, avail_h = 300 }
    A.ok(math.abs(bare.game.w - tight.layout.game.w) < 1e-6,
      "a dropped column must return its space to the game")

    -- Between "fits" and "dropped" there is "fits, but thinner": that must be
    -- REPORTED, because a margin quietly narrower than the constant you
    -- designed reads as the setting not working.
    local squeezed = ML.plan{ avail_w = 620, avail_h = 420 }
    if squeezed.layout.regions.left.shown then
      A.eq(squeezed.layout.regions.left.clamped, true,
        "a column narrower than the fixed width must say it was narrowed")
      A.ok(squeezed.layout.regions.left.w < ML.FIXED_INPUT_COLUMN_PX)
    end
    no_overlap(squeezed.layout, "620x420 fixed")

    -- A clamped column is still a legal column: it must not draw a half-row.
    for w = 40, 200, 1 do
      local rs = ML.input_rows{ region_w = w, region_h = 400,
                                entries = { widest_entry(), entry(5, {}, 4) } }
      A.same(violations(rs, w), {},
        string.format("a %.0fpx clamped column drew outside itself", w))
    end
  end)

-- ---------------------------------------------------------- viewer modes
--
-- The input viewer's own settings. Their live values are owned by the shell's
-- Input Viewer panel; what is checked here is the MODEL of what each mode
-- means, because that is what sizes an Auto column and what the C++ renderer
-- mirrors. A mode that means one thing here and another there is exactly the
-- drift verify_margin_geometry.lua exists to catch, and it starts with the two
-- descriptions disagreeing.

H.test("viewer: the modes are DIFFERENT answers, not different names", function()
  -- A mode that changes nothing observable is a menu entry that lies. Each one
  -- has to differ from all the others in what it draws or how wide it needs to
  -- be, or it should not be offered.
  local seen = {}
  for i = 1, ML.VIEWER_COUNT do
    local m = ML.VIEWER_MODES[i]
    local sig = string.format("%s/%s/%s/%.1f", tostring(m.counts), tostring(m.idle),
                              tostring(m.pad), ML.default_input_margin_px(i))
    A.eq(seen[sig], nil, "mode '" .. m.key .. "' is indistinguishable from an earlier one")
    seen[sig] = m.key
  end
  A.eq(ML.VIEWER_MODES[ML.VIEWER_DEFAULT].key, "full",
    "the default mode must be the one that withholds nothing")
end)

H.test("viewer: a mode with no counts emits NO count item and costs exactly the reserve", function()
  -- Two claims, and the second is the one that could quietly be wrong: not
  -- drawing the count has to also stop RESERVING for it, or `motion` would be
  -- a narrower-looking column with a hole in it.
  local ents = { entry(6, { 1, 2 }, 42) }
  local full = ML.input_rows{ region_w = 200, region_h = 400, entries = ents,
                              mode = ML.VIEWER_FULL }
  local motion = ML.input_rows{ region_w = 200, region_h = 400, entries = ents,
                                mode = ML.VIEWER_MOTION }
  local function count_items(rs)
    local n = 0
    for _, it in ipairs(rs.rows[1].items) do if it.kind == "count" then n = n + 1 end end
    return n
  end
  A.eq(count_items(full), 1, "full mode must carry a hold count")
  A.eq(count_items(motion), 0, "motion mode must not emit a count item at all")

  local M = ML.METRICS
  local saved = ML.default_input_margin_px(ML.VIEWER_FULL)
              - ML.default_input_margin_px(ML.VIEWER_MOTION)
  local expect = ML.GROUP_GAP_PX + M.count_reserve_px
  A.ok(math.abs(saved - expect) < 1e-9,
    string.format("dropping the count saved %.2fpx, expected %.2f", saved, expect))
end)

H.test("viewer: 'idle' is the entry where the player did nothing, and only that", function()
  A.eq(ML.is_idle(entry(5, {}, 30)), true, "neutral stick, no buttons")
  A.eq(ML.is_idle(entry(6, {}, 30)), false, "a direction is not idle")
  A.eq(ML.is_idle(entry(5, { 4 }, 30)), false, "a button is not idle")
  A.eq(ML.is_idle(nil), true, "a missing entry cannot be an input")
end)

H.test("viewer: the modes that drop idle entries drop THOSE entries and keep the rest", function()
  local ents = { entry(5, {}, 40), entry(2, {}, 3), entry(5, { 3 }, 5),
                 entry(5, {}, 120), entry(6, { 1 }, 2) }
  local kept = ML.visible_entries(ents, ML.VIEWER_FULL)
  A.eq(#kept, 5, "full mode must keep every entry, idle included")
  for _, mode in ipairs({ ML.VIEWER_MOTION, ML.VIEWER_TIMING }) do
    local out = ML.visible_entries(ents, mode)
    A.eq(#out, 3, ML.VIEWER_MODES[mode].key .. ": expected the two idle rows dropped")
    for _, e in ipairs(out) do
      A.eq(ML.is_idle(e), false,
        ML.VIEWER_MODES[mode].key .. " kept an idle entry")
    end
    -- ORDER IS PRESERVED. A filter that reversed or reordered would put the
    -- newest input somewhere other than next to the heading, which for a
    -- non-scrolling column is the one row that must not move.
    A.eq(out[1].direction, 2)
    A.eq(out[3].direction, 6)
  end
end)

H.test("viewer: an illegal mode is 'full', never a viewer the panel could not produce", function()
  -- The same contract as an illegal placement choice. A stale settings file, a
  -- build whose mode enum has moved on, or a read-back that arrived as nil,
  -- must all land on the mode that withholds nothing.
  for _, junk in ipairs({ 0, -1, 99, 2.5, "motion", true }) do
    A.eq(ML.viewer_mode(junk).key, "full",
      "junk mode " .. tostring(junk) .. " did not fall back")
  end
  A.eq(ML.viewer_mode(nil).key, "full", "an absent mode must be full")
  -- and a nil mode must size a column as full does, or the first frame before
  -- the shell has laid out would be a column too NARROW for what it draws.
  A.eq(ML.default_input_margin_px(nil), ML.default_input_margin_px(ML.VIEWER_FULL))
end)

H.test("viewer: the 'shown' cap bounds the rows BELOW what the height allows", function()
  -- The cap and the height limit are two different bounds and the tighter one
  -- has to win. A tall column with `shown = 4` showing forty rows is the
  -- setting silently not working.
  local ents = {}
  for i = 1, 40 do ents[i] = entry(5, { 1 }, i) end
  local w = ML.default_input_margin_px(ML.VIEWER_FULL)
  local uncapped = ML.input_rows{ region_w = w, region_h = 4000, entries = ents }
  A.ok(uncapped.capacity > 4, "the control must not already be limited by height")
  local capped = ML.input_rows{ region_w = w, region_h = 4000, entries = ents, max_rows = 4 }
  A.eq(capped.capacity, 4, "the cap did not bound the rows")
  A.same(violations(capped, w), {}, "capping changed the row layout")
  -- A short column is still bounded by its height, cap or no cap.
  local short = ML.input_rows{ region_w = w, region_h = 60, entries = ents, max_rows = 40 }
  A.ok(short.capacity < 40, "the height limit stopped applying once a cap was set")
  A.ok(short.used_h <= 60 + 1e-9, "capped rows ran past the column")
  -- 0 and nil both mean "as many as fit", not "none".
  A.eq(ML.input_rows{ region_w = w, region_h = 4000, entries = ents, max_rows = 0 }.capacity,
       uncapped.capacity, "max_rows = 0 must mean unbounded, not empty")
end)

H.test("viewer: no overlap in ANY mode, at ANY column width", function()
  -- The width sweep, per mode. `motion` changes the packing arithmetic (the
  -- count's slot stops being subtracted), so a width that is safe in `full` is
  -- not automatically safe in it -- which is the whole reason this is swept
  -- again rather than assumed to follow.
  for mode = 1, ML.VIEWER_COUNT do
    local worst = {}
    local w = 20
    while w <= 260 do
      local rs = ML.input_rows{
        region_w = w, region_h = 400, mode = mode,
        entries = { entry(5, { 1, 2, 3, 4, 5, 6 }, 999),
                    entry(3, { 1, 2, 3, 4, 5 }, 120),
                    entry(7, { 6 }, 4), entry(5, {}, 300) },
      }
      local v = violations(rs, w)
      if #v > 0 then worst[#worst + 1] = string.format("w=%.0f: %s", w, v[1]) end
      w = w + 1
    end
    A.same(worst, {}, ML.VIEWER_MODES[mode].key .. " overlaps at some column width")
  end
end)

-- ------------------------------------------------------------------ lanes
--
-- A lane is a named point in the frame at which the driver bytes were read.
-- What is protected here is that choosing one never changes a WIDTH -- the
-- setting must not be able to move the game image, which is the same rule the
-- fixed column exists for.

H.test("lanes: the three choices are three different answers, and only one marks", function()
  local seen = {}
  for i = 1, ML.LANE_COUNT do
    local c = ML.LANE_CHOICES[i]
    local sig = c.key .. "/" .. c.draws .. "/" .. tostring(c.marks)
    A.eq(seen[sig], nil, "lane choice '" .. c.key .. "' duplicates an earlier one")
    seen[sig] = true
  end
  A.eq(ML.LANE_COUNT, 3)
  A.eq(ML.LANE_CHOICES[ML.LANE_HUMAN].draws,  "human")
  A.eq(ML.LANE_CHOICES[ML.LANE_ENGINE].draws, "engine")
  -- `both` is NOT a third lane: it draws the engine rows and marks the ones
  -- that differed. Drawing something else would need a second column, and the
  -- column width is fixed.
  A.eq(ML.LANE_CHOICES[ML.LANE_BOTH].draws, "engine",
    "`both` must draw the engine lane -- it is a mark, not a third lane")
  local marking = 0
  for i = 1, ML.LANE_COUNT do
    if ML.LANE_CHOICES[i].marks then marking = marking + 1 end
  end
  A.eq(marking, 1, "exactly one choice may mark disagreements")
  A.eq(ML.LANE_CHOICES[ML.LANE_DEFAULT].key, "engine",
    "the default must stay ENGINE -- it is what the margins showed before lanes")
end)

H.test("lanes: an illegal choice is the default, never a lane the panel cannot draw", function()
  for _, junk in ipairs({ 0, -1, 99, 2.5, "engine", true }) do
    A.eq(ML.lane_choice(junk).key, "engine",
      "junk lane " .. tostring(junk) .. " did not fall back")
  end
  A.eq(ML.lane_choice(nil).key, "engine", "an absent lane must be the default")
end)

H.test("lanes: choosing a lane costs NO width, in any mode, with or without the pad", function()
  -- THE PROPERTY THAT KEEPS THIS SETTING SAFE. `both` adds a 2px rule inside
  -- the column's existing gutter; it reserves nothing. If a lane ever did claim
  -- width, the game image would move when you changed the setting -- exactly
  -- what the fixed column was introduced to stop.
  for i = 1, ML.LANE_COUNT do
    A.eq(ML.lane_extra_px(i), 0, ML.LANE_CHOICES[i].key .. " claimed width")
  end
  for mode = 1, ML.VIEWER_COUNT do
    for _, pad_on in ipairs({ false, true }) do
      local base = ML.default_input_margin_px(mode, pad_on)
      for i = 1, ML.LANE_COUNT do
        A.eq(base + ML.lane_extra_px(i), base,
          string.format("%s/%s/pad=%s: the lane moved the floor",
            ML.VIEWER_MODES[mode].key, ML.LANE_CHOICES[i].key, tostring(pad_on)))
      end
    end
  end
end)

-- --------------------------------------------------- the 6-button cluster
--
-- `layout` mode's pad. The thing being protected is that six cells at fixed
-- positions stay six cells at fixed positions: the request was "an image of
-- the classic 6 button layout", and a cluster whose cells move when you press
-- one is not an image of anything.

H.test("pad: the pad is ORTHOGONAL to the mode -- nine combinations, not four", function()
  -- THE POINT OF THE TOGGLE. As a fourth mode the pad was reachable only with
  -- `timing`'s rows; the property worth asserting is that every mode can now
  -- have it, and that asking for the geometry does not depend on the mode at
  -- all. pad_cluster takes no mode argument -- that is checked by it working
  -- here without one.
  local seen = 0
  for mode = 1, ML.VIEWER_COUNT do
    for _, pad_on in ipairs({ false, true }) do
      local floor = ML.default_input_margin_px(mode, pad_on)
      A.ok(ML.FIXED_INPUT_COLUMN_PX + 1e-9 >= floor,
        string.format("%s pad=%s: floor %.0f exceeds the fixed column",
          ML.VIEWER_MODES[mode].key, tostring(pad_on), floor))
      seen = seen + 1
    end
  end
  A.eq(seen, 6, "expected every mode x pad combination to be reachable")
  A.eq(ML.VIEWER_COUNT, 3, "the mode radio is three again")
  A.eq(ML.pad_cluster(ML.FIXED_INPUT_COLUMN_PX).ok, true,
    "the cluster must be computable without naming a mode")
end)

H.test("pad: the legacy mode 4 migrates to `timing` WITH the pad on", function()
  -- A phobos checkout can run against an older shell binary that still
  -- publishes viewer_mode = 4. Clamping it to `full` would silently change BOTH
  -- axes; the faithful reading is what mode 4 drew.
  A.eq(ML.viewer_mode(ML.VIEWER_LEGACY_LAYOUT).key, "timing",
    "legacy mode 4 must keep the rows it drew")
  A.eq(ML.pad_enabled(nil, ML.VIEWER_LEGACY_LAYOUT), true,
    "legacy mode 4 must keep the pad it drew")
  -- A current shell publishes the boolean and it wins outright.
  A.eq(ML.pad_enabled(false, ML.VIEWER_LEGACY_LAYOUT), false,
    "an explicit published value must beat the legacy inference")
  A.eq(ML.pad_enabled(true, ML.VIEWER_FULL), true)
  -- Absent everything is the default, which is OFF.
  A.eq(ML.pad_enabled(nil, nil), ML.PAD_DEFAULT)
  A.eq(ML.PAD_DEFAULT, false, "the pad must default off -- it adds to the column")
end)

H.test("pad: it costs HEIGHT and no width, and the cost is rows", function()
  -- The trade, stated as numbers so "about three rows" is measured. Width first:
  -- the block and the row grid STACK, so the floor is the wider of the two and
  -- never their sum.
  local M = ML.METRICS
  for mode = 1, ML.VIEWER_COUNT do
    local without = ML.default_input_margin_px(mode, false)
    local with    = ML.default_input_margin_px(mode, true)
    A.ok(with >= without, "the pad cannot make a column narrower")
    A.ok(with <= ML.FIXED_INPUT_COLUMN_PX + 1e-9,
      ML.VIEWER_MODES[mode].key .. ": the pad pushed the floor past the fixed width")
  end
  -- Height: a real column, and the pad must cost at least one row and leave at
  -- least one. A pad that ate the whole column would be a worse bug than a
  -- missing pad.
  local H_PX = 400
  for mode = 1, ML.VIEWER_COUNT do
    local n0 = ML.rows_for_height(H_PX, mode, false)
    local n1 = ML.rows_for_height(H_PX, mode, true)
    A.ok(n0 > n1, ML.VIEWER_MODES[mode].key .. ": the pad cost no rows at all")
    A.ok(n1 > 0, ML.VIEWER_MODES[mode].key .. ": the pad left no room for rows")
  end
  -- And a column too short for the pad reports NO rows rather than a negative
  -- count -- the renderer drops rows to pay for it, and must not go past zero.
  A.eq(ML.rows_for_height(40, ML.VIEWER_FULL, true), 0)
  A.ok(ML.pad_block_h_px() > 0, "the pad must cost some height")
end)

H.test("pad: it is the ARCADE layout -- LP MP HP over LK MK HK, in two rows of three",
  function()
    -- The one fact the mode exists to communicate. Written out per cell rather
    -- than as a loop mirroring the generator, because a loop that reproduces
    -- the arithmetic would agree with a transposed cluster.
    local c = ML.pad_cluster(ML.FIXED_INPUT_COLUMN_PX)
    A.eq(#c.cells, 6)
    for i = 1, 6 do A.eq(c.cells[i].button, i, "cell " .. i .. " holds the wrong button") end
    -- top row: the three punches, left to right, all sharing a y
    A.eq(c.cells[1].y, c.cells[2].y); A.eq(c.cells[2].y, c.cells[3].y)
    A.ok(c.cells[1].x < c.cells[2].x and c.cells[2].x < c.cells[3].x,
      "the punches are not left-to-right")
    -- bottom row: the three kicks, same x's as the punches above them
    A.eq(c.cells[4].y, c.cells[5].y); A.eq(c.cells[5].y, c.cells[6].y)
    A.ok(c.cells[4].y > c.cells[1].y, "the kicks are not BELOW the punches")
    A.eq(c.cells[4].x, c.cells[1].x, "LK is not under LP")
    A.eq(c.cells[5].x, c.cells[2].x, "MK is not under MP")
    A.eq(c.cells[6].x, c.cells[3].x, "HK is not under HP")
  end)

H.test("pad: COLUMN carries strength, ROW carries punch/kick -- and LP/LK share a colour",
  function()
    -- The canonical scheme, and the thing that would silently regress if the
    -- renderer ever re-derived strength from a button index. Written per cell
    -- rather than as a loop mirroring the generator.
    local c = ML.pad_cluster(ML.FIXED_INPUT_COLUMN_PX)
    local want = { "light", "medium", "heavy", "light", "medium", "heavy" }
    for i = 1, 6 do
      A.eq(c.cells[i].strength, want[i], "cell " .. i .. " has the wrong strength")
    end
    -- The pair that macro_editor_panel.cpp warns about: same colour here, and
    -- that is CORRECT because the row tells them apart.
    A.eq(c.cells[1].strength, c.cells[4].strength, "LP and LK must share a strength")
    A.eq(c.cells[1].kick, false, "LP is not a kick")
    A.eq(c.cells[4].kick, true,  "LK is a kick")
    A.ok(c.cells[1].y ~= c.cells[4].y,
      "LP and LK share a colour, so they MUST NOT share a row -- that is the "
      .. "only thing telling them apart")
    A.eq(#ML.PAD_STRENGTHS, 3, "three strengths, three colours")
  end)

H.test("pad: START sits right of the cluster and overlaps nothing", function()
  local c = ML.pad_cluster(ML.FIXED_INPUT_COLUMN_PX)
  A.eq(c.ok, true)
  local rightmost = 0
  for i = 1, 6 do
    local e = c.cells[i].x + c.cells[i].w
    if e > rightmost then rightmost = e end
  end
  A.ok(c.start_x >= rightmost, "START must start right of every cell")
  -- Vertically centred on the cluster, so it reads as part of the same panel.
  A.ok(math.abs((c.start_y + c.start_w / 2) - c.h / 2) < 1e-9,
    "START is not centred on the cluster")
  A.ok(c.start_x + c.start_w <= ML.FIXED_INPUT_COLUMN_PX - ML.EDGE_PAD_PX + 1e-9,
    "START ran past the column's gutter")
end)

H.test("pad: no two cells overlap, and the whole block stays inside the column", function()
  -- The same property violations() checks for a row, for the block. Swept over
  -- widths because a cluster is correct at the width its author looked at.
  local w = ML.FIXED_INPUT_COLUMN_PX
  while w <= 400 do
    for _, mirror in ipairs({ false, true }) do
      local c = ML.pad_cluster(w, nil, mirror)
      A.eq(c.ok, true, string.format("w=%.0f mirror=%s: the block should fit", w,
        tostring(mirror)))
      local items = { { x = c.start_x, y = c.start_y, w = c.start_w, h = c.start_w } }
      for _, cell in ipairs(c.cells) do items[#items + 1] = cell end
      for i = 1, #items do
        local a = items[i]
        A.ok(a.x >= -1e-9 and a.x + a.w <= w + 1e-9,
          string.format("w=%.0f: an item ran outside the column (%.1f..%.1f)",
            w, a.x, a.x + a.w))
        for j = i + 1, #items do
          local b = items[j]
          A.eq(ML.overlaps(a, b), false,
            string.format("w=%.0f mirror=%s: two pad items overlap", w, tostring(mirror)))
        end
      end
    end
    w = w + 1
  end
end)

H.test("pad: the block FITS the fixed column, with slack -- and that can fail", function()
  -- THE CHECK THAT BINDS THE NEW METRIC TO SOMETHING REAL. pad_btn_px is a
  -- design choice, so the thing worth asserting is not its value but that the
  -- column it is drawn in can hold it. The two sides are independent:
  -- FIXED_INPUT_COLUMN_PX was derived from the ROW's grid and knows nothing
  -- about the cluster.
  local need = ML.pad_block_px() + 2 * ML.EDGE_PAD_PX
  A.ok(ML.FIXED_INPUT_COLUMN_PX + 1e-9 >= need,
    string.format("the pad block needs %.0fpx and the fixed column is %.0f",
      need, ML.FIXED_INPUT_COLUMN_PX))
  A.eq(need, ML.default_input_margin_px(ML.VIEWER_MOTION, true),
    "with the pad on, the floor is not the pad block -- it is sized for the wrong thing")

  -- Perturbed: a bigger cell must be REPORTED as not fitting, not clipped.
  local big = {}
  for k, v in pairs(ML.METRICS) do big[k] = v end
  big.pad_btn_px = 48.0
  A.ok(ML.pad_block_px(big) + 2 * ML.EDGE_PAD_PX > ML.FIXED_INPUT_COLUMN_PX,
    "a 48px cell should not fit -- this check cannot fail as written")
  A.eq(ML.pad_cluster(ML.FIXED_INPUT_COLUMN_PX, big).ok, false,
    "a block too wide for the column was reported as fitting")
end)

H.test("pad: the cells do not move with what is pressed -- there is nothing to press",
  function()
    -- Stated as a type fact rather than a behavioural one, because it is: the
    -- cluster is a function of (width, mode, metrics, mirror) and takes no
    -- entry at all. Two calls with the same arguments are the same cluster,
    -- which is what makes "lit" a per-cell tint rather than a relayout.
    local a = ML.pad_cluster(ML.FIXED_INPUT_COLUMN_PX)
    local b = ML.pad_cluster(ML.FIXED_INPUT_COLUMN_PX)
    for i = 1, 6 do
      A.eq(a.cells[i].x, b.cells[i].x)
      A.eq(a.cells[i].y, b.cells[i].y)
    end
    -- and every cell is the same size, so no button can look "bigger"
    for i = 1, 6 do
      A.eq(a.cells[i].w, a.cells[1].w)
      A.eq(a.cells[i].h, a.cells[1].h)
    end
  end)

H.test("pad: a right-hand column is a true reflection of a left-hand one", function()
  -- The same assertion input_rows gets, and it catches the same defect: a
  -- mirror applied to the cells but not to the stick, which leaves the two
  -- overlapping in the middle of the column.
  local W = ML.FIXED_INPUT_COLUMN_PX
  local l = ML.pad_cluster(W, nil, false)
  local r = ML.pad_cluster(W, nil, true)
  A.eq(r.start_x, W - (l.start_x + l.start_w), "START was not reflected")
  for i = 1, 6 do
    A.eq(r.cells[i].x, W - (l.cells[i].x + l.cells[i].w),
      "cell " .. i .. " was not reflected")
    A.eq(r.cells[i].y, l.cells[i].y, "the reflection is horizontal only")
  end
  -- START ends up on the OUTSIDE of a right-hand column, which is the point of
  -- mirroring: the two panels face each other.
  A.ok(l.start_x > l.cells[3].x, "left column: START should sit right of the cluster")
  A.ok(r.start_x < r.cells[1].x, "right column: START should be at the far edge")
end)

H.test("pad: a column too narrow shows NO cluster rather than a clipped one", function()
  -- A half-drawn cabinet still looks like a button layout, and it is the wrong
  -- one. Dropping it whole is the same rule a too-thin margin follows.
  local need = ML.pad_block_px() + 2 * ML.EDGE_PAD_PX
  A.eq(ML.pad_cluster(need).ok, true, "the exact fit must fit")
  A.eq(ML.pad_cluster(need - 1).ok, false,
    "one pixel under must be refused")
  A.eq(#ML.pad_cluster(need - 1).cells, 0,
    "a refused cluster must emit no cells")
  A.eq(ML.pad_cluster(0).ok, false)
end)

-- ------------------------------------------------------------------ chips

H.test("chips: a band wraps its chips and none of them overlap", function()
  local items = {}
  for i = 1, 14 do items[i] = { text = "chip " .. i } end
  local band_w, band_h = 640, 60
  local c = ML.chips{ band_w = band_w, band_h = band_h, items = items }
  A.ok(#c.lines > 1, "expected wrapping")
  local seen = {}
  for _, line in ipairs(c.lines) do
    for _, ch in ipairs(line) do
      A.ok(ch.x >= -1e-9 and ch.x + ch.w <= band_w + 1e-9,
        string.format("chip '%s' leaves the band (x=%.2f w=%.2f)", ch.text, ch.x, ch.w))
      A.ok(ch.y + ch.h <= band_h + 1e-9, "chip below the band")
      for _, o in ipairs(seen) do
        if ML.overlaps(ch, o) then
          error("chips '" .. ch.text .. "' and '" .. o.text .. "' overlap", 2)
        end
      end
      seen[#seen + 1] = ch
    end
  end
end)

H.test("chips: a band too short reports the overflow instead of drawing over the game", function()
  local items = {}
  for i = 1, 30 do items[i] = { text = "legend item " .. i } end
  local c = ML.chips{ band_w = 300, band_h = 26, items = items }
  A.ok(c.overflow > 0, "expected chips to be reported as not shown")
  A.eq(#c.lines, 1, "only one line fits in a 26px band")
end)

H.test("chips: chips_height_for tells a publisher what band to ask for", function()
  local items = {}
  for i = 1, 14 do items[i] = { text = "chip " .. i } end
  local need = ML.chips_height_for(640, items)
  local c = ML.chips{ band_w = 640, band_h = need, items = items }
  A.eq(c.overflow, 0, "the height it asked for should fit everything")
end)

-- ----------------------------------------------------------------- config

--[[
  THE CONFIG SWEEP. The no-overlap guarantee used to have to hold for one
  layout; configurable, it has to hold across the config space. These build
  every placement combination the menu can produce, cross it with every
  thickness choice and a range of window sizes including degenerate ones, and
  assert the same invariant on all of them.

  It is a big cross product on purpose. The cases that break a layout are not
  the ones anyone sets on purpose -- they are all four margins on at 480x360,
  a 300px band on a 320px-tall window, and both input columns pointed at the
  same side.
]]

local function opts_from(place, thick, shrink)
  local o = {}
  o.margin_inputs_p1 = place[1]
  o.margin_inputs_p2 = place[2]
  o.margin_legend    = place[3]
  o.margin_thick_left, o.margin_thick_right = thick[1], thick[2]
  o.margin_thick_top,  o.margin_thick_bottom = thick[3], thick[4]
  o.margin_shrink_game = shrink
  return o
end

local SIZES = {
  { 1136, 662 }, { 1920, 1080 }, { 1280, 720 }, { 800, 600 }, { 700, 700 },
  { 640, 480 }, { 480, 360 }, { 400, 320 }, { 340, 260 }, { 200, 150 },
  { 2560, 1080 }, { 900, 1400 }, { 60, 40 }, { 1, 1 },
}

H.test("config: no shown margin overlaps the game or another margin, ANYWHERE in the config space", function()
  -- THE VIEWER MODE IS IN THE CROSS PRODUCT, not checked beside it. It changes
  -- what an Auto input column ASKS FOR (`motion` needs ~28px less), so it is a
  -- config axis in exactly the sense the other three are, and a mode swept on
  -- its own at one window size would miss the case this sweep exists for: a
  -- narrower ask changing which side survives its floor on a small window.
  local combos, checked = 0, 0
  for p1 = 1, ML.PLACE_COUNT do
    for p2 = 1, ML.PLACE_COUNT do
      for lg = 1, ML.PLACE_COUNT do
        -- THICKNESS SETS. 1 is Default (the FIXED column width), 9 is Auto
        -- (size-to-content); 2..8 are the fixed pixel steps. Both ends of the
        -- list are swept because they resolve through different branches, and
        -- because the fixed default is the one that can now be WIDER than the
        -- window -- which is exactly the drop/clamp case this sweep exists for.
        for _, thick in ipairs({ { 1, 1, 1, 1 }, { 8, 8, 8, 8 }, { 2, 2, 2, 2 },
                                 { 1, 8, 2, 5 }, { 9, 9, 9, 9 }, { 1, 9, 8, 1 } }) do
          for _, shrink in ipairs({ ML.SHRINK_DEFAULT, ML.SHRINK_NEVER }) do
            for vm = 1, ML.VIEWER_COUNT do
              combos = combos + 1
              local options = opts_from({ p1, p2, lg }, thick, shrink)
              for _, s in ipairs(SIZES) do
                local P = ML.plan{ avail_w = s[1], avail_h = s[2],
                                   options = options, viewer_mode = vm }
                checked = checked + 1
                no_overlap(P.layout, string.format(
                  "place(%d,%d,%d) thick(%d,%d,%d,%d) shrink=%d viewer=%s @ %dx%d",
                  p1, p2, lg, thick[1], thick[2], thick[3], thick[4], shrink,
                  ML.VIEWER_MODES[vm].key, s[1], s[2]))
                -- and the game never leaves the region it was given
                local g = P.layout.game
                A.ok(g.x >= -1e-9 and g.y >= -1e-9
                     and g.x + g.w <= s[1] + 1e-9 and g.y + g.h <= s[2] + 1e-9,
                  "the game left the content region")
                A.ok(g.w >= -1e-9 and g.h >= -1e-9, "negative game size")
              end
            end
          end
        end
      end
    end
  end
  -- Non-vacuity: a sweep that silently checked nothing passes every assertion
  -- in it. 6 placements cubed x 4 thickness sets x 2 shrink modes x 3 viewer
  -- modes x 14 sizes.
  A.eq(combos, 6 * 6 * 6 * 6 * 2 * ML.VIEWER_COUNT,
    "the placement cross product did not build")
  A.eq(checked, combos * #SIZES, "sizes were not swept for every combination")
  A.ok(ML.VIEWER_COUNT >= 2,
    "with one viewer mode this axis would be swept vacuously")
  -- Non-vacuity on the thickness axis too: both the Default and the Auto
  -- branches must actually be reachable, or half the sweep is one branch
  -- checked six times.
  A.ok(ML.THICK_DEFAULT ~= ML.THICK_AUTO,
    "Default and Auto must be different choices for this sweep to mean anything")
  A.ok(ML.THICK_COUNT >= ML.THICK_AUTO, "Auto must be inside the choice list")
end)

H.test("config: the viewer mode reaches the Auto thickness, and ONLY the Auto thickness", function()
  -- Picking a fixed thickness has to mean what it says. If the mode leaked
  -- into a fixed choice, "200px" would silently be a different width in
  -- `motion` -- and a setting that does not do what it is labelled is worse
  -- than one that is missing.
  local auto  = opts_from({ 1, 1, 6 },
                          { ML.THICK_AUTO, ML.THICK_AUTO, 1, 1 }, ML.SHRINK_DEFAULT)
  local fixed = opts_from({ 1, 1, 6 }, { 6, 6, 1, 1 }, ML.SHRINK_DEFAULT)  -- 200px
  local a_full   = ML.resolve(auto, nil, ML.VIEWER_FULL)
  local a_motion = ML.resolve(auto, nil, ML.VIEWER_MOTION)
  A.ok(a_motion.want.left < a_full.want.left,
    string.format("Auto ignored the mode: %.1f vs %.1f", a_motion.want.left, a_full.want.left))
  A.eq(a_full.want.left, ML.default_input_margin_px(ML.VIEWER_FULL))
  A.eq(a_motion.want.left, ML.default_input_margin_px(ML.VIEWER_MOTION))

  local f_full   = ML.resolve(fixed, nil, ML.VIEWER_FULL)
  local f_motion = ML.resolve(fixed, nil, ML.VIEWER_MOTION)
  A.eq(f_full.want.left, ML.THICK_PX[6], "a fixed thickness must be the number chosen")
  A.eq(f_motion.want.left, f_full.want.left,
    "the viewer mode must not move a fixed thickness")
end)

H.test("config: the viewer mode is NOT a training setting -- it has one writer", function()
  -- The split that keeps the training menu and the shell's viewer panel from
  -- becoming two writers of one fact. Nothing in MENU_ITEMS may name the
  -- viewer, and putting a viewer key in the options table must change nothing.
  for _, item in ipairs(ML.MENU_ITEMS) do
    A.ok(item.option:find("viewer") == nil,
      "the training menu must not own a viewer setting: " .. item.option)
    A.ok(item.kind == "place" or item.kind == "thick" or item.kind == "shrink",
      "unexpected menu item kind: " .. tostring(item.kind))
  end
  local plain  = ML.resolve({}, nil, ML.VIEWER_FULL)
  local salted = ML.resolve({ margin_viewer_mode = ML.VIEWER_MOTION,
                              viewer_mode = ML.VIEWER_MOTION }, nil, ML.VIEWER_FULL)
  A.eq(salted.want.left, plain.want.left,
    "a viewer key in the settings file changed the layout -- that is a second writer")
end)

H.test("config: two panels on the same side is a LOUD failure, not a quiet stack", function()
  -- Both input columns pointed at the left. The one thing that must not
  -- happen is one drawing over the other with nobody told.
  local cfg = ML.resolve{ margin_inputs_p1 = 2, margin_inputs_p2 = 2 }  -- both "left"
  A.eq(cfg.ok, false, "a double booking must not resolve as ok")
  A.eq(cfg.content.left, nil, "neither panel may win the tie")
  A.eq(#cfg.errors, 1)
  A.eq(cfg.errors[1].region, "left")
  A.ok(cfg.errors[1].message:find("inputs_p1") ~= nil
       and cfg.errors[1].message:find("inputs_p2") ~= nil,
    "the message must name both panels, got: " .. cfg.errors[1].message)
  -- and the region still gets space, so the message has somewhere to appear
  A.ok(cfg.want.left > 0, "a conflicted region must still reserve room for its message")
end)

H.test("config: the defaults, with NO options at all, are the feature working", function()
  -- The path that has to be good. Someone who never opens the menu gets P1's
  -- inputs on the left, P2's on the right and the legend along the bottom.
  local cfg = ML.resolve(nil)
  A.eq(cfg.ok, true)
  A.eq(cfg.content.left, "inputs_p1")
  A.eq(cfg.content.right, "inputs_p2")
  A.eq(cfg.content.bottom, "legend")
  A.eq(cfg.content.top, nil)
  A.eq(cfg.allow_shrink, true)
  local P = ML.plan{ avail_w = 1136, avail_h = 662 }
  A.ok(P.layout.regions.left.shown and P.layout.regions.right.shown
       and P.layout.regions.bottom.shown, "the default layout must actually show them")
  no_overlap(P.layout, "defaults")
end)

H.test("config: junk in the settings file cannot arm a layout the menu could not produce", function()
  local cfg = ML.resolve{
    margin_inputs_p1 = 99, margin_inputs_p2 = -3, margin_legend = "left",
    margin_thick_left = 0, margin_shrink_game = 4.5,
  }
  A.eq(cfg.ok, true, "junk should fall back, not conflict")
  A.eq(cfg.content.left, "inputs_p1", "an illegal choice must resolve to the default")
  A.eq(cfg.content.right, "inputs_p2")
  A.eq(cfg.allow_shrink, true)
end)

H.test("config: 'never shrink the game' NEVER shrinks the game, by a single pixel", function()
  -- The promise the option makes, checked against the same window sizes the
  -- sweep uses. Margins may only spend the letterbox/pillarbox the aspect-fit
  -- was already wasting.
  for _, s in ipairs(SIZES) do
    local bare = ML.compute{ avail_w = s[1], avail_h = s[2] }
    local P = ML.plan{ avail_w = s[1], avail_h = s[2],
                       options = opts_from({ 1, 1, 1 }, { 8, 8, 8, 8 }, ML.SHRINK_NEVER) }
    local label = string.format("%dx%d locked", s[1], s[2])
    A.ok(math.abs(bare.game.w - P.layout.game.w) < 1e-6,
      label .. ": game width moved " .. bare.game.w .. " -> " .. P.layout.game.w)
    A.ok(math.abs(bare.game.h - P.layout.game.h) < 1e-6,
      label .. ": game height moved " .. bare.game.h .. " -> " .. P.layout.game.h)
    no_overlap(P.layout, label)
  end
end)

-- ---------------------------------------------- the committed size, and FILL
--
-- THE PHOTOGRAPH THESE WERE WRITTEN FROM:
-- ~/Documents/screencaps4claude/2026-08-08_01-38.png, measured pixel-for-pixel
-- (the ImGui game-view background is (12,12,14) and the band is (16,16,20), so
-- the three rects can be read straight off the file):
--
--   content region  1270 x 901
--   game drawn      384 x 224 at x=444 -- EXACTLY 1x native, i.e. Video > Game
--                   size = 1x, not the `auto` the config file still records
--   bottom band     52 px, granted
--   left / right    DROPPED, "no room (game locked)"
--   the rest        ~90% of the window, flat black
--
-- Every number was the old rule working as written. The zoom had handed back
-- 886 x 677 px and the layout could not see it, because its budget came from
-- the aspect fit rather than from the size the game was actually drawn at.
local SHOT = { w = 1270, h = 901 }              -- the measured content region
local SHOT_GAME = { w = 384, h = 224 }          -- the measured drawn game (1x)

-- The photographed configuration: P1/P2 default (left/right, fixed width),
-- legend default (bottom) at Auto thickness, and the game locked.
local function shot_options(thick_bottom)
  return opts_from({ 1, 1, 1 }, { 1, 1, 1, thick_bottom or ML.THICK_AUTO },
                   ML.SHRINK_NEVER)
end

H.test("committed size: THE PHOTOGRAPHED BUG -- a locked game keeps the columns it dropped", function()
  -- Without the commitment the module reproduces the photograph exactly, which
  -- is what makes this a regression test rather than an assertion about the
  -- new code: the OLD answer has to be wrong here, and visibly so.
  local before = ML.plan{ avail_w = SHOT.w, avail_h = SHOT.h,
                          options = shot_options() }
  A.eq(before.layout.regions.left.shown, false,
    "the photograph shows the left column dropped -- if this passes, the case is not reproduced")
  A.eq(before.layout.regions.right.shown, false)
  A.eq(before.layout.regions.left.reason, ML.REASON_NO_ROOM_LOCKED)
  A.ok(math.abs(before.layout.game.w - 1270) < 1e-6,
    "and the old rule reserved against a 1270px-wide game that was never drawn")

  -- Told what the game is actually drawn at, the same config keeps both.
  local after = ML.plan{ avail_w = SHOT.w, avail_h = SHOT.h,
                         options = shot_options(),
                         game_w = SHOT_GAME.w, game_h = SHOT_GAME.h }
  A.eq(after.layout.regions.left.shown, true, "the left column is still dropped")
  A.eq(after.layout.regions.right.shown, true, "the right column is still dropped")
  A.eq(after.layout.regions.left.reason, nil)
  -- and the game is exactly the size it was committed to, not the allowance
  A.ok(math.abs(after.layout.game.w - SHOT_GAME.w) < 1e-6,
    string.format("game width %.2f, wanted %.2f", after.layout.game.w, SHOT_GAME.w))
  A.ok(math.abs(after.layout.game.h - SHOT_GAME.h) < 1e-6)
  no_overlap(after.layout, "photographed config")
end)

H.test("committed size: the space the ZOOM gave back is measured, not estimated", function()
  -- The four numbers, arithmetic rather than adjectives. 1270x901 aspect-fits
  -- to 1270x740.83; the zoom then draws 384x224 inside that. So the layout is
  -- owed 1270-384 across and 901-224 down, and the old rule offered it
  -- 1270-1270 = 0 and 901-740.83 = 160.17.
  local fit_h = 1270 * 224 / 384
  A.ok(math.abs(fit_h - 740.8333) < 0.001, "the aspect fit of the photographed window")

  local P = ML.plan{ avail_w = SHOT.w, avail_h = SHOT.h, options = shot_options(),
                     game_w = SHOT_GAME.w, game_h = SHOT_GAME.h }
  local L = P.layout
  -- 886 across: 176 to each column, the remaining 534 is the game's own
  -- centring slack and lands in the two side regions, which is what they have
  -- always done with a pillarbox.
  A.ok(math.abs(L.regions.left.w + L.regions.right.w + L.game.w - SHOT.w) < 1e-6,
    "the width is not accounted for: left + game + right must be the region")
  -- 677 down, all of it to the band, because it is the only side asking to
  -- absorb it. Nothing is left over -- that is the point.
  A.ok(math.abs(L.regions.top.h + L.game.h + L.regions.bottom.h - SHOT.h) < 1e-6,
    "the height is not accounted for: top + game + bottom must be the region")
  A.ok(math.abs(L.regions.bottom.h - 677) < 1e-6,
    string.format("the band absorbed %.2f of the 677px the game left", L.regions.bottom.h))
end)

H.test("committed size: 'never shrink' still never shrinks -- now WITH a zoom", function()
  -- The promise the option makes, restated for the case that broke it. The
  -- game must come out at exactly its committed size at every window size, not
  -- merely "no smaller than the aspect fit".
  for _, s in ipairs(SIZES) do
    local P = ML.plan{ avail_w = s[1], avail_h = s[2], options = shot_options(),
                       game_w = SHOT_GAME.w, game_h = SHOT_GAME.h }
    local label = string.format("%dx%d locked at 1x", s[1], s[2])
    -- On a window too small to hold 384x224 the commitment cannot be honoured
    -- and the aspect fit is smaller; the rule is "never LARGER than committed,
    -- and never smaller than the box allows", so compare against the fit.
    local bare = ML.compute{ avail_w = s[1], avail_h = s[2] }
    local expect_w = (bare.game.w < SHOT_GAME.w) and bare.game.w or SHOT_GAME.w
    A.ok(math.abs(P.layout.game.w - expect_w) < 1e-6,
      label .. ": game width " .. P.layout.game.w .. ", wanted " .. expect_w)
    no_overlap(P.layout, label)
  end
end)

H.test("fill: AUTO absorbs the leftover, a FIXED thickness is still an exact instruction", function()
  -- The answer to "what does a thickness setting MEAN now", as two layouts
  -- that differ in nothing but that one choice.
  local auto = ML.plan{ avail_w = SHOT.w, avail_h = SHOT.h,
                        options = shot_options(ML.THICK_AUTO),
                        game_w = SHOT_GAME.w, game_h = SHOT_GAME.h }
  -- index 5 is 160px in THICK_PX
  local fixed = ML.plan{ avail_w = SHOT.w, avail_h = SHOT.h,
                         options = shot_options(5),
                         game_w = SHOT_GAME.w, game_h = SHOT_GAME.h }
  A.eq(ML.THICK_PX[5], 160, "the fixed step this case is written against moved")

  A.ok(auto.layout.regions.bottom.h > 600,
    string.format("Auto must fill: the band is %.1f", auto.layout.regions.bottom.h))
  A.ok(math.abs(fixed.layout.regions.bottom.h - 160) < 1e-6,
    string.format("160 must mean 160: the band is %.1f", fixed.layout.regions.bottom.h))
  -- A filled band is not a NARROWED one: `clamped` still measures the ask.
  A.eq(auto.layout.regions.bottom.clamped, false)
  A.eq(fixed.layout.regions.bottom.clamped, false)
  -- And the game stays centred when nothing is filling, because the leftover
  -- is then simply not spent.
  A.ok(fixed.layout.game.y > 1, "with a fixed band the game is centred, not flush")
  A.ok(auto.layout.game.y < 1e-6, "with a filling band the game sits flush against the other edge")
end)

H.test("fill: an input column's DEFAULT width is a choice, so it does NOT fill", function()
  -- The rule is "was this number the user's?", and the fixed column width was
  -- picked on purpose so the game rect does not move while you play. Auto's
  -- was not, so Auto fills. Both are read off resolve(), which is where a
  -- future editor would break it.
  local dflt = ML.resolve(opts_from({ 1, 1, 1 }, { 1, 1, 1, 1 }, ML.SHRINK_DEFAULT))
  A.eq(dflt.fill.left, false, "a fixed-width column must not grow with the window")
  A.eq(dflt.fill.right, false)
  A.eq(dflt.fill.bottom, true, "a band's Default IS its content height -- same as Auto")

  local auto = ML.resolve(opts_from({ 1, 1, 1 }, { 9, 9, 9, 9 }, ML.SHRINK_DEFAULT))
  A.eq(auto.fill.left, true, "Auto is derived, so it may absorb")

  local pinned = ML.resolve(opts_from({ 1, 1, 1 }, { 4, 4, 4, 4 }, ML.SHRINK_DEFAULT))
  A.eq(pinned.fill.left, false)
  A.eq(pinned.fill.bottom, false, "a pinned band is an instruction, not a hint")

  local off = ML.resolve(opts_from({ 6, 6, 6 }, { 9, 9, 9, 9 }, ML.SHRINK_DEFAULT))
  A.eq(off.fill.left, false, "a side nobody asked for cannot absorb anything")
end)

H.test("fill: it CANNOT rescue a dropped side, so the drop notice still fires", function()
  -- The failure this guards against is subtle and permanent: make the ask
  -- elastic and "dropped" becomes unreachable, so the notice stops firing and
  -- reads as an all-clear forever. Fill runs after settle() and only ever adds
  -- to a side already shown.
  --
  -- 800x470 with a locked game and a 200px band -- the case the existing
  -- "locked game says WHY" test uses -- with the band at Auto, i.e. filling.
  local P = ML.plan{ avail_w = 800, avail_h = 470,
                     options = opts_from({ 6, 6, 5 }, { 1, 1, 1, 6 }, ML.SHRINK_NEVER) }
  A.eq(P.layout.regions.bottom.shown, false)
  A.eq(P.layout.regions.bottom.reason, ML.REASON_NO_ROOM_LOCKED)

  -- A DROPPED SIDE THAT IS ALSO A FILLING SIDE. This is the case the `shown`
  -- half of the guard exists for and the only one that can reach it: the band
  -- is at Auto, so it asked to absorb, AND it was dropped. Without the guard it
  -- would reserve the leftover while drawing nothing -- a band that is not
  -- there, silently pushing the game off centre. So: the layout must be
  -- indistinguishable from the same window with the legend switched Off.
  local dropped = ML.plan{ avail_w = 800, avail_h = 470,
                           options = opts_from({ 6, 6, 5 }, { 1, 1, 1, ML.THICK_AUTO },
                                               ML.SHRINK_NEVER) }
  local none = ML.plan{ avail_w = 800, avail_h = 470,
                        options = opts_from({ 6, 6, 6 }, { 1, 1, 1, ML.THICK_AUTO },
                                            ML.SHRINK_NEVER) }
  A.eq(dropped.layout.regions.bottom.shown, false,
    "this case must actually drop, or it checks nothing")
  A.eq(dropped.layout.regions.bottom.reason, ML.REASON_NO_ROOM_LOCKED)
  A.ok(math.abs(dropped.layout.regions.bottom.h) < 1e-9,
    string.format("a dropped band reserved %.4f px", dropped.layout.regions.bottom.h))
  A.ok(math.abs(dropped.layout.game.y - none.layout.game.y) < 1e-9,
    string.format("a dropped band moved the game: y %.4f vs %.4f",
                  dropped.layout.game.y, none.layout.game.y))

  -- A window the game exactly fills: no letterbox, no zoom slack, nothing to
  -- absorb. Every side must still drop, and say the same thing it said before
  -- fill existed.
  local exact_h = 500
  local exact_w = exact_h * 384 / 224
  local tight = ML.plan{ avail_w = exact_w, avail_h = exact_h,
                         options = shot_options(),
                         game_w = exact_w, game_h = exact_h }
  A.eq(tight.layout.regions.left.shown, false, "a game with no leftover leaves nothing to fill")
  A.eq(tight.layout.regions.bottom.shown, false)
  A.eq(tight.layout.regions.bottom.reason, ML.REASON_NO_ROOM_LOCKED)
  A.ok(math.abs(tight.layout.game.w - exact_w) < 1e-6)
end)

H.test("fill: with nothing to absorb it is a NO-OP, byte for byte", function()
  -- The property that makes every existing spec above still correct: absent a
  -- commitment and absent any filling side, compute() must return exactly what
  -- it returned before this feature. Swept, because "identical at the size the
  -- author looked at" is how a layout change hides.
  for _, s in ipairs(SIZES) do
    local want = { left = 176, right = 176, bottom = 52 }
    local plain = ML.compute{ avail_w = s[1], avail_h = s[2], want = want }
    local filled = ML.compute{ avail_w = s[1], avail_h = s[2], want = want,
                               fill = { left = true, right = true,
                                        top = true, bottom = true } }
    -- Left and right both shown and both filling: each takes half the
    -- pillarbox, which is precisely what the region formula already handed
    -- them. The rects must be identical, not merely close.
    for _, key in ipairs({ "left", "right" }) do
      if plain.regions[key].shown and filled.regions[key].shown then
        A.ok(math.abs(plain.regions[key].w - filled.regions[key].w) < 1e-6,
          string.format("%s at %dx%d: %.4f became %.4f", key, s[1], s[2],
                        plain.regions[key].w, filled.regions[key].w))
      end
    end
    A.ok(math.abs(plain.game.w - filled.game.w) < 1e-6,
      string.format("the game moved at %dx%d", s[1], s[2]))
  end
end)

H.test("committed size: a commitment BIGGER than the basis cannot shrink a budget", function()
  -- min() is the whole guarantee, and it is the one character that would be
  -- easy to "simplify" away. A commitment larger than the min-game floors must
  -- leave Allow's budget exactly where it was, or the floors quietly stop
  -- being floors.
  local huge = { w = 100000, h = 100000 }
  for _, s in ipairs(SIZES) do
    local without = ML.compute{ avail_w = s[1], avail_h = s[2],
                                want = { left = 176, right = 176 } }
    local with = ML.compute{ avail_w = s[1], avail_h = s[2],
                             want = { left = 176, right = 176 },
                             game_w = huge.w, game_h = huge.h }
    A.eq(with.regions.left.shown, without.regions.left.shown,
      string.format("an oversized commitment changed the outcome at %dx%d", s[1], s[2]))
    A.ok(math.abs(with.regions.left.w - without.regions.left.w) < 1e-6)
  end
end)

H.test("committed size: no overlap ANYWHERE in the config space, with a zoom on", function()
  -- The sweep the safety rests on, re-run with a commitment. A zoomed game is
  -- a different shape of layout -- both axes have slack at once, which an
  -- aspect fit can never produce -- so the original sweep does not cover it.
  local checked = 0
  for _, zoom in ipairs({ 1, 2, 3 }) do
    local gw, gh = 384 * zoom, 224 * zoom
    for _, thick in ipairs({ { 1, 1, 1, 1 }, { 9, 9, 9, 9 }, { 1, 9, 8, 1 },
                             { 8, 8, 8, 8 } }) do
      for _, shrink in ipairs({ ML.SHRINK_DEFAULT, ML.SHRINK_NEVER }) do
        for _, place in ipairs({ { 1, 1, 1 }, { 6, 6, 1 }, { 1, 1, 6 },
                                 { 4, 5, 6 }, { 6, 6, 4 } }) do
          for _, s in ipairs(SIZES) do
            -- The commitment is what the shell would compute: the zoom, but
            -- never bigger than the box. Handing compute() a game larger than
            -- the window would be a caller bug, not a case.
            local fw, fh = s[1], s[1] * 224 / 384
            if fh > s[2] then fh = s[2]; fw = s[2] * 384 / 224 end
            local cw = (gw < fw) and gw or fw
            local ch = (gh < fh) and gh or fh
            local P = ML.plan{ avail_w = s[1], avail_h = s[2],
                               options = opts_from(place, thick, shrink),
                               game_w = cw, game_h = ch }
            checked = checked + 1
            no_overlap(P.layout, string.format(
              "zoom=%dx thick(%d,%d,%d,%d) shrink=%d @ %dx%d",
              zoom, thick[1], thick[2], thick[3], thick[4], shrink, s[1], s[2]))
            local g = P.layout.game
            A.ok(g.x >= -1e-9 and g.y >= -1e-9
                 and g.x + g.w <= s[1] + 1e-9 and g.y + g.h <= s[2] + 1e-9,
              "the game left the content region")
            -- and it never exceeds what it was committed to
            A.ok(g.w <= cw + 1e-6,
              string.format("the game grew past its commitment: %.3f > %.3f", g.w, cw))
          end
        end
      end
    end
  end
  A.eq(checked, 3 * 4 * 2 * 5 * #SIZES, "the sweep did not run what it says it ran")
end)

H.test("config: a locked game says WHY a margin vanished, not just that it did", function()
  -- 800x600 fits the game with pillarbox to spare horizontally but almost
  -- nothing vertically, so a locked bottom band has nowhere to go -- and the
  -- reason must point at the lock, not at the window.
  local P = ML.plan{ avail_w = 800, avail_h = 470,
                     options = opts_from({ 6, 6, 5 }, { 1, 1, 1, 6 }, ML.SHRINK_NEVER) }
  A.eq(P.layout.regions.bottom.shown, false)
  A.eq(P.layout.regions.bottom.reason, "no room (game locked)")
  local free = ML.plan{ avail_w = 800, avail_h = 470,
                        options = opts_from({ 6, 6, 5 }, { 1, 1, 1, 6 }, ML.SHRINK_ALLOW) }
  A.eq(free.layout.regions.bottom.shown, true,
    "the same band must fit once the game is allowed to shrink")
end)

H.test("drop reason: the vocabulary is a NAMED constant, because the shell mirrors it", function()
  -- These three strings are also compiled into fbneo-rr, in
  -- src/burner/margin_publish.cpp's MarginDropReasonText(), because
  -- margin_panels.cpp mirrors this module's layout at render time and now
  -- mirrors its explanation too. They travel back to Lua through
  -- margin.layout().regions.<side>.reason, so a probe compares the shell's
  -- answer against THIS module's -- one vocabulary checked against itself,
  -- rather than two dialects being translated.
  --
  -- Pinning the literals is the point: they were three inline strings inside
  -- settle(), and a mirror of a literal nobody named drifts silently. If one of
  -- these has to change, this line fails and MarginDropReasonText must change
  -- with it.
  A.eq(ML.REASON_NOT_REQUESTED,  "not requested")
  A.eq(ML.REASON_NO_ROOM,        "no room")
  A.eq(ML.REASON_NO_ROOM_LOCKED, "no room (game locked)")
  -- ...and compute() must actually be using them, or naming them changed
  -- nothing. A 1x1 window drops everything it was asked for.
  local tiny = ML.compute{ avail_w = 1, avail_h = 1, want = { left = 176 } }
  A.eq(tiny.regions.left.reason, ML.REASON_NO_ROOM)
  A.eq(tiny.regions.top.reason,  ML.REASON_NOT_REQUESTED)
end)

H.test("drop reason: 'the margins are totally gone' -- all four at once, each saying why", function()
  -- THE REPORTED CASE, reproduced. `[MEASURED 2026-08-07]` a live session had
  -- margin_shrink_game = 3 (Never) and reported that every margin had vanished,
  -- input columns and phase-tape band alike, as a bug. It was not one.
  --
  -- 1152x672 is EXACTLY the game's 384x224 aspect, so the aspect fit wastes no
  -- letterbox and no pillarbox -- and with the game locked, those bars are the
  -- entire budget. Every side that was asked for is therefore under its floor
  -- at once, which is the one shape where the old renderer drew nothing at all
  -- and so could not put a message in any margin.
  local locked = ML.plan{ avail_w = 1152, avail_h = 672,
                          options = opts_from({ 1, 1, 1 }, { 1, 1, 1, 1 }, ML.SHRINK_NEVER) }
  local dropped = 0
  for _, key in ipairs({ "left", "right", "bottom" }) do
    local r = locked.layout.regions[key]
    A.eq(r.shown, false, key .. " should have been dropped at exactly-aspect + locked")
    A.eq(r.reason, ML.REASON_NO_ROOM_LOCKED,
      key .. " must blame the lock, not the window: got " .. tostring(r.reason))
    A.ok(r.want > 0, key .. " must still report what it ASKED for -- a drop that")
    dropped = dropped + 1
  end
  A.eq(dropped, 3, "non-vacuity: three sides were asked for and all three dropped")
  -- The side nobody asked for must NOT be counted as a failure. A surface that
  -- treats "off" as "dropped" puts a permanent complaint on a correct config,
  -- and `top` is off in the default placement.
  A.eq(locked.layout.regions.top.shown, false)
  A.eq(locked.layout.regions.top.reason, ML.REASON_NOT_REQUESTED)

  -- THE CONTROL, and it is what makes the assertion above mean anything: the
  -- SAME window and the SAME thicknesses with the game unlocked bring the
  -- margins back. Without this the test would pass just as happily against a
  -- layout that dropped every side unconditionally.
  local free = ML.plan{ avail_w = 1152, avail_h = 672,
                        options = opts_from({ 1, 1, 1 }, { 1, 1, 1, 1 }, ML.SHRINK_ALLOW) }
  for _, key in ipairs({ "left", "right", "bottom" }) do
    A.eq(free.layout.regions[key].shown, true,
      key .. " must come back once the game may shrink")
    A.eq(free.layout.regions[key].reason, nil,
      key .. " is on screen, so it must carry no reason at all -- not an empty one")
  end
end)

H.test("config: a thickness that could not be honoured is REPORTED, not silently changed", function()
  -- A 300px column on a 700px window cannot have all it asked for. Getting a
  -- thinner margin is fine; not being told is not.
  local P = ML.plan{ avail_w = 700, avail_h = 500,
                     options = opts_from({ 8, 8, 6 }, { 8, 8, 1, 1 }, ML.SHRINK_ALLOW) }
  A.ok(P.layout.regions.left.shown, "expected the column to survive, thinner")
  A.eq(P.layout.regions.left.clamped, true, "a squeezed side must say it was squeezed")
  A.ok(P.layout.regions.left.w < 300, "and it must actually be thinner")
  local roomy = ML.plan{ avail_w = 1920, avail_h = 1080,
                         options = opts_from({ 8, 8, 6 }, { 8, 8, 1, 1 }, ML.SHRINK_ALLOW) }
  A.eq(roomy.layout.regions.left.clamped, false,
    "a side that got what it asked for must NOT be flagged")
end)

H.test("config: every panel switched off leaves the game exactly as it was", function()
  local off = ML.plan{ avail_w = 1136, avail_h = 662,
                       options = opts_from({ 6, 6, 6 }, { 1, 1, 1, 1 }, ML.SHRINK_DEFAULT) }
  local bare = ML.compute{ avail_w = 1136, avail_h = 662 }
  A.ok(math.abs(bare.game.w - off.layout.game.w) < 1e-6, "game width changed with all panels off")
  for _, key in ipairs(off.layout.order) do
    A.eq(off.layout.regions[key].shown, false, key .. " drawn with everything off")
    A.eq(off.layout.regions[key].reason, "not requested")
  end
end)

H.test("config: an Auto band asks for what its chips actually need", function()
  local items = {}
  for i = 1, 20 do items[i] = { text = "legend chip " .. i } end
  local need = ML.chips_height_for(1000, items)
  local cfg = ML.resolve({}, { bottom = need })
  A.ok(cfg.want.bottom >= need,
    string.format("Auto asked for %.1f but the chips need %.1f", cfg.want.bottom, need))
  local bare = ML.resolve({}, nil)
  A.eq(bare.want.bottom, ML.DEFAULT_BAND_PX,
    "with nothing published the band still needs a readable default height")
end)

H.test("config: the overlap tolerance does not switch the assertion off", function()
  -- MarginLayout.EPS exists because a margin and the game share an edge and
  -- floating point disagrees with itself about where that edge is by ~1e-14px.
  -- A tolerance that swallowed a real overlap would make every no-overlap test
  -- above vacuous, so: a rect pushed one pixel into the game must still be
  -- caught, and one pushed a hundredth of EPS must not.
  local game = { x = 100, y = 100, w = 200, h = 200 }
  A.eq(ML.overlaps({ x = 0, y = 100, w = 100, h = 200 }, game), false,
    "sharing an edge is not overlapping")
  A.eq(ML.overlaps({ x = 0, y = 100, w = 101, h = 200 }, game), true,
    "a one-pixel intrusion must be caught")
  A.eq(ML.overlaps({ x = 0, y = 100, w = 100 + ML.EPS / 100, h = 200 }, game), false,
    "a rounding-scale intrusion is not a defect")
  A.ok(ML.EPS < 1e-3, "the tolerance must stay far below anything visible")
end)

-- ------------------------------------------------- the publisher's pure half

local MG = require("scripts.ui.margin")

H.test("publisher: legend rows become chips in order, with a kind per phase", function()
  local chips = MG.legend_chips({
    { key = "startup" }, { key = "active" }, { key = "recovery" },
    { key = "free" }, { key = "committed" }, { key = "skipped" },
  })
  -- Six lane chips, then the scrub key. The count is written as the sum so a
  -- change on either side names itself in the failure rather than reading as
  -- "the number moved".
  A.eq(#chips, 6 + #MG.SCRUB_KEY_CHIPS)
  A.eq(chips[1].text, "startup")
  A.eq(chips[1].kind, "warn")
  A.eq(chips[2].kind, "bad")
  A.eq(chips[4].kind, "good")
  A.eq(chips[6].kind, "accent")
end)

H.test("publisher: an unclassified phase is 'info', not a raised error", function()
  -- A kind STRING typo is a script bug and the binding raises on it. A phase
  -- key this table has not met yet is not: the phase model gains labels, and
  -- a new one should show up uncoloured rather than take the HUD down.
  local chips = MG.legend_chips({ { key = "some_new_phase" } })
  A.eq(chips[1].kind, "info")
  A.eq(chips[1].text, "some_new_phase")
end)

H.test("publisher: no legend rows is an empty chip list, not nil", function()
  -- "Running and showing nothing" has to be expressible, or the band cannot
  -- tell it apart from "no publisher". THE SCRUB KEY MUST NOT RESURRECT IT:
  -- appending unconditionally would make an empty legend a one-line legend and
  -- that state unreachable.
  A.eq(#MG.legend_chips(nil), 0)
  A.eq(#MG.legend_chips({}), 0)
end)

-- ------------------------------------------------- the scrub ribbon's key --
--
-- The ribbon (fbneo-rr c7fb4efa2) is 3px of ink above both player blocks and
-- carries four marks: a solid rail, a thinned rail, a comb, and NO INK. The
-- band can only say that in words -- a chip is text tinted by one of five
-- kinds, with no swatch and no shape -- so these check the words.

H.test("scrub key: all four marks are named, unknown included, after the lanes",
function()
  local chips = MG.legend_chips({ { key = "startup" }, { key = "active" } })
  local n = #chips
  local k = #MG.SCRUB_KEY_CHIPS
  A.eq(n, 2 + k, "the key is appended, not merged into the lanes")

  -- The heading first, in `accent` -- which margin_publish.h says is the kind
  -- "a legend needs for 'this is the key/heading chip'".
  A.eq(chips[n - k + 1].text, "scrub:")
  A.eq(chips[n - k + 1].kind, "accent")

  -- EVERY state `Scrub.STATE` can return has to appear, and `unknown` is the
  -- one this asserts for: the blank is what an ABSENT publication looks like
  -- too, and a key listing only three marks teaches the reader that blank
  -- means "not reachable" -- the inverse of the claim the design refuses to
  -- make. Read out of the scrub module rather than typed here, so a fifth
  -- state cannot be added without this failing.
  local Scrub = require("scripts.state.scrub")
  local said = {}
  for i = n - k + 1, n do said[#said + 1] = chips[i].text end
  local joined = table.concat(said, " ")
  for _, state in pairs(Scrub.STATE) do
    A.ok(joined:find(state, 1, true) ~= nil,
      "the scrub key never names the state '" .. state .. "'")
  end

  -- LAST, not first. DrawBand's overflow ("+N") drops from the end, so a band
  -- too short to show everything must sacrifice the key before a lane name.
  A.eq(chips[n].text, MG.SCRUB_KEY_CHIPS[k].text)
end)

H.test("scrub key: no chip text can be cut by the shell's 40-byte field",
function()
  -- MARGIN_CHIP_TEXT_MAX is 40 and CopyField cuts at len >= 40, replacing the
  -- tail with "..." and printing a red "N cut" under the band. This is the
  -- check that killed the one-sentence version of this key (54 bytes) before
  -- a pixel was drawn -- the same discipline as the ADV width sweep.
  local PhaseStrip = require("scripts.ui.phase-strip")
  local chips = MG.legend_chips(PhaseStrip.legend_entries())
  A.ok(#chips > 0, "the legend is empty, so this check would pass vacuously")
  for _, c in ipairs(chips) do
    A.ok(#c.text <= MG.CHIP_TEXT_MAX,
      "chip '" .. c.text .. "' is " .. #c.text .. " bytes, over "
        .. MG.CHIP_TEXT_MAX)
  end
end)

H.test("scrub key: it costs at most one chip line, at any band width",
function()
  -- HEIGHT IS THE BINDING CONSTRAINT and this is the tripwire on it. The band
  -- asks for `chips_height_for(chips) + tape_px()` and the game gets what is
  -- left, so an extra chip LINE is 25px taken off the play area. The ribbon
  -- itself was fitted into pad_y precisely to cost nothing; its key must not
  -- quietly undo that.
  --
  -- Measured against the REAL legend, not a copy: if someone adds a lane and
  -- pushes the key over a line boundary, this fails and they get to decide,
  -- rather than the game silently losing 25px.
  --
  -- IT IS NO LONGER FREE AT 1041px, AND THAT WAS THE DECISION, not a
  -- regression that slipped past. This test used to assert equality there. On
  -- 2026-08-09 the body ribbon's airborne pair (`launched`, `jumped`) joined
  -- the legend, and `[MEASURED]` at 1041px the attribution is exact:
  --
  --     27 chips   lane chips 47px (2 lines)   with the scrub key 47px  delta 0
  --     29 chips   lane chips 47px (2 lines)   with the scrub key 72px  delta 25
  --
  -- So the lane chips are TWO LINES in both cases and it is the pair that
  -- pushes the total over the boundary; the scrub key is merely what is
  -- standing at it. Blaming the key would be the wrong reading, which is why
  -- the numbers are here rather than a shrug. The 25px is the third chip line
  -- spent deliberately so that every colour the ribbon can paint is named --
  -- see the box in scripts/ui/phase-strip.lua's build_entries.
  --
  -- WHAT IS STILL A TRIPWIRE is the sweep below: one line is the CAP. If a
  -- future addition makes the key cost two, that is a different decision and it
  -- fails here rather than silently taking 50px off the play area.
  local PhaseStrip = require("scripts.ui.phase-strip")
  local rows = PhaseStrip.legend_entries()
  local lanes_only = {}
  for _, r in ipairs(rows) do
    lanes_only[#lanes_only + 1] = { text = r.key }
  end
  local with_key = MG.legend_chips(rows)

  local function h(items, bw)
    return ML.chips_height_for(bw, items)
  end

  -- 1041 is the shell width this rig was measured at (CLAUDE.md's screenshot
  -- note). ONE line there, and pinned so a silent second one is caught.
  A.eq(h(with_key, 1041) - h(lanes_only, 1041), 25,
    "the scrub key costs exactly one chip line at the rig's 1041px band width")

  -- And BOUNDED everywhere else. One chip line is 25px (chip_h 22 + gap_y 3);
  -- the sweep asserts the key can never cost two, which is what a key that
  -- wrapped badly at some width would do.
  local one_line = 22 + 3
  local worst, worst_at = 0, 0
  for bw = 600, 2000, 1 do
    local d = h(with_key, bw) - h(lanes_only, bw)
    A.ok(d >= 0, "the key cannot make the legend shorter (band_w " .. bw .. ")")
    if d > worst then worst, worst_at = d, bw end
  end
  A.eq(worst, one_line,
    "worst case is " .. worst .. "px at band_w " .. worst_at
      .. ", expected exactly one chip line")
end)
