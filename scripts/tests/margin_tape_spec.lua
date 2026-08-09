--[[
  Spec for the margin band's TAPE -- the timeline geometry in
  scripts/ui/margin-layout.lua and the publisher transform in
  scripts/ui/margin.lua.

  The tape is drawn by C++ in a window this suite cannot open, so the same split
  the margin layout already uses applies: every DECISION is here, and what is
  left on the other side is drawing rectangles this file computed. The renderer
  publishes what it actually drew (margin.layout().tape) and
  scripts/probes/engine/verify_margin_tape.lua compares the two live.

  THE ASSERTIONS THAT CARRY THE WEIGHT, and why each exists:

    no denominator      -- moving a cell one tick moves it exactly PX_PER_TICK,
                           at every offset and on every span. This is the
                           property three rounds of work in phase-strip.lua
                           bought by deleting a normalised axis, and a seam is
                           exactly where it would be given back.
    span /= event       -- an event is one tick wide and TALLER than the block;
                           a span is row-height and inside it. If those two ever
                           become expressible as the same rectangle, a duration
                           can be drawn wearing an event's clothes.
    the filter is ONE   -- Margin.hide_filter is fed to PhaseStrip.filters.hide
                           and the assertion runs through PhaseStrip.layout(),
                           the real path, not a re-implementation of it. A
                           second filter would pass a test written against
                           itself.
    it can go vacuous   -- hidden_count returns 0 when nothing matched, and the
                           last two tests make each check FAIL on purpose.
]]

local H  = require("harness")
local ML = require("scripts.ui.margin-layout")
local MG = require("scripts.ui.margin")
local PS = require("scripts.ui.phase-strip")

local A = H.assert
local T = ML.TAPE

-- The strip's own exports, which is the only place a label -> key mapping or a
-- hue may come from in this file. Writing a second copy of either is the
-- mistake the whole module is arranged to prevent.
local ENTRIES = PS.legend_entries()
local KEY_OF  = MG.key_resolver(ENTRIES, PS.colours_for)

local function track(w) return ML.tape_track(w) end

-- ---------------------------------------------------------------- geometry --

H.test("tape: the height is a constant, and it is the arithmetic it claims", function()
  A.eq(ML.tape_block_px(), T.rows * T.row_h + (T.rows - 1) * T.row_gap,
       "one block is rows and the gaps between them")
  A.eq(ML.tape_px(),
       T.pad_y * 2 + T.lanes * ML.tape_block_px() + (T.lanes - 1) * T.block_gap,
       "the tape is pad, blocks, the gap between them, pad")
  -- The property the number matters for: it does not move with the content.
  -- A band that grew when a third lane appeared would move the game image
  -- mid-round, which is the complaint the tape exists to answer, not cause.
  A.eq(ML.tape_px(), 82, "82px -- stated here so a change to it is deliberate")
end)

H.test("tape: PX_PER_TICK agrees with the strip's, across a require cycle", function()
  -- margin-layout.lua cannot require phase-strip.lua (phase-strip requires
  -- margin.lua, so it would be a cycle), so the constant is restated there. A
  -- restated constant is only safe if something compares the two, and this is
  -- the something.
  A.eq(T.px_per_tick, PS.PX_PER_TICK,
       "the band tape and the on-game strip must scroll at one speed")
  A.eq(T.rows, PS.MAX_ROWS, "the row reserve is the strip's measured maximum")
end)

H.test("tape: there is no denominator -- a tick is always PX_PER_TICK", function()
  local tr = track(1000)
  local prev = nil
  for off = -120, 120 do
    local r = ML.tape_cell_rect({ from = off, to = off + 1, shape = "span" }, tr, 0)
    if prev then
      A.eq(r.x1 - prev, T.px_per_tick,
           "one more tick from now is exactly one cell further right, at " .. off)
    end
    prev = r.x1
  end
  -- And the cell that IS now sits on the playhead, not near it.
  local at_now = ML.tape_cell_rect({ from = 0, to = 1, shape = "span" }, tr, 0)
  A.eq(at_now.x1, tr.centre, "offset 0 is the playhead")
end)

H.test("tape: a cell's position depends on nothing but its own tick", function()
  -- The structural form of the same property. Two tracks of DIFFERENT WIDTH put
  -- the same cell at the same distance from their own playheads -- so there is
  -- no span, and no width, in the numerator or the denominator.
  local a, b = track(400), track(1600)
  for _, off in ipairs({ -37, -1, 0, 1, 88 }) do
    local ra = ML.tape_cell_rect({ from = off, to = off + 3 }, a, 0)
    local rb = ML.tape_cell_rect({ from = off, to = off + 3 }, b, 0)
    A.eq(ra.x1 - a.centre, rb.x1 - b.centre,
         "the same tick sits the same distance from now on any width")
    A.eq(ra.x2 - ra.x1, rb.x2 - rb.x1, "and is the same width")
  end
end)

H.test("tape: the playhead is a whole pixel on every width", function()
  -- A half-pixel centre makes the two halves round differently and the cells
  -- shimmer as the tape scrolls -- a defect a still photograph cannot show and
  -- motion makes obvious, so it is pinned rather than looked for.
  for w = 100, 1400, 7 do
    local tr = track(w)
    A.eq(tr.centre, math.floor(tr.centre), "centre must be integral at width " .. w)
  end
end)

H.test("tape: a span and an event cannot be the same rectangle", function()
  local tr = track(800)
  local block = ML.tape_block_px()
  local span  = ML.tape_cell_rect({ from = -10, to = 2, row = 0, shape = "span" }, tr, 0)
  local event = ML.tape_cell_rect({ from = -10, to = 2, shape = "event" }, tr, 0)

  A.eq(event.x2 - event.x1, T.px_per_tick,
       "an event is ONE tick wide whatever `to` says -- a duration must not be "
       .. "drawable as an event")
  A.ok(span.x2 - span.x1 > event.x2 - event.x1,
       "a 12-tick span is wider than any event")
  A.eq(span.y2 - span.y1, T.row_h, "a span is one row tall")
  A.ok(event.y2 - event.y1 > block,
       "an event is taller than the whole block, so it reads as a mark")
  A.ok(event.y1 < span.y1 and event.y2 > span.y1 + T.row_h,
       "and it spans every row rather than sitting on one")
end)

H.test("tape: `full` covers the block, `span` covers one row", function()
  local tr = track(800)
  local block = ML.tape_block_px()
  local full = ML.tape_cell_rect({ from = -20, to = -5, shape = "full" }, tr, 0)
  A.eq(full.y2 - full.y1, block, "history is drawn across the whole block")
  for row = 0, T.rows - 1 do
    local s = ML.tape_cell_rect({ from = 0, to = 4, row = row, shape = "span" }, tr, 0)
    A.ok(s.y1 >= full.y1 and s.y2 <= full.y2, "row " .. row .. " sits inside the block")
  end
end)

H.test("tape: rows do not overlap, and an out-of-range row is clamped not dropped", function()
  local tr = track(800)
  local seen = {}
  for row = 0, T.rows - 1 do
    local r = ML.tape_cell_rect({ from = 0, to = 4, row = row, shape = "span" }, tr, 0)
    for _, prev in ipairs(seen) do
      A.ok(r.y1 >= prev.y2 or r.y2 <= prev.y1,
           "row " .. row .. " must not overlap an earlier row")
    end
    seen[#seen + 1] = r
  end
  local over = ML.tape_cell_rect({ from = 0, to = 4, row = 99, shape = "span" }, tr, 0)
  local last = seen[#seen]
  A.eq(over.y1, last.y1, "a row past the reserve is clamped onto the last one")
  A.eq(over.y2, last.y2, "and is still drawn -- dropping it would hide a lane")
end)

H.test("tape: the two lanes are separate blocks and P2 is below P1", function()
  local tr = track(800)
  local p1 = ML.tape_cell_rect({ from = 0, to = 4, lane = 0, shape = "full" }, tr, 0)
  local p2 = ML.tape_cell_rect({ from = 0, to = 4, lane = 1, shape = "full" }, tr, 0)
  A.ok(p2.y1 >= p1.y2, "P2's block starts at or after P1's ends")
  A.eq(p2.y1 - p1.y2, T.block_gap, "separated by exactly the block gap")
  A.ok(p2.y2 <= ML.tape_px(), "and the last block fits inside the reserved height")
end)

H.test("tape: a one-tick phase is never rounded away", function()
  local tr = track(800)
  for _, off in ipairs({ -50, -1, 0, 7 }) do
    local r = ML.tape_cell_rect({ from = off, to = off, shape = "span" }, tr, 0)
    A.ok(r.x2 >= r.x1 + 1, "a zero-length cell is widened, not dropped, at " .. off)
  end
end)

-- ---------------------------------------------------------- the band height --

H.test("band: no tape published means the band is exactly what it was", function()
  local chips = { { text = "startup" }, { text = "active" } }
  A.eq(ML.band_height_for(1200, chips, false), ML.chips_height_for(1200, chips),
       "a band with no tape must not grow -- its height is the game's space")
end)

H.test("band: a tape adds tape_px and nothing else", function()
  local chips = { { text = "startup" }, { text = "active" } }
  A.eq(ML.band_height_for(1200, chips, true),
       ML.chips_height_for(1200, chips) + ML.tape_px(),
       "the tape's cost is one constant, so it can be stated")
  -- The same at a width that wraps the chips to a second line: the tape's cost
  -- must not depend on the legend's.
  A.eq(ML.band_height_for(200, chips, true),
       ML.chips_height_for(200, chips) + ML.tape_px())
end)

-- ------------------------------------------------------------ the transform --

local function fake_layout()
  return {
    bars = {
      { label = "startup", from = 0, to = 6, row = 0, known = true },
      { label = "active 1/2", from = 6, to = 9, row = 0, known = true },
      { label = "then a gap", from = 9, to = 9, row = 1, known = false },
    },
    past = {
      { label = "roll slide", from = -12, to = 0, disagreed = false },
      { label = "airborne", from = -30, to = -12, disagreed = true },
    },
    events = { { kind = "hit", at = -12 }, { kind = "knockdown", at = -30 } },
    skips  = { { from = -3, to = -2 } },
    actionable = 14,
  }
end

H.test("transform: every list becomes cells, in drawing order", function()
  local p = MG.tape_from_layouts{
    layouts = { [0] = fake_layout() }, entries = ENTRIES, key_of = KEY_OF,
    labels = { [0] = "P1 14" },
  }
  local shapes = {}
  for _, c in ipairs(p.cells) do shapes[#shapes + 1] = c.shape end
  A.eq(table.concat(shapes, ","),
       "full,full,full,span,span,span,event,event",
       "past, then skips, then the claim, then events ON TOP -- the strip's own "
       .. "order, so a mark is never buried under the span it happened during")
  A.eq(p.lanes[1].label, "P1 14")
  A.eq(p.lanes[1].actionable, 14)
end)

H.test("transform: a label reaches its legend key and its hue", function()
  local p = MG.tape_from_layouts{
    layouts = { [0] = fake_layout() }, entries = ENTRIES, key_of = KEY_OF,
  }
  local by_kind = {}
  for _, c in ipairs(p.cells) do by_kind[c.kind] = c end
  -- The phrases, which is the case a whole-string match would drop to fallback.
  A.ok(by_kind["slide"], "'roll slide' resolves to the 'slide' lane")
  A.ok(by_kind["active"], "'active 1/2' resolves to the 'active' lane")
  A.ok(by_kind["gap"], "'then a gap' resolves to the 'gap' lane")
  A.ok(by_kind["skipped"], "skipped ticks carry their own key")
  A.eq(by_kind["active"].col, select(1, PS.colours_for("active 1/2")),
       "the hue comes from the strip's palette, not a copy of it")
end)

H.test("transform: a neutral past does not reach the tape as a grey wash",
function()
  -- END TO END, because this is where it was SEEN: the band's two player lanes
  -- came back as one undifferentiated block of 0x9AA0AD, which is `COL.fallback`
  -- -- "a label this table has not met". Every neutral tick was one: a tick with
  -- no running lane is recorded with `label = nil` (phase-feed.lua:175),
  -- `key_for` answers `fallback` for a non-string, and `past_segments` merges
  -- the whole neutral run into ONE segment. A player is neutral most of the
  -- time, so most of the tape was that one colour.
  --
  -- Driven through PS.layout rather than a hand-built `past`, because the drop
  -- lives there and a fixture that hands the transform a tidy list would test
  -- the half that was never broken.
  local h = {}
  for i = 1, 8 do h[i] = { seq = i, frame = i, label = nil, reason = "free" } end
  for i = 9, 12 do h[i] = { seq = i, frame = i, label = "roll slide",
                            reason = "committed" } end
  local g = PS.layout({ lanes = { { label = "startup", frames = 6, start = 0 } },
                        span = 6, skips = {}, skip_span = 0 },
                      { only = nil, hide = {}, hide_empty = true }, h, {})
  local p = MG.tape_from_layouts{ layouts = { [0] = g }, entries = ENTRIES,
                                  key_of = PS.key_for }
  local fallbacks, ticks, past_cells = 0, 0, 0
  for _, c in ipairs(p.cells) do
    if c.kind == "fallback" then
      fallbacks = fallbacks + 1
      ticks = ticks + (c.to - c.from)
    end
    if c.shape == "full" then past_cells = past_cells + 1 end
    A.ok(c.col ~= nil, "every cell carries a colour, never nil")
  end
  A.eq(fallbacks, 0,
       ("%d cells covering %d ticks came back as the unclassified grey")
       :format(fallbacks, ticks))
  -- NON-VACUITY. Zero past cells passes the line above by saying nothing, and
  -- is exactly what dropping too much looks like.
  A.ok(past_cells > 0, "the phases that DID happen are still on the tape")
end)

H.test("transform: ticks cross the seam unchanged and unnormalised", function()
  local g = fake_layout()
  local p = MG.tape_from_layouts{ layouts = { [0] = g }, entries = ENTRIES,
                                  key_of = KEY_OF }
  local found = false
  for _, c in ipairs(p.cells) do
    if c.shape == "full" and c.from == -30 then
      A.eq(c.to, -12, "an 18-tick history segment stays 18 ticks")
      found = true
    end
    A.eq(c.from, math.floor(c.from), "every offset stays an integer tick")
  end
  A.ok(found, "the history segment must be there to have been checked")
end)

H.test("transform: a pending lane is marked, not given an invented length", function()
  local p = MG.tape_from_layouts{ layouts = { [0] = fake_layout() },
                                  entries = ENTRIES, key_of = KEY_OF }
  for _, c in ipairs(p.cells) do
    if c.kind == "gap" then
      A.eq(c.pending, true, "an unknown length is flagged so the renderer stubs it")
    end
  end
end)

H.test("transform: an event is one tick and keeps its own kind", function()
  local p = MG.tape_from_layouts{ layouts = { [0] = fake_layout() },
                                  entries = ENTRIES, key_of = KEY_OF }
  local n = 0
  for _, c in ipairs(p.cells) do
    if c.shape == "event" then
      n = n + 1
      A.eq(c.to, c.from + 1, "an event occupies one tick")
      A.ok(c.kind == "hit" or c.kind == "knockdown")
      A.ok(c.col ~= nil, "and has a hue, or it cannot be told from a span")
    end
  end
  A.eq(n, 2)
end)

H.test("transform: one busy player cannot starve the other", function()
  -- Without the per-lane cap, P1's history would spend the whole 128-cell
  -- publication and P2's tape would come back empty -- which reads as "P2 did
  -- nothing" rather than as "we ran out of room".
  local busy = { past = {}, bars = {}, events = {}, skips = {} }
  for i = 1, 200 do
    busy.past[i] = { label = "airborne", from = -i, to = -i + 1 }
  end
  local p = MG.tape_from_layouts{
    layouts = { [0] = busy, [1] = fake_layout() }, entries = ENTRIES, key_of = KEY_OF,
  }
  local per = { [0] = 0, [1] = 0 }
  for _, c in ipairs(p.cells) do per[c.lane] = per[c.lane] + 1 end
  A.eq(per[0], MG.TAPE_PAST_PER_LANE, "P1's history is capped")
  A.ok(per[1] > 0, "and P2 still gets a tape")
  A.ok(#p.cells <= 128, "the publication stays inside MARGIN_MAX_TAPE_CELLS")
end)

H.test("transform: no layout at all is an empty tape, not a nil", function()
  local p = MG.tape_from_layouts{ entries = ENTRIES, key_of = KEY_OF }
  A.eq(#p.cells, 0)
  A.eq(#p.lanes, 2, "both blocks are still reserved -- a height that flickers "
       .. "moves the game image")
  A.eq(p.lanes[1].label, "P1")
end)

H.test("transform: the hide vocabulary is the legend's, in the legend's order", function()
  local p = MG.tape_from_layouts{ entries = ENTRIES, key_of = KEY_OF }
  A.eq(#p.kinds, #ENTRIES, "every legend entry is a checkbox and no more")
  for i, e in ipairs(ENTRIES) do
    A.eq(p.kinds[i], e.key, "in order, so the checkbox list is stable")
  end
end)

H.test("transform: hidden_set reaches the rows the strip's filter never does", function()
  -- `[MEASURED 2026-08-07]` PhaseStrip.layout applies visible() to pub.lanes
  -- only; out.past and out.events are copied through unfiltered. So the tape
  -- has to catch those, and this is the case that proves it does -- the live
  -- probe read 'slide' present on 42 ticks and removed on 14 before it existed.
  local g = fake_layout()
  local open = MG.tape_from_layouts{ layouts = { [0] = g }, entries = ENTRIES,
                                     key_of = KEY_OF }
  local n_open = 0
  for _, c in ipairs(open.cells) do if c.kind == "slide" then n_open = n_open + 1 end end
  A.ok(n_open > 0, "'roll slide' is in the PAST of this layout, so there is "
       .. "something to hide -- the non-vacuity half")

  local shut = MG.tape_from_layouts{ layouts = { [0] = g }, entries = ENTRIES,
                                     key_of = KEY_OF, hidden_set = { slide = true } }
  for _, c in ipairs(shut.cells) do
    A.ok(c.kind ~= "slide", "no cell of a hidden kind survives, whatever its shape")
  end
  A.eq(#shut.cells, #open.cells - n_open, "and exactly those cells went")
  A.eq(shut.hidden, n_open, "the loss is COUNTED, so the tape can say it")
end)

H.test("transform: an event can be hidden too, not just a span", function()
  local g = fake_layout()
  local shut = MG.tape_from_layouts{ layouts = { [0] = g }, entries = ENTRIES,
                                     key_of = KEY_OF, hidden_set = { hit = true } }
  for _, c in ipairs(shut.cells) do A.ok(c.kind ~= "hit") end
  A.eq(shut.hidden, 1, "one event removed and counted")
end)

H.test("transform: hidden adds to what the strip already removed", function()
  -- Two halves of one loss: lanes the strip's filter dropped before this saw
  -- them, and cells this pass dropped. The tape draws ONE number, and a partial
  -- count is worse than none.
  local g = fake_layout()
  local p = MG.tape_from_layouts{ layouts = { [0] = g }, entries = ENTRIES,
                                  key_of = KEY_OF, hidden = 3,
                                  hidden_set = { slide = true } }
  A.eq(p.hidden, 3 + p.dropped_here)
  A.ok(p.dropped_here > 0, "the second half must be non-zero for this to mean anything")
end)

H.test("transform: hiding a kind that is not there hides nothing, and says 0", function()
  local p = MG.tape_from_layouts{ layouts = { [0] = fake_layout() },
                                  entries = ENTRIES, key_of = KEY_OF,
                                  hidden_set = { reversal = true } }
  A.eq(p.hidden, 0, "0 is what a checkbox hiding something it never showed "
       .. "looks like -- the number is the evidence")
  A.eq(#p.cells, #MG.tape_from_layouts{ layouts = { [0] = fake_layout() },
                                        entries = ENTRIES, key_of = KEY_OF }.cells)
end)

-- ---------------------------------------------------------------- the filter --

H.test("filter: hide_filter drives the strip's OWN filter, through layout()", function()
  -- Run through PhaseStrip.layout, the real path, rather than re-implementing
  -- `visible`: a check written against a second copy of the filter would pass
  -- while nothing was wired.
  local pub = {
    lanes = {
      { label = "roll slide", start = 0, frames = 12 },
      { label = "startup",    start = 12, frames = 6 },
    },
    span = 18,
  }
  local shown = PS.layout(pub, { hide = {}, hide_empty = true })
  A.eq(#shown.bars, 2, "both lanes are there to be hidden -- the non-vacuity half")

  local hidden = PS.layout(pub, {
    hide = MG.hide_filter({ slide = true }, KEY_OF), hide_empty = true,
  })
  A.eq(#hidden.bars, 1, "unticking 'slide' removes the 'roll slide' lane")
  A.eq(hidden.bars[1].label, "startup", "and leaves the others alone")
end)

H.test("filter: an explicit label entry still wins over the key lookup", function()
  -- verify_ingame_strip and any probe holding a label-keyed hide must go on
  -- working: __index is only consulted on a miss.
  local f = MG.hide_filter({ slide = true }, KEY_OF)
  f["startup"] = true
  A.eq(f["startup"], true, "an explicit label is stored, not resolved")
  A.eq(f["roll slide"], true, "and the key lookup still answers for the rest")
  A.eq(f["reaction"], nil, "a lane that is shown answers nil, not false")
end)

H.test("filter: hiding nothing hides nothing", function()
  local f = MG.hide_filter({}, KEY_OF)
  A.eq(f["roll slide"], nil)
  A.eq(f["active 3/7"], nil)
  local f2 = MG.hide_filter(nil, nil)
  A.eq(f2["roll slide"], nil, "no resolver is 'show everything', not an error")
end)

H.test("filter: hidden_count counts what was PRESENT to hide", function()
  local labels = { "roll slide", "startup", "roll slide", "airborne" }
  A.eq(MG.hidden_count(labels, { slide = true }, KEY_OF), 2,
       "two of the four published lanes are being hidden")
  A.eq(MG.hidden_count(labels, { reversal = true }, KEY_OF), 0,
       "a filter that matches nothing reports 0 -- which is exactly what a "
       .. "checkbox hiding something it never showed looks like, so the number "
       .. "is the evidence, not the checkbox")
  A.eq(MG.hidden_count({}, { slide = true }, KEY_OF), 0)
  A.eq(MG.hidden_count(labels, nil, KEY_OF), 0)
end)

H.test("filter: the key resolver notices when it goes ambiguous", function()
  -- It inverts the palette, so two keys sharing a hue would make it pick one
  -- arbitrarily. Both are dropped and named instead.
  local _, info = MG.key_resolver(ENTRIES, PS.colours_for)
  A.eq(#info.ambiguous, 0,
       "[MEASURED] the strip's 20 legend hues are distinct today")

  local clashing = { { key = "a", col = 0x112233FF }, { key = "b", col = 0x112233FF } }
  local f, bad = MG.key_resolver(clashing, function() return 0x112233FF end)
  A.eq(#bad.ambiguous, 1, "the collision is reported")
  A.eq(f("anything"), nil, "and neither key is guessed at")
end)

-- ------------------------------------------------------ made to fail once --

H.test("gate: the span/event distinction check can actually fail", function()
  -- Gate 5. The assertion above is only worth its line if it bites on a rule
  -- that lost the distinction, so here is that rule, and here is it failing.
  local tr = track(800)
  local block = ML.tape_block_px()
  local function broken_rect(cell)
    -- An "event" that honours `to` and sits on one row: the exact regression
    -- worth catching, because it draws a duration as a mark.
    local y = ML.tape_block_y(cell.lane or 0) + (cell.row or 0) * (T.row_h + T.row_gap)
    return { x1 = tr.centre + cell.from * T.px_per_tick,
             x2 = tr.centre + cell.to * T.px_per_tick,
             y1 = y, y2 = y + T.row_h }
  end
  local e = broken_rect({ from = -10, to = 2, shape = "event" })
  A.ok(e.x2 - e.x1 ~= T.px_per_tick,
       "the broken rule gives an event a 12-tick width")
  A.ok(e.y2 - e.y1 <= block,
       "and a row's height -- so it is indistinguishable from a span")
  -- The shipped rule does not.
  local good = ML.tape_cell_rect({ from = -10, to = 2, shape = "event" }, tr, 0)
  A.eq(good.x2 - good.x1, T.px_per_tick)
  A.ok(good.y2 - good.y1 > block)
end)

H.test("gate: the no-denominator check can actually fail", function()
  -- The defect it exists to catch, written out: a rule that normalises against
  -- a span. Two cells the same distance apart come out different widths once
  -- the span changes, which is the sliding this seam must not re-introduce.
  local function normalised(from, to, span, w)
    return { x1 = (from / span) * w, x2 = (to / span) * w }
  end
  local a = normalised(-10, -5, 100, 1000)
  local b = normalised(-10, -5, 50, 1000)
  A.ok(a.x1 ~= b.x1,
       "under a denominator the SAME tick moves when the span changes")

  local tr = track(1000)
  local ra = ML.tape_cell_rect({ from = -10, to = -5 }, tr, 0)
  local rb = ML.tape_cell_rect({ from = -10, to = -5 }, tr, 0)
  A.eq(ra.x1, rb.x1, "the shipped rule cannot move: there is no span in it")
end)

-- ---------------------------------------------------------------------
-- The scrub row: reachability over the shared time axis.
--
-- These exist because the answer "can I rewind to this tick" was computed
-- every frame and carried across no seam at all, so nothing downstream could
-- be wrong about it -- and nothing could be right either. Now that it crosses,
-- the encoding is the thing that can silently lie: a wrong offset shifts every
-- verdict by a tick, and a collapsed `unknown` turns "cannot say" into a claim.

H.test("tape scrub: scrub_row packs a sparse map into a dense row, oldest first", function()
  local row = MG.scrub_row{ [-3] = "landable", [-2] = "near",
                                [-1] = "gone",     [0]  = "landable" }
  A.eq(row.from, -3, "from is the OLDEST offset, not the newest")
  A.eq(#row.states, 4, "one entry per tick in the closed range")
  A.eq(row.states[1], MG.SCRUB_CODE.landable, "states[1] is the state AT from")
  A.eq(row.states[4], MG.SCRUB_CODE.landable, "the last entry is offset 0")
end)

H.test("tape scrub: scrub_at is the exact inverse, in the model's own vocabulary", function()
  local src = { [-3] = "landable", [-2] = "near", [-1] = "gone", [0] = "landable" }
  local row = MG.scrub_row(src)
  for off, want in pairs(src) do
    A.eq(MG.scrub_at(row, off), want,
         "offset " .. off .. " round-trips through the wire encoding")
  end
end)

H.test("tape scrub: a hole in the sparse map reads unknown, not landable", function()
  -- The failure this whole module exists to prevent, one layer out: a tick the
  -- model said nothing about must not arrive as a promise that a seek works.
  local row = MG.scrub_row{ [-2] = "landable", [0] = "landable" }
  A.eq(MG.scrub_at(row, -1), "unknown", "the gap is unknown")
  A.eq(row.states[2], 0, "and unknown is 0 -- what an unset byte already is")
end)

H.test("tape scrub: unknown and gone stay distinguishable on the wire", function()
  local row = MG.scrub_row{ [-1] = "unknown", [0] = "gone" }
  A.ok(MG.SCRUB_CODE.unknown ~= MG.SCRUB_CODE.gone,
       "cannot-say and aged-out are different facts")
  A.eq(MG.scrub_at(row, -1), "unknown")
  A.eq(MG.scrub_at(row, 0), "gone")
end)

H.test("tape scrub: outside the row is unknown, never nil", function()
  local row = MG.scrub_row{ [0] = "landable" }
  A.eq(MG.scrub_at(row, -99), "unknown", "before the row")
  A.eq(MG.scrub_at(row, 99), "unknown", "after the row")
  A.eq(MG.scrub_at(nil, 0), "unknown", "no row at all")
  -- nil would be falsey, and a caller branching on it would read "no
  -- information" as "not landable" -- a refusal the model never issued.
end)

H.test("tape scrub: nothing to say publishes nothing, which is not all-landable", function()
  A.eq(MG.scrub_row(nil), nil, "no scrub table")
  A.eq(MG.scrub_row({}), nil, "an empty one")
end)

H.test("tape scrub: a long past truncates from the OLDEST end and stays bounded", function()
  local src = {}
  for off = -(MG.SCRUB_MAX + 60), 0 do src[off] = "landable" end
  local row = MG.scrub_row(src)
  A.eq(#row.states, MG.SCRUB_MAX, "clamped to the far side's array")
  A.eq(row.from, -MG.SCRUB_MAX + 1, "the ticks nearest the playhead survive")
  A.eq(MG.scrub_at(row, 0), "landable", "including the playhead itself")
end)

H.test("tape scrub: tape_from_layouts carries the row onto the payload", function()
  local p = MG.tape_from_layouts{
    layouts = { [0] = { past = {}, bars = {}, events = {}, skips = {} } },
    entries = {}, scrub = { [-1] = "near", [0] = "landable" },
  }
  A.ok(p.scrub ~= nil, "the payload has a scrub row")
  A.eq(MG.scrub_at(p.scrub, 0), "landable", "and it survived the transform")
end)

H.test("tape scrub: a payload without scrub is still a valid payload", function()
  local p = MG.tape_from_layouts{
    layouts = { [0] = { past = {}, bars = {}, events = {}, skips = {} } },
    entries = {},
  }
  A.eq(p.scrub, nil, "absent, not an empty row that would read as unknown-everywhere")
  A.ok(p.cells ~= nil, "the rest of the tape is unaffected")
end)

-- ---------------------------------------------------------------------------
-- THE BODY RIBBONS -- one per player, drawn in padding the tape already
-- reserves. scripts/state/body-lane.lua owns the vocabulary (and has its own
-- spec); everything here is about GEOMETRY and PACKING, which is what decides
-- whether the feature costs the game any pixels.
--
-- THE ASSERTION THE WHOLE DESIGN RESTS ON is the first one: tape_px() must not
-- move. If it does, band_height_for() grows, the band asks for more, and -- at
-- the rig's already-clamped bottom band -- more chips fall off the end. So it
-- is asserted against a literal AND against the pre-ribbon arithmetic, because
-- a constant compared only against itself agrees with itself perfectly while
-- being wrong (the LINE_H defect this module's METRICS block records).
-- ---------------------------------------------------------------------------

local BL = require("scripts.state.body-lane")

local function tape_variant(over)
  local t = {}
  for k, v in pairs(ML.TAPE) do t[k] = v end
  for k, v in pairs(over) do t[k] = v end
  return t
end

H.test("tape body: the ribbons cost the band NOTHING -- tape_px is unmoved",
function()
  -- Recomputed from the parts rather than compared to a remembered 82, so this
  -- fails if a part moves as well as if the total does.
  local t = ML.TAPE
  local expect = t.pad_y * 2 + t.lanes * ML.tape_block_px(t)
                 + (t.lanes - 1) * t.block_gap
  A.eq(ML.tape_px(), expect, "tape height is still exactly its own parts")
  A.eq(ML.tape_px(), 82, "and that is still 82px")
  -- The band's ask is the chips plus the tape and nothing else.
  local chips = { { text = "a" }, { text = "b" } }
  A.eq(ML.band_height_for(1041, chips, true),
       ML.chips_height_for(1041, chips) + ML.tape_px(),
       "band_height_for gained no body term")
end)

H.test("tape body: each ribbon sits directly beneath its OWN player's block",
function()
  -- One rule, two positions. P1's lands in the gap between the blocks and P2's
  -- in the bottom pad; both are one pixel clear of the block above them, which
  -- is the pixel an `event` cell is allowed to bleed into.
  local block = ML.tape_block_px()
  for lane = 0, ML.TAPE.lanes - 1 do
    local r = ML.body_row_y(lane)
    A.eq(r.y1, ML.tape_block_y(lane) + block + 1, "lane " .. lane .. " sits under its block")
    A.eq(r.y2 - r.y1, ML.TAPE.body_h, "and is body_h tall")
  end
  A.eq(ML.body_row_y(0).y1, 39, "P1's ribbon is in the 6px block gap")
  A.eq(ML.body_row_y(1).y2, 82, "P2's ends flush with the tape's bottom pad")
end)

H.test("tape body: a ribbon never overlaps a block, an event bleed or the scrub row",
function()
  -- The check itself, on the shipped constants.
  A.eq(ML.body_rows_fit(), true, "the shipped geometry fits")
  -- AND IT CAN FAIL -- three different ways, each a change someone might
  -- plausibly make. Without these the check reads as evidence while being
  -- incapable of reporting anything.
  A.eq(ML.body_rows_fit(tape_variant{ pad_y = 2 }), false,
       "halving the pad pushes P2's ribbon past the tape")
  A.eq(ML.body_rows_fit(tape_variant{ block_gap = 3 }), false,
       "a 3px gap makes P1's ribbon collide with P2's block")
  A.eq(ML.body_rows_fit(tape_variant{ body_h = 8 }), false,
       "a ribbon that wants real height does not fit in padding")
  -- The control: a no-op override still passes, so the three above are failing
  -- because of what they changed and not because an override table is rejected.
  A.eq(ML.body_rows_fit(tape_variant{ block_gap = ML.TAPE.block_gap }), true,
       "an override that changes nothing still fits")
end)

H.test("tape body: an event's one-pixel bleed really is what forces the gap",
function()
  -- The +1 in body_row_y is not padding-taste: tape_cell_rect draws an event a
  -- pixel proud of its block on both sides. This pins the two together, so
  -- removing one without the other is caught.
  local track = ML.tape_track(1041)
  local ev = ML.tape_cell_rect({ from = 0, to = 1, lane = 0, shape = "event" }, track, 0)
  local blk = ML.tape_cell_rect({ from = 0, to = 1, lane = 0, shape = "full" }, track, 0)
  A.eq(ev.y2, blk.y2 + 1, "an event reaches one pixel below its block")
  A.ok(ML.body_row_y(0).y1 >= ev.y2, "and the ribbon starts at or after that")
end)

-- ------------------------------------------------------------ the packing --

H.test("tape body: body_row packs a sparse map into a dense row, oldest first",
function()
  local row = MG.body_row{ [-3] = "crouch", [-2] = "guard", [0] = "crouch" }
  A.eq(row.from, -3, "from is the oldest offset")
  A.eq(#row.states, 4, "and the row is dense across the whole span")
  A.eq(MG.body_at(row, -3), "crouch", "oldest")
  A.eq(MG.body_at(row, -2), "guard", "next")
  A.eq(MG.body_at(row, -1), "none", "the hole in the middle says nothing")
  A.eq(MG.body_at(row, 0), "crouch", "the playhead")
end)

H.test("tape body: an offset outside the row answers `none`, not nil", function()
  -- A caller treating nil as false would read "no information" as "not
  -- guarding", which is a claim we did not make.
  local row = MG.body_row{ [0] = "guard" }
  A.eq(MG.body_at(row, -50), "none", "before the row")
  A.eq(MG.body_at(row, 50), "none", "after it")
  A.eq(MG.body_at(nil, 0), "none", "no row at all")
end)

H.test("tape body: an unknown state name becomes `none` on the wire", function()
  -- PERTURBED: mapping an unknown name to `guard` instead makes this row solid.
  local row = MG.body_row{ [0] = "airborne", [1] = "guard" }
  A.eq(MG.body_at(row, 0), "none", "a state that does not exist yet paints nothing")
  A.eq(MG.body_at(row, 1), "guard", "and the real one is untouched")
end)

H.test("tape body: nothing to say is nil, not an all-zero row", function()
  A.eq(MG.body_row(nil), nil, "no map")
  A.eq(MG.body_row({}), nil, "an empty one")
end)

H.test("tape body: a long row is truncated from the OLDEST end", function()
  -- The same rule the scrub row keeps, and now literally the same code -- the
  -- ticks nearest the playhead are the ones a user reaches for.
  local src = {}
  for off = -400, 0 do src[off] = "crouch" end
  local row = MG.body_row(src)
  A.eq(#row.states, MG.BODY_MAX, "bounded")
  A.eq(row.from, -MG.BODY_MAX + 1, "and it is the recent end that survived")
  A.eq(MG.body_at(row, 0), "crouch", "the playhead is still there")
end)

H.test("tape body: scrub and body rows share one packer and one drop rule",
function()
  -- They were written twice and are now written once. This asserts the property
  -- that mattered: both truncate the same END. A scrub row that dropped the
  -- recent end and a body row that dropped the old one would each look correct
  -- alone.
  local s, b = {}, {}
  for off = -400, 0 do s[off] = "landable"; b[off] = "guard" end
  A.eq(MG.scrub_row(s).from, -MG.SCRUB_MAX + 1, "scrub keeps the recent end")
  A.eq(MG.body_row(b).from, -MG.BODY_MAX + 1, "and so does body")
end)

H.test("tape body: tape_from_layouts hangs the row on the lane it describes",
function()
  local p = MG.tape_from_layouts{
    layouts = { [0] = { past = {}, bars = {}, events = {}, skips = {} },
                [1] = { past = {}, bars = {}, events = {}, skips = {} } },
    entries = {},
    body = { [0] = { [0] = "guard" }, [1] = { [0] = "crouch" } },
  }
  A.eq(MG.body_at(p.lanes[1].body, 0), "guard", "P1's row is on P1's lane")
  A.eq(MG.body_at(p.lanes[2].body, 0), "crouch", "P2's on P2's")
  -- The two players genuinely disagree, which is the whole reason this is per
  -- lane and the scrub row is not.
  A.ok(MG.body_at(p.lanes[1].body, 0) ~= MG.body_at(p.lanes[2].body, 0),
       "and they are allowed to differ")
end)

H.test("tape body: a lane with no body published carries nil, not an empty row",
function()
  local p = MG.tape_from_layouts{
    layouts = { [0] = { past = {}, bars = {}, events = {}, skips = {} } },
    entries = {},
  }
  A.eq(p.lanes[1].body, nil, "absent, so the renderer draws no ribbon at all")
  A.ok(p.cells ~= nil, "and the rest of the tape is unaffected")
end)

-- ------------------------------------------------------------ the legend ---

H.test("tape body: all FOUR ribbon keys are on the legend, with distinct colours",
function()
  -- A mark whose key is not on the band is an undecodable colour. Asserted
  -- through the real legend, not a fixture.
  --
  -- FOUR SINCE 2026-08-09, when fbneo-rr's wire enum grew past
  -- MARGIN_BODY_GUARD and the shell could paint codes 3 and 4. The colours must
  -- be pairwise distinct: two ribbon states sharing a hue is one key naming two
  -- marks, which is the undecodable-swatch defect wearing a legend chip.
  local keys = {}
  for _, e in ipairs(PS.legend_entries()) do keys[e.key] = e.col end
  local want = { "guard", "crouch", "jumped", "launched" }
  for _, k in ipairs(want) do
    A.ok(keys[k] ~= nil, k .. " has a legend row")
  end
  for i = 1, #want do
    for j = i + 1, #want do
      A.ok(keys[want[i]] ~= keys[want[j]],
        want[i] .. " and " .. want[j] .. " must not share a colour")
    end
  end
end)

H.test("tape body: the four keys cost the band exactly one extra chip line",
function()
  -- `[MEASURED 2026-08-09, offline]` THE PRICE OF THE VOCABULARY, pinned so it
  -- cannot creep. At the rig's 1041px band the legend wraps to two lines with
  -- the two GROUND keys and the band asks 129px; the airborne pair takes it to
  -- three lines and 154px. That 25px is a deliberate spend and not a discovery
  -- -- see the box in scripts/ui/phase-strip.lua's build_entries -- and every
  -- added chip costs the same 25px, swept over six namings, so there is no
  -- cheaper naming to go looking for.
  --
  -- ASSERTED AS A DIFFERENCE, not as two absolute numbers, so the check is
  -- about the PAIR rather than about the current lane count: adding a phase
  -- lane later moves both figures and must not read as a body-ribbon
  -- regression.
  local rows = PS.legend_entries()
  local without = {}
  for _, r in ipairs(rows) do
    if r.key ~= "jumped" and r.key ~= "launched" then
      without[#without + 1] = r
    end
  end
  A.eq(#rows - #without, 2, "the two airborne rows must actually be in the legend")

  local ask_with    = ML.band_height_for(1041, MG.legend_chips(rows), true)
  local ask_without = ML.band_height_for(1041, MG.legend_chips(without), true)
  A.eq(ask_without, 129, "the ground-only legend asks 129px at the rig width")
  A.eq(ask_with, 154, "and the airborne pair takes it to 154px")
  A.eq(ask_with - ask_without, 25, "exactly one chip line, not two")
end)

H.test("tape body: adding the keys did not make the palette inversion ambiguous",
function()
  -- Margin.key_resolver inverts colour -> key, and two keys sharing a hue make
  -- it pick one arbitrarily. Adding rows to the legend is exactly how that
  -- would happen, so it is checked at the point of the change.
  local _, info = MG.key_resolver(PS.legend_entries(), PS.colours_for)
  A.eq(#info.ambiguous, 0, "every legend colour is still distinct")
end)

H.test("tape body: the ribbon keys are part of the tape's HIDE vocabulary",
function()
  -- The user asked for a hide checkbox per lane, and the checkbox list is the
  -- payload's `kinds`. If these are absent the ribbon cannot be switched off.
  local p = MG.tape_from_layouts{ layouts = {}, entries = PS.legend_entries() }
  local kinds = {}
  for _, k in ipairs(p.kinds) do kinds[k] = true end
  A.eq(kinds.guard, true, "guard is a hideable kind")
  A.eq(kinds.crouch, true, "so is crouch")
end)

-- -------------------------------------------------- what did NOT fit -------

H.test("band overflow: a band granted everything drops nothing", function()
  -- The control, and it is the one that makes the next test mean something: a
  -- counter that always reports losses is as useless as one that never does.
  local chips = MG.legend_chips(PS.legend_entries())
  local asked = ML.band_height_for(1041, chips, true)
  local o = ML.band_overflow(1041, asked, chips, true)
  A.eq(o.shortfall, 0, "nothing short")
  A.eq(o.chips_dropped, 0, "and nothing dropped")
  A.eq(o.chips_shown, #chips, "every chip is on the band")
end)

H.test("band overflow: the rig's clamped band drops the scrub key, countably",
function()
  -- `[MEASURED 2026-08-07]` the photographed defect, as a number. At 1041px,
  -- with margin_shrink_game set to Never, the band is granted only the
  -- letterbox slack -- one chip line once the tape's 82px is taken out.
  --
  -- THE ASK IS 154 SINCE 2026-08-09, not 129: the body ribbon's airborne pair
  -- added a third chip line, deliberately (see the `four keys` test above). The
  -- SHORTFALL is therefore 50px, two chip lines, and the defect this test
  -- pins is unchanged in kind -- a Never-clamped band renders one line of chips
  -- and drops the rest, and the scrub key is still among them.
  local chips = MG.legend_chips(PS.legend_entries())
  local o = ML.band_overflow(1041, 104, chips, true)
  A.eq(o.asked, 154, "it asked for 154")
  A.eq(o.shortfall, 50, "and was 50px -- two chip lines -- short")
  A.eq(o.chip_lines, 1, "so one line of chips rendered")
  A.ok(o.chips_dropped >= #MG.SCRUB_KEY_CHIPS,
       "and at least the whole scrub key fell off the end")
  A.eq(o.chips_shown + o.chips_dropped, #chips, "every chip is accounted for")
end)

H.test("band overflow: it tracks the grant, in both directions", function()
  -- PERTURBED: returning a constant passes the two tests above and fails this.
  --
  -- `loose` IS THE BAND'S OWN ASK, read from band_height_for rather than typed
  -- as 129. That literal was what broke this test when the legend grew by two
  -- chips: it stopped being "a satisfied band" and became "a band 25px short",
  -- so the assertion below was reading a real drop as a regression in
  -- band_overflow. A satisfied band is defined by what it asked for.
  local chips = MG.legend_chips(PS.legend_entries())
  local asked = ML.band_height_for(1041, chips, true)
  local tight = ML.band_overflow(1041, 90, chips, true)
  local loose = ML.band_overflow(1041, asked, chips, true)
  A.ok(tight.chips_dropped > loose.chips_dropped, "a shorter band drops more")
  A.eq(loose.chips_dropped, 0, "and a satisfied one drops none")
  -- A band with no room left for chips at all still reports honestly rather
  -- than dividing by something.
  local none = ML.band_overflow(1041, ML.tape_px(), chips, true)
  A.eq(none.chips_shown, 0, "no room, no chips")
  A.eq(none.chips_dropped, #chips, "and all of them counted as lost")
end)

H.test("band overflow: the tape's 82px is what the chips lose", function()
  -- Mirrors DrawBand's `chipsH = r.h - TapePx()`. Pinned against the tape
  -- constant rather than a literal, so the two move together.
  local chips = MG.legend_chips(PS.legend_entries())
  local h = 129
  local with = ML.band_overflow(1041, h, chips, true)
  local without = ML.band_overflow(1041, h - ML.tape_px(), chips, false)
  A.eq(with.chips_shown, without.chips_shown,
       "the same chips fit in a band 82px taller that also carries a tape")
end)
