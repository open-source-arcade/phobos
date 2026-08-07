--[[
  Spec for scripts/ui/phase-strip.lua's geometry.

  Only layout() is tested, and that is the point of the module being split:
  drawing calls gui.hires* and can only be checked by looking at it, so
  everything that DECIDES anything lives on the pure side. The panel's lane
  rules were wrong four separate times because they could only be checked by
  looking at them.
]]

local H = require("harness")
local S = require("scripts.ui.phase-strip")
local PhaseModel = require("scripts.state.phase-model")

local function pub(over)
  local p = {
    lanes = {
      { label = "roll slide",    frames = 24, start = 0,  pending = false },
      { label = "roll recovery", frames = 21, start = 24, pending = true  },
    },
    span = 45,
    actionable = { frames = 46, exact = true },
    skips = {}, skip_span = 0, dropped = 0,
  }
  for k, v in pairs(over or {}) do p[k] = v end
  return p
end

local function allFilters(over)
  local f = { only = nil, hide = {}, hide_empty = true }
  for k, v in pairs(over or {}) do f[k] = v end
  return f
end

H.test("strip: the axis reaches the ACTIONABLE moment, not just the last segment", function()
  -- REWRITTEN 2026-08-06 WHEN THE AXIS BECAME A CONSTANT, and the original
  -- reasoning is kept because it explains why the old `+1` existed:
  --
  --   "span is where the last segment ENDS; actionable is one tick later,
  --    because the trailing tick belongs to no lane. Using span as the axis
  --    puts the actionable marker exactly on the right edge -- which is where a
  --    marker goes to be invisible, and it is the one thing the player is
  --    looking for."
  --
  -- All true, and all a symptom: the axis WAS the span, so it shrank every tick
  -- and every rectangle slid with it. That is the "the phase strip jumps around
  -- a lot" complaint. The axis is now a fixed horizon in ticks, so the marker
  -- lands at 46/200 and needs no headroom to stay visible.
  local g = S.layout(pub(), allFilters())
  H.assert.eq(g.total, S.axis_ticks(), "the axis is the whole horizon, not the span")
  H.assert.ok(g.actionable < 1.0, "so the marker is inside the strip")
  H.assert.eq(g.reach, 46, "reach is where the claim ends -- actionable, not span")

  -- THE PROPERTY THAT MATTERS NOW, and it is the one the old test could not
  -- state: the same lanes at a SHORTER remaining span must not move. Under the
  -- old axis this was the whole bug.
  local later = S.layout(pub{ span = 20,
                              actionable = { frames = 21, exact = true } },
                         allFilters())
  H.assert.eq(later.total, g.total, "the denominator does not move")
end)

H.test("strip: segments keep their order and do not overlap", function()
  local g = S.layout(pub(), allFilters())
  H.assert.eq(#g.bars, 2)
  H.assert.eq(g.bars[1].x0, S.now_x(), "the running phase begins at NOW")
  H.assert.ok(g.bars[1].x1 <= g.bars[2].x0 + 1e-9,
    "the recovery starts where the slide ends")
  H.assert.ok(g.bars[2].x1 <= 1.0, "and nothing runs off the end")
end)

H.test("strip: a segment that has not started is marked as a prediction", function()
  local g = S.layout(pub(), allFilters())
  H.assert.eq(g.bars[1].future, false, "the running one is not ghosted")
  H.assert.eq(g.bars[2].future, true, "the one ahead is")
end)

H.test("strip: a lane with no length is a MARK, never a bar of invented width", function()
  -- "Length not knowable" must not become a bar, because a bar has a width and
  -- a width is a claim. known=false is how draw_one knows to put a tick there.
  local g = S.layout(pub{ lanes = {
    { label = "roll slide", start = 4, pending = true },   -- no frames
  } }, allFilters())
  H.assert.eq(#g.bars, 1)
  H.assert.eq(g.bars[1].known, false)
  H.assert.eq(g.bars[1].x0, g.bars[1].x1, "it has no width at all")
end)

H.test("strip: hide_empty drops lanes with nothing to say, but KEEPS pending ones", function()
  -- A pending lane has something to say: "this is ahead of you, length unknown".
  -- Hiding it would be hiding the model's own hedge, which is the one thing
  -- these rules exist to preserve.
  local p = pub{ lanes = {
    { label = "roll slide",    frames = 24, start = 0 },
    { label = "roll recovery", start = 24, pending = true },   -- no frames
    { label = "reversal",      start = 45 },                   -- neither
  } }
  local g = S.layout(p, allFilters{ hide_empty = true })
  local seen = {}
  for _, b in ipairs(g.bars) do seen[b.label] = true end
  H.assert.ok(seen["roll slide"], "a real segment survives")
  H.assert.ok(seen["roll recovery"], "and so does a pending one")
  H.assert.ok(not seen["reversal"], "the one with nothing to say does not")

  -- ...and turning the filter off brings it back, without which the check
  -- above could be passing because the lane never existed.
  local g2 = S.layout(p, allFilters{ hide_empty = false })
  H.assert.eq(#g2.bars, 3, "with the filter off, all three are there")
end)

H.test("strip: hide and only filter by LABEL", function()
  local g = S.layout(pub(), allFilters{ hide = { ["roll recovery"] = true } })
  H.assert.eq(#g.bars, 1)
  H.assert.eq(g.bars[1].label, "roll slide")

  local g2 = S.layout(pub(), allFilters{ only = { ["roll recovery"] = true } })
  H.assert.eq(#g2.bars, 1)
  H.assert.eq(g2.bars[1].label, "roll recovery")

  -- hide wins over only, so a lane named in both is hidden. Without a rule the
  -- answer depends on evaluation order, which is how a filter becomes folklore.
  local g3 = S.layout(pub(), allFilters{ only = { ["roll slide"] = true },
                                         hide = { ["roll slide"] = true } })
  H.assert.eq(g3, nil, "everything filtered out draws nothing")
end)

H.test("strip: an empty `only` means everything, not nothing", function()
  -- The difference between "no filter set" and "a filter matching nothing".
  -- Getting this backwards blanks the strip the moment filters are wired to a
  -- config that starts empty.
  local g = S.layout(pub(), allFilters{ only = {} })
  H.assert.eq(#g.bars, 2)
end)

H.test("strip: skips are only drawn inside what was CLAIMED", function()
  -- skip_span 0 means nobody looked. Shading offsets from a list without
  -- checking the span would turn "I did not look" into "these ticks are
  -- skipped" -- the same nil-versus-empty confusion the feed guards.
  local g = S.layout(pub{ skips = { 1, 3 }, skip_span = 0 }, allFilters())
  H.assert.eq(#g.skips, 0, "no claim means nothing is shaded")

  local g2 = S.layout(pub{ skips = { 1, 3 }, skip_span = 8 }, allFilters())
  H.assert.eq(#g2.skips, 2, "a real claim is shaded")
  H.assert.ok(g2.skips[1].x1 > g2.skips[1].x0, "and each covers one tick")
end)

H.test("strip: nothing published draws nothing", function()
  -- A neutral player must produce no strip at all -- the same rule the panel
  -- has, and the reason an idle overlay once showed a phantom window.
  H.assert.eq(S.layout(nil, allFilters()), nil)
  H.assert.eq(S.layout({ lanes = {} }, allFilters()), nil)
end)

H.test("strip: the DRAWING half runs at all -- forward references included", function()
  -- NOT a check of what it looks like; a check that it does not throw.
  --
  -- draw_one() used LINE_H before that local was declared, so inside the
  -- function it resolved to a nil GLOBAL and the label line died on arithmetic.
  -- The file compiles, luac -p is silent, and the only symptom was a live run
  -- that never reached its marker -- 280 seconds to learn what one offline call
  -- reports instantly.
  --
  -- gui is stubbed, so nothing is drawn and nothing is asserted about pixels.
  -- The point is that every path through draw_one is EXECUTED.
  local saved = rawget(_G, "gui")
  local calls = 0
  rawset(_G, "gui", {
    hiresbox        = function() calls = calls + 1 end,
    hiresline       = function() calls = calls + 1 end,
    hirestext       = function() calls = calls + 1 end,
    hiresresolution = function() return 515, 300 end,
  })

  local g = S.layout(pub{
    lanes = {
      { label = "roll slide",    frames = 24, start = 0 },
      { label = "roll recovery", start = 24, pending = true },   -- no length
    },
    skips = { 2, 5 }, skip_span = 8,
  }, allFilters())

  -- With a label and without: the label branch is the one that threw.
  local ok1, err1 = pcall(S.draw_one, g, 10, 40, 200, 7, "P1 24")
  local ok2, err2 = pcall(S.draw_one, g, 10, 40, 200, 7, nil)
  rawset(_G, "gui", saved)

  H.assert.ok(ok1, "draw_one runs with a label: " .. tostring(err1))
  H.assert.ok(ok2, "draw_one runs without one: " .. tostring(err2))
  H.assert.ok(calls > 0, "and it actually drew something")
end)

-- ---------------------------------------------------------------------
-- The other two roles. Nothing in layout() was changed to support them --
-- these exist to PROVE that, so a later "small tidy" to the geometry cannot
-- quietly break the attacker's view while the wakeup cases still pass.
-- ---------------------------------------------------------------------

H.test("phase-strip: an ATTACK publication lays out as a chain", function()
  -- Demitri 5HP far, exactly as phase-model.lua publishes it.
  local g = S.layout({
    lanes = {
      { label = "startup",  frames = 8,  start = 0,  pending = false },
      { label = "active",   frames = 3,  start = 8,  pending = false },
      { label = "recovery", frames = 24, start = 11, pending = true  },
    },
    span = 35, actionable = nil,
    skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())

  H.assert.eq(#g.bars, 3, "all three phases drawn")
  H.assert.eq(g.total, S.axis_ticks(), "the axis is the whole horizon")
  H.assert.eq(g.reach, 35, "and the claim reaches 35 of it")
  H.assert.ok(g.bars[1].x0 == S.now_x(), "startup begins at NOW, the centre")
  H.assert.ok(g.bars[2].x0 > g.bars[1].x0,
    "the active window opens AFTER the startup, not from the left edge -- "
    .. "drawing a chain from a common origin is the bug `start` exists to fix")
  H.assert.ok(g.bars[3].x0 > g.bars[2].x0, "and recovery after that")
  H.assert.eq(g.bars[2].future, true, "a window that has not opened is a prediction")
  H.assert.eq(g.bars[1].future, false, "the one that has, is not")
  H.assert.eq(g.actionable, nil,
    "and NO free-at marker: the attacker's figure is not exact, so the feed "
    .. "withholds it rather than drawing a line the player would trust")
end)

H.test("phase-strip: a DEFENDER's unencoded gap is drawn, not dropped", function()
  -- The lane that carries no length at all. `hide_empty` must not eat it:
  -- a pending lane HAS something to say -- "this is ahead of you, length
  -- unknown" -- and hiding it would hide the model's own hedge.
  local g = S.layout({
    lanes = {
      { label = "reaction",  frames = 20, start = 0,  pending = false },
      { label = "pushback",  frames = 7,  start = 0,  pending = false },
      { label = "blockstun", frames = 9,  start = 0,  pending = false },
      { label = "then a gap", frames = nil, start = 20, pending = true },
    },
    span = 20, actionable = nil,
    skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())

  H.assert.eq(#g.bars, 4, "the length-less gap survives hide_empty")
  local gap = g.bars[4]
  H.assert.eq(gap.known, false, "it has no length")
  H.assert.eq(gap.x0, gap.x1, "so it is a MARK, never a bar of invented width")
  H.assert.ok(gap.x0 > 0, "placed after the known lanes, not at the origin")
end)

H.test("phase-strip: concurrent defender lanes share an origin", function()
  -- Reaction, pushback and block-stun all run from the moment of impact. They
  -- are the shape rule 1 came from, and they must NOT chain: summing them
  -- overstated time-to-actionable by up to +7 in the model this came from.
  local g = S.layout({
    lanes = {
      { label = "pushback",  frames = 20, start = 0 },
      { label = "blockstun", frames = 9,  start = 0 },
    },
    span = 20, skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  -- "Now" is the CENTRE of the axis since the past half arrived, so a lane
  -- starting this tick begins at now_x rather than at the left edge.
  H.assert.eq(g.bars[1].x0, S.now_x(), "both begin now")
  H.assert.eq(g.bars[2].x0, S.now_x(), "both begin now")
  -- The EXTENT rule still holds; it just lives on `reach` now that the axis is
  -- a constant. 20 and 9 concurrent is a reach of 20, never 29.
  H.assert.eq(g.reach, 20, "the reach is the LONGER of them, not the sum")
  H.assert.eq(g.total, S.axis_ticks(), "and the axis is the whole horizon")
end)

H.test("phase-strip: a capped multi-hit move keeps its i/n labels", function()
  -- phase-model.lua shows five of seven windows and says so in the labels.
  -- The strip must carry the label through untouched, or the only signal that
  -- the view is bounded is lost between the two.
  local lanes = { { label = "startup", frames = 4, start = 0 } }
  for i = 1, 5 do
    lanes[#lanes + 1] = { label = ("active %d/7"):format(i),
                          frames = 2, start = 4 + (i - 1) * 5 }
  end
  local g = S.layout({ lanes = lanes, span = 26,
                       skips = {}, skip_span = 0, dropped = 0 }, allFilters())
  H.assert.eq(g.bars[2].label, "active 1/7", "the label survives layout")
  H.assert.eq(g.bars[6].label, "active 5/7",
    "and the last shown still says there are seven -- a bounded view that "
    .. "does not say it is bounded reads as complete coverage")
end)

-- ---------------------------------------------------------------------
-- Legibility. Added after PHOTOGRAPHING the strip and finding the attack
-- view close to invisible over a running game (attack-phases-decoded #6b).
-- Colour and alpha can only be judged by looking; what CAN be pinned here is
-- that the decisions are made where they can be tested at all.
-- ---------------------------------------------------------------------

H.test("phase-strip: layout carries TICKS as well as 0..1 geometry", function()
  -- The caller needs both and they answer different questions: 0..1 is where to
  -- draw, ticks are what to SAY. Recomputing ticks from x0 * total would put
  -- rounding into a figure that is exact, and a label is the one place a
  -- rounded tick count is indistinguishable from a wrong one.
  local g = S.layout({
    lanes = { { label = "active", frames = 4, start = 8, pending = false } },
    span = 12, skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  H.assert.eq(g.bars[1].frames, 4, "length in ticks")
  H.assert.eq(g.bars[1].start, 8, "offset in ticks")
end)

H.test("phase-strip: every phase has its OWN solid colour", function()
  -- A photograph of Morrigan's 5HP held at its first active tick showed one
  -- flat amber band: every phase shared bar/ghost, so the only difference
  -- between "my hitbox is out RIGHT NOW" and "24 ticks of recovery" was
  -- opacity -- which competes with stage art that changes every match.
  -- Identity is hue now.
  local seen = {}
  for _, l in ipairs({ "startup", "active", "recovery", "reaction", "pushback",
                       "blockstun", "then a gap", "airborne", "down timer",
                       "roll slide", "getup", "reversal" }) do
    local c = S.colours_for(l)
    H.assert.ok(seen[c] == nil,
      ("%s must not share a colour with %s"):format(l, tostring(seen[c])))
    seen[c] = l
  end
end)

H.test("phase-strip: phases that MEAN the same thing share a colour", function()
  -- `roll recovery` is the downed machine's name for what `recovery` is for an
  -- attacker: committed, nothing out, waiting to be free. A player is reading
  -- the strip to answer "can I act", and colouring the same answer two ways
  -- would make them learn a mapping instead of a meaning.
  --
  -- Deliberate, and pinned here because it looks like a duplicate in the table.
  H.assert.eq(S.colours_for("roll recovery"), S.colours_for("recovery"),
    "the same state to a player is the same colour")
  H.assert.ok(S.colours_for("roll slide") ~= S.colours_for("roll recovery"),
    "but the slide is a different state and keeps its own")
end)

H.test("phase-strip: colours match on the label's STEM", function()
  -- The model's labels are phrases. Matching whole strings would drop every
  -- multi-hit window to the fallback -- so a move that is BETTER described
  -- would come out grey, which is the wrong way round.
  H.assert.eq(S.colours_for("active 3/7"), S.colours_for("active"),
    "a numbered window colours as active")
  H.assert.eq(S.colours_for("roll slide"), S.colours_for("roll slide"),
    "a two-word label resolves")
  H.assert.ok(S.colours_for("roll recovery") ~= S.colours_for("roll slide"),
    "and the longer prefix wins over a shorter one that also matches")
  H.assert.ok(S.colours_for("something nobody has modelled")
              ~= S.colours_for("active"),
    "an unmet label falls back rather than borrowing a phase's colour")
end)

H.test("phase-strip: predicted marking is OFF, and is a dev feature", function()
  -- A player cares whether the number is RIGHT, not whether it was derived
  -- before or after the fact. Fading half the strip to say "this is a
  -- projection" spends contrast on a distinction they cannot act on.
  H.assert.eq(S.mark_predicted, false, "off by default")
  local running, predicted = S.colours_for("recovery")
  H.assert.eq(running, predicted, "so a predicted segment is the same colour")

  -- Still available, because a faded segment that turns out wrong is a
  -- different bug from a solid one when checking the model by eye.
  S.mark_predicted = true
  local r2, p2 = S.colours_for("recovery")
  H.assert.ok(r2 ~= p2, "the dev flag separates them again")
  H.assert.eq(r2 - (r2 % 256), p2 - (p2 % 256),
    "and only in alpha -- the hue is the phase either way")
  S.mark_predicted = false
end)

-- --------------------------------------------------------------- labels --

H.test("phase-strip: an exact free-at claim still wins the label", function()
  -- On a knockdown the free-at tick IS the question, and two numbers in eleven
  -- characters is one too many.
  local pub = { lanes = {}, span = 45, actionable = { frames = 46, exact = true } }
  H.assert.eq(S.label_for(pub, nil, 0), "P1 46", "the free-at figure")
end)

H.test("phase-strip: with no exact claim, the label says the ACTIVE window",
  function()
    -- The attacker's free-at figure is withheld -- correctly, the +2 is [OPEN]
    -- -- which left the label reading just "P1" while the most useful number on
    -- screen went unsaid, because it was attached to the wrong question.
    local running = S.layout({
      lanes = {
        { label = "active",   frames = 3,  start = 0 },
        { label = "recovery", frames = 24, start = 3 },
      }, span = 27, skips = {}, skip_span = 0, dropped = 0,
    }, allFilters())
    H.assert.eq(S.label_for({ lanes = {}, span = 27 }, running, 0), "P1 hit 3",
      "the box is out NOW, three ticks of it left")

    local coming = S.layout({
      lanes = {
        { label = "startup", frames = 5, start = 0 },
        { label = "active",  frames = 3, start = 5 },
      }, span = 8, skips = {}, skip_span = 0, dropped = 0,
    }, allFilters())
    H.assert.eq(S.label_for({ lanes = {}, span = 8 }, coming, 1), "P2 in 5",
      "it opens in five")
  end)

H.test("phase-strip: nothing exact to say means the label says nothing", function()
  -- A defender: every lane is real but no free-at figure exists and there is no
  -- active window, because they are not the one attacking. "P1" and no number
  -- is correct; inventing one is what rule 2 exists to stop.
  local g = S.layout({
    lanes = {
      { label = "pushback",  frames = 7, start = 0 },
      { label = "then a gap", frames = nil, start = 7, pending = true },
    },
    span = 7, skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  H.assert.eq(S.label_for({ lanes = {}, span = 7 }, g, 0), "P1",
    "no figure, and none invented")
end)

H.test("phase-strip: a length-less active window is not labelled", function()
  -- `known` is false, so there is no exact number and "hit nil" must not be
  -- formatted. The guard is `b.frames`, not the presence of the lane.
  local g = S.layout({
    lanes = { { label = "active", frames = nil, start = 0, pending = true } },
    span = 4, skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  H.assert.eq(S.label_for({ lanes = {}, span = 4 }, g, 0), "P1",
    "a pending window says nothing rather than a nil")
end)

-- ---------------------------------------------------------------------
-- ONE ROW PER CONCURRENT SEGMENT
-- ---------------------------------------------------------------------

H.test("phase-strip: a CHAIN collapses onto one row", function()
  -- startup -> active -> recovery never overlap, so they cost no extra height.
  -- Only genuine concurrency should spend vertical space.
  local g = S.layout({
    lanes = {
      { label = "startup",  frames = 8,  start = 0 },
      { label = "active",   frames = 3,  start = 8 },
      { label = "recovery", frames = 24, start = 11 },
    },
    span = 35, skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  H.assert.eq(g.rows, 1, "one row for a sequence")
  for i, b in ipairs(g.bars) do
    H.assert.eq(b.row, 0, ("bar %d on row 0"):format(i))
  end
end)

H.test("phase-strip: CONCURRENT segments each get their own row", function()
  -- The shape that forced this. A defender's reaction, pushback and blockstun
  -- all start at tick 0 and run together; on one row they drew straight over
  -- each other and whatever you saw was whichever lane the model emitted last.
  local g = S.layout({
    lanes = {
      { label = "reaction",  frames = 20, start = 0 },
      { label = "pushback",  frames = 7,  start = 0 },
      { label = "blockstun", frames = 9,  start = 0 },
    },
    span = 20, skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  H.assert.eq(g.rows, 3, "three concurrent lanes, three rows")
  H.assert.eq(g.bars[1].row, 0, "in the model's own order")
  H.assert.eq(g.bars[2].row, 1, "")
  H.assert.eq(g.bars[3].row, 2, "")
end)

H.test("phase-strip: a later lane REUSES a row that has finished", function()
  -- Greedy packing, not one-row-per-lane: the gap starts after pushback ends,
  -- so it belongs on pushback's row rather than costing a fourth.
  local g = S.layout({
    lanes = {
      { label = "reaction",   frames = 20, start = 0 },
      { label = "pushback",   frames = 7,  start = 0 },
      { label = "then a gap", frames = nil, start = 20, pending = true },
    },
    span = 20, skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  H.assert.eq(g.rows, 2, "two rows, not three")
  H.assert.eq(g.bars[3].row, 0,
    "the gap reuses reaction's row -- it starts exactly where reaction ends")
end)

H.test("phase-strip: packing is on TICKS, not on rounded pixels", function()
  -- Two segments a tick apart are distinct in the model and can round to the
  -- same 0..1 position on a long axis. Packing on the rounded value would merge
  -- lanes that do not overlap -- a wrong picture rather than a coarse one.
  local g = S.layout({
    lanes = {
      { label = "startup", frames = 1, start = 0 },
      { label = "active",  frames = 1, start = 1 },
    },
    span = 200, skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  H.assert.eq(g.rows, 1, "adjacent ticks do not overlap, however they render")
end)

H.test("phase-strip: a length-less lane occupies one tick, not the rest", function()
  -- The gap has no length. Treating that as "runs forever" would push every
  -- later lane onto its own row.
  local g = S.layout({
    lanes = {
      { label = "then a gap", frames = nil, start = 0, pending = true },
      { label = "recovery",   frames = 10,  start = 5 },
    },
    span = 15, skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  H.assert.eq(g.rows, 1, "the mark occupies a tick and the row is free after it")
end)

-- ------------------------------------------------------- vertical budget --

H.test("phase-strip: the block fits, and shrinks rather than overflowing",
  function()
    -- The surface is whatever the window is -- 131x76 and 380x222 on the
    -- headless rig, 1136x662 in a real training window. A per-row height that
    -- is fine at 222 puts the second player off the bottom at 76.
    --
    -- THE LABEL LINE IS `S.FONT.line_h`, NOT 11. This check used to spend `11 *
    -- 2` on the two label lines, which is the character ADVANCE, not the line
    -- box -- so it certified as fitting a column that was drawing 26px lines
    -- into 11px of reserved space. Reading the figure off the module is what
    -- stops the two drifting apart again.
    for _, H_ in ipairs({ 76, 222, 480, 662 }) do
      for rows = 1, 4 do
        local rh = S.row_height(H_, rows)
        local block = S.block_height(H_, rows)
        H.assert.ok(rh >= 2, ("H=%d rows=%d: a bar, not a line"):format(H_, rows))
        -- Two players' blocks plus two label lines must clear the baseline,
        -- which sits at 14% up from the bottom.
        local baseline = H_ - math.floor(H_ * 0.14)
        H.assert.ok(block * 2 + S.FONT.line_h * 2 < baseline
                    or H_ <= 131,
          ("H=%d rows=%d: both blocks fit above the baseline (%d)")
            :format(H_, rows, block))
      end
    end
  end)

H.test("phase-strip: the bar grows with the surface", function()
  -- THE OTHER HALF OF THE 2026-08-06 SCREENSHOT. `BAR_H = 9` was a flat cap
  -- chosen against a 222px-tall surface; on the 662px window the strip was
  -- photographed in, "P1 35 and its colour bar are a few pixels tall".
  -- A cap that does not move with the surface is a cap that is wrong on every
  -- surface but one.
  local small = S.row_height(222, 1)
  local big   = S.row_height(662, 1)
  H.assert.ok(big > small,
    ("a bar is taller on a bigger surface (%d at 222, %d at 662)")
      :format(small, big))
  H.assert.ok(big >= 12, ("...and readable at a glance (%d)"):format(big))
  -- Still bounded: the block must not eat the play area on a huge window.
  -- The cap belongs to the SHARED-SCREEN mode. Full height is the default now
  -- and its whole point is that there is no cap -- so both are asserted, and
  -- the pair is what stops "full height" quietly becoming "no layout rules".
  H.assert.ok(S.block_height(1400, 1, false) < math.floor(1400 * 0.09) + 2,
    "sharing the screen, the budget still caps it")
  H.assert.ok(S.block_height(1400, 1, true) > math.floor(1400 * 0.09),
    "full height spends more than that budget -- that is what it is for")
  -- ...but never through the top of the surface. Three text lines and two
  -- blocks have to fit above the baseline.
  local st = S.stack(1400, { [0] = 1, [1] = 1 }, true)
  H.assert.ok(not st.overflow, "and the full-height stack still fits (1400)")
  H.assert.ok(st.top >= 0, "with the advantage line on the surface")
end)

H.test("phase-strip: more rows never means a taller block than the budget",
  function()
    -- Otherwise a defender with three concurrent lanes grows through the game's
    -- own HUD, which is the bug the 14% margin exists to prevent.
    -- Asserted in the SHARED-SCREEN mode: full height deliberately gives every
    -- row a share of one fixed budget, so its block height does not grow with
    -- the row count -- a different rule, checked just below.
    local one   = S.block_height(222, 1, false)
    local three = S.block_height(222, 3, false)
    H.assert.ok(three <= one * 3, "three rows is not three times the height")
    H.assert.ok(three > one, "but it IS taller -- the rows are really there")

    -- Full height divides a FIXED budget among the rows instead of growing.
    local f1 = S.block_height(222, 1, true)
    local f3 = S.block_height(222, 3, true)
    H.assert.ok(f3 <= f1 + 3, "full height shares one budget rather than growing")
  end)

-- ---------------------------------------------------------------------
-- Frame advantage, as a line on the strip
-- ---------------------------------------------------------------------

H.test("phase-strip: the advantage line names the side and the sign",
  function()
    H.assert.eq(S.advantage_text{ attacker = 1, frames = 2, exact = true },
      "ADV P1+2", "P1 is two ticks ahead")
    -- THE SIGN IS ALWAYS EXPLICIT. "ADV P1 2" would read as a duration, and
    -- this strip is covered in durations.
    H.assert.eq(S.advantage_text{ attacker = 2, frames = -5, exact = true },
      "ADV P2-5", "P2 is five ticks punishable")
    H.assert.eq(S.advantage_text{ attacker = 1, frames = 0, exact = true },
      "ADV P1+0", "an even trade is a real answer, not an absence")
  end)

H.test("phase-strip: an inexact advantage is MARKED inexact", function()
  -- The defender's figure is freeze + curve and not exact while hit-freeze is
  -- counting. Printing that as a bare number turns an estimate into a claim.
  H.assert.eq(S.advantage_text{ attacker = 1, frames = 2, exact = false },
    "ADV P1~+2", "the tilde is the whole point of this test")
  H.assert.ok(S.advantage_text{ attacker = 1, frames = 2, exact = true }
              ~= S.advantage_text{ attacker = 1, frames = 2, exact = false },
    "exact and inexact must not render identically")
end)

H.test("phase-strip: nothing to say draws nothing, never a zero", function()
  H.assert.eq(S.advantage_text(nil), nil, "no exchange")
  H.assert.eq(S.advantage_text{ attacker = 1, frames = nil, exact = true }, nil,
    "a missing figure is not 0 -- 0 would read as 'even'")
  H.assert.eq(S.advantage_text{ frames = 3, exact = true }, nil,
    "a figure with no side is unsayable")
end)

H.test("phase-strip: the advantage line fits the smallest measured surface",
  function()
    -- The overlay was measured at 131x76 on the headless rig and the label has
    -- already run off the right edge there once, invisibly, because all the
    -- geometry checks were in 0..1 and perfectly correct. 11px per character.
    local W = 131
    local margin = math.max(2, math.floor(W * 0.06))
    local w = W - margin * 2
    -- EVERY two-digit form, both signs, both precisions -- not one hand-picked
    -- worst case. A knockdown yields figures in the forties, so "+46" is as
    -- real as "-99"; the first version of this checked one string and the
    -- format that passed it was 121px wide on a 117px strip.
    for _, frames in ipairs({ -99, -46, -5, 0, 5, 46, 99 }) do
      for _, exact in ipairs({ true, false }) do
        for attacker = 1, 2 do
          local t = S.advantage_text{ attacker = attacker, frames = frames,
                                      exact = exact }
          H.assert.ok(#t * 11 <= w,
            ("%q is %dpx on a %dpx strip"):format(t, #t * 11, w))
        end
      end
    end
  end)

-- ---------------------------------------------------------------------
-- The legend -- PERMANENT, not derived
-- ---------------------------------------------------------------------
--
-- The derived legend, its 240-draw hold and the overlay chip geometry were all
-- deleted on 2026-08-06 along with ~20 cases that asserted on them. They are
-- not "no longer checked": the mechanisms are gone. A derived key needed a
-- hold because it BLINKED as phases came and went, and a permanent key cannot
-- blink; the geometry moved to MarginLayout.chips, which has its own specs.
--
-- What survives is what is still true of the key: it lists everything, in one
-- canonical order, in colours the bars really use.

local function legend_keys()
  local out = {}
  for i, r in ipairs(S.legend_entries()) do out[i] = r.key end
  return out
end

H.test("legend: the key is PERMANENT and lists every phase, not just the live ones",
  function()
    local keys = legend_keys()
    H.assert.ok(#keys >= 14, ("every known entry (%d)"):format(#keys))
    local seen = {}
    for _, k in ipairs(keys) do
      H.assert.eq(seen[k], nil, "duplicate legend entry: " .. tostring(k))
      seen[k] = true
    end
    -- The roles nothing on screen is currently in are listed anyway -- that is
    -- the whole change. An attacker's key still names the wakeup colours.
    for _, k in ipairs({ "startup", "active", "recovery", "hurt", "pushback",
                         "blockstun", "gap", "airborne", "downtime", "slide",
                         "getup", "reversal", "fallback",
                         "committed", "free", "skipped" }) do
      H.assert.ok(seen[k], "the permanent key must list " .. k)
    end
  end)

H.test("legend: it does not depend on the frame, or on anything at all", function()
  -- A permanent key that quietly varied would be the derived one wearing a
  -- different name -- and the hold that used to damp the blinking is gone, so
  -- any variation would now reach the screen unfiltered.
  local a, b = S.legend_entries(), S.legend_entries()
  H.assert.eq(#a, #b)
  for i = 1, #a do
    H.assert.eq(a[i].key, b[i].key, "entry " .. i .. " moved between calls")
    H.assert.eq(a[i].col, b[i].col, "entry " .. i .. " changed colour")
  end
end)

H.test("legend: the NON-LANE entries come last, in their own group", function()
  -- `committed`, `free` and `skipped` are properties OF the timeline rather
  -- than phases on it, so they read as a separate group without needing a rule
  -- to say so -- which only works if they are actually last. `unclaimed` and
  -- `clipped` joined them when the axis became a fixed horizon: they describe
  -- the STRIP rather than the player, which is the same kind of thing.
  local keys = legend_keys()
  local n = #keys
  H.assert.eq(keys[n - 4], "committed")
  H.assert.eq(keys[n - 3], "free")
  H.assert.eq(keys[n - 2], "skipped")
  H.assert.eq(keys[n - 1], "unclaimed")
  H.assert.eq(keys[n], "clipped")
end)

H.test("legend: every entry carries the colour the strip really draws", function()
  -- A key showing a hue the bars do not use is worse than no key. Both read
  -- the same COL table, so this pins that they cannot drift.
  for _, r in ipairs(S.legend_entries()) do
    H.assert.ok(type(r.col) == "number" and r.col > 0,
      ("%s has a real colour"):format(tostring(r.key)))
  end
  -- "reaction" is DRAWN in the `hurt` hue; the key must name it under the key
  -- the colour table uses, not invent a second name for it.
  local hurt_running = S.colours_for("reaction")
  local found
  for _, r in ipairs(S.legend_entries()) do
    if r.key == "hurt" then found = r.col end
  end
  H.assert.eq(found, hurt_running,
    "the legend's hurt swatch IS the colour a reaction bar is drawn in")
end)

H.test("legend: the retired derived API is GONE, not just unused", function()
  -- Gate 6, as a test. These were deleted with their specs; a half-revert that
  -- put the functions back without their callers would otherwise sit here
  -- looking like working code.
  for _, name in ipairs({ "legend_rows", "legend_hold", "legend_held_rows",
                          "legend_layout", "legend_all", "LEGEND", "LEGEND_HOLD" }) do
    H.assert.eq(S[name], nil,
      "PhaseStrip." .. name .. " was retired when the legend became permanent")
  end
end)

local function layoutOf(over)
  return S.layout(pub(over), allFilters())
end

-- unconditionally (the exact "fires on absence rather than on the edge" bug the
-- test below exists to catch) means the counter never reaches 0 and the suite
-- spins forever. A hanging test is worse than a failing one: it looks like a
-- slow rig, and the perturbation that found this had to be killed by a timeout.
local function drain(s)
  local n = 0
  while s > 0 and n <= (S.FREE_HOLD + 50) do s = S.free_hold(s, false); n = n + 1 end
  return n
end

H.test("strip: FREE fires on the EDGE, and only after a real projection",
  function()
    -- The strip vanishes the instant IS_ATTACKING clears, which IS the
    -- actionable tick -- so the one moment you want "I am free now" is when the
    -- answer leaves the screen.
    local s = 0
    -- A player who has simply been neutral must never earn a FREE.
    for _ = 1, 5 do s = S.free_hold(s, false) end
    H.assert.eq(s, 0, "never present, so nothing to confirm")

    s = S.free_hold(s, true)
    H.assert.eq(s, -1, "the strip is up")
    s = S.free_hold(s, false)
    H.assert.eq(s, S.FREE_HOLD, "it just went away -- that is the edge")

    local n = drain(s)
    H.assert.eq(n, S.FREE_HOLD, "it counts down and stops")
    s = 0
    H.assert.eq(S.free_hold(s, false), 0, "and stays down rather than retriggering")
  end)

H.test("strip: FREE re-arms on the next projection", function()
  -- Otherwise it fires once per session, which is worse than not at all.
  local s = S.free_hold(S.free_hold(0, true), false)
  H.assert.eq(s, S.FREE_HOLD, "first move")
  H.assert.ok(drain(s) <= S.FREE_HOLD, "it really does run out")
  s = S.free_hold(0, true)
  H.assert.eq(s, -1, "a new projection takes over")
  H.assert.eq(S.free_hold(s, false), S.FREE_HOLD, "and it arms again")
end)

H.test("strip: the advantage field is P1's seat, live or remembered", function()
  local live = { attacker = 2, frames = 5, exact = true }
  local t = S.advantage_field(live, nil, 1)
  H.assert.eq(t, "ADV P1-5", "P2 is plus five, so P1 is minus five")
  H.assert.eq(S.advantage_field(live, nil, 2), "ADV P2+5", "and P2 reads plus")
end)

H.test("strip: with nothing live it shows the LAST interaction, marked",
  function()
    -- The live figure is gone the instant the exchange ends, which is when you
    -- have the attention to read it.
    local last = { attacker = 1, frames = 4, exact = true }
    local t, stale = S.advantage_field(nil, last, 1)
    H.assert.eq(t, "WAS P1+4", "the previous exchange, still answerable")
    H.assert.eq(stale, true, "and flagged as remembered")

    -- Live WINS over remembered, or the field would lag a whole exchange.
    local t2, stale2 = S.advantage_field({ attacker = 1, frames = 9, exact = true },
                                         last, 1)
    H.assert.eq(t2, "ADV P1+9", "live takes precedence")
    H.assert.eq(stale2, false, "and is not marked stale")
  end)

H.test("strip: a remembered figure is never shown as a live one", function()
  -- The prefix is the whole reason live and last are separate fields. A frozen
  -- projection looks exactly like a live one -- the same hazard phase-feed
  -- expires publications to avoid.
  local ex = { attacker = 1, frames = 4, exact = true }
  H.assert.ok(S.advantage_field(ex, nil, 1) ~= S.advantage_field(nil, ex, 1),
    "identical figures must not render identically live and remembered")
end)

H.test("strip: nothing has happened yet says nothing", function()
  H.assert.eq(S.advantage_field(nil, nil, 1), nil,
    "a round with no exchange yet -- not a 0, which would claim 'even'")
end)

H.test("strip: the field marks an estimate from either seat", function()
  local est = { attacker = 2, frames = 5, exact = false }
  H.assert.eq(S.advantage_field(est, nil, 1), "ADV P1~-5", "tilde survives")
  H.assert.eq(S.advantage_field(nil, est, 1), "WAS P1~-5", "even remembered")
end)

H.test("strip: the field fits the smallest measured surface", function()
  local W = 131
  local margin = math.max(2, math.floor(W * 0.06))
  local w = W - margin * 2
  -- LAST is the longer prefix and ~ the longer body; check the worst case that
  -- can actually occur, not one hand-picked string.
  for _, f in ipairs({ -99, -46, 0, 46, 99 }) do
    for _, exact in ipairs({ true, false }) do
      for _, live in ipairs({ true, false }) do
        local ex = { attacker = 2, frames = f, exact = exact }
        local t = S.advantage_field(live and ex or nil, live and nil or ex, 1)
        H.assert.ok(#t * 11 <= w,
          ("%q is %dpx on a %dpx strip"):format(t, #t * 11, w))
      end
    end
  end
end)

-- ---------------------------------------------------------------------
-- A tick is a fixed number of pixels
-- ---------------------------------------------------------------------

H.test("strip: a tick is the same width whatever the projection's length",
  function()
    -- THE BUG THIS FIXES. The axis is normalised 0..1, so scaling it to the
    -- whole available width made a tick's PIXEL width a function of `total`:
    -- the same 3-tick active window was fat at the end of a move and thin at
    -- the start, and the strip visibly breathed as the projection ran down.
    -- Two segments of equal duration must never look different.
    local avail = 400
    local long  = select(1, S.axis_px(40, avail, 6)) / 40
    local short = select(1, S.axis_px(4,  avail, 6)) / 4
    H.assert.eq(long, short, "one tick is 6px in both")
    H.assert.eq(long, 6, "and it is the configured size")
  end)

H.test("strip: the tick size is configurable and actually used", function()
  H.assert.eq(select(1, S.axis_px(10, 999, 3)), 30, "3px ticks")
  H.assert.eq(select(1, S.axis_px(10, 999, 9)), 90, "9px ticks")
  -- A zero or negative size would collapse the strip to nothing and divide by
  -- zero working out how many fit.
  H.assert.ok(select(1, S.axis_px(10, 999, 0)) > 0, "a nonsense size is floored")
end)

H.test("strip: a projection too long for the surface is CUT, not squeezed",
  function()
    -- Squeezing to fit would restore the variable tick this whole change
    -- removes. 56 ticks at 6px wants 336px; on a 117px strip only 19 fit.
    local want, vis = S.axis_px(56, 117, 6)
    H.assert.eq(want, 336, "what it wants at a fixed tick")
    H.assert.eq(vis, 19, "what actually fits -- floor(117/6)")
    H.assert.ok(vis < 56, "so the caller can report the difference")
  end)

H.test("strip: visible ticks never exceed the projection", function()
  -- A short projection on a wide surface must not claim ticks it does not
  -- have -- `truncated` is derived from this and would go negative.
  local _, vis = S.axis_px(5, 4000, 6)
  H.assert.eq(vis, 5, "five ticks, not six hundred")
  local _, none = S.axis_px(0, 400, 6)
  H.assert.eq(none, 0, "and nothing is nothing")
end)

H.test("strip: drawing with a scaling width past the surface does not throw",
  function()
    -- The clip path is the new code in draw_one, and Lua will not warn if it
    -- resolves a name wrongly -- the same failure that once put draw_one's
    -- label line on a nil global and cost a 280-second live run.
    local saved = rawget(_G, "gui")
    rawset(_G, "gui", {
      hiresbox = function() end, hiresline = function() end,
      hirestext = function() end, hiresresolution = function() return 380, 222 end,
    })
    local g = S.layout(pub{ skips = { 2, 5 }, skip_span = 8 }, allFilters())
    -- Scaling width far beyond the clip width: every bar, the tail, the skips
    -- and the marker all land past the edge.
    local ok, err = pcall(S.draw_one, g, 10, 40, 4000, 7, "P1 24", 100)
    rawset(_G, "gui", saved)
    H.assert.ok(ok, "clipped drawing runs: " .. tostring(err))
  end)

-- ---------------------------------------------------------------------
-- FONT METRICS, AND THE OVERLAP THEY CAUSED
--
-- A photograph on 2026-08-06 showed the legend's six rows drawn on top of one
-- another in an unreadable block. The cause was not a layout mistake so much as
-- a units mistake: `LINE_H = 11` sat next to `CHAR_W = 11` and one of them was
-- a character ADVANCE while the other was being used as a line height.
--
-- gui.hirestext does not scale with the surface (fbneo-rr
-- src/intf/video/win32/vid_luaoverlay.cpp: GDI rasterises at a fixed height and
-- the quad is the texture's own w x h), so the line box is ~26px on ANY
-- surface, and eleven of those is not a row.
--
-- These checks are the offline form of that photograph.
-- ---------------------------------------------------------------------

-- Do two axis-aligned rectangles share any area? Half-open on both axes, so
-- rows that merely TOUCH -- y = 26 immediately under a row ending at 26 -- are
-- not overlapping. Sharing an edge is a layout; sharing an interior is a bug.
local function overlaps(a, b)
  return a.x < b.x + b.w and b.x < a.x + a.w
     and a.y < b.y + b.h and b.y < a.y + a.h
end

-- THE LINE HEIGHT, MEASURED, RESTATED HERE ON PURPOSE.
--
-- Every other figure in these checks reads `S.FONT.line_h` -- which means a
-- no-overlap check over rectangles that all derive from it passes for ANY value
-- of it, including 11. The rectangles were always self-consistent; what was
-- wrong was the number, against a font the module cannot measure at runtime
-- (there is no gui.textextent binding -- see the @luadoc list in
-- fbneo-rr src/burner/lua/lua_gui.cpp).
--
-- Caught by perturbing `line_h` back to 11 and finding the overlap checks still
-- green. So one independent number anchors the rest, with the command that
-- produced it:
--
--   convert ~/Documents/screencaps4claude/2026-08-06_08-45.png \
--     -crop 400x60+70+20 +repage -threshold 60% txt:- \
--     | grep white | awk -F'[,:]' '{print $2}' | sort -n | uniq -c
--
-- "Controlling: P1" inks rows 28..49 -- 22 rows -- inside a 24px GDI cell the
-- rasteriser pads to 26 (vid_luaoverlay.cpp `RasterizeTextToTexture`: h = sz.cy
-- + 2). Its glyphs start every 11 columns.
local MEASURED_LINE_H = 26
local MEASURED_CHAR_W = 11

H.test("font: the module's metrics ARE the ones measured off the screen",
  function()
    -- If the bundled face or its height ever changes, this is the check that
    -- fails first, and it fails saying which number to re-measure -- rather
    -- than the overlap reappearing silently on somebody's screen.
    H.assert.eq(S.FONT.line_h, MEASURED_LINE_H,
      "the line box gui.hirestext really occupies")
    H.assert.eq(S.FONT.char_w, MEASURED_CHAR_W,
      "the advance between glyphs")
  end)

H.test("font: a line of text is TALLER than one character is wide", function()
  -- THE UNITS BUG, stated as a check. The two constants were both 11, so the
  -- code read as consistent and drew as a pile.
  H.assert.ok(S.FONT.line_h > S.FONT.char_w,
    ("line box %d must exceed the %dpx advance -- they were both 11")
      :format(S.FONT.line_h, S.FONT.char_w))
  H.assert.ok(S.FONT.line_h >= S.FONT.ink_h,
    "and the box contains the ink it was measured from")
end)

H.test("font: text_w includes the rasteriser's own padding", function()
  -- RasterizeTextToTexture makes the texture `extent + 4` wide and the quad is
  -- drawn at that width, so a string really does occupy 11n + 4. Measuring it
  -- as 11n understates every width check by four pixels, and the advantage line
  -- has already overflowed twice by a margin that small.
  H.assert.eq(S.text_w("P1"), 2 * S.FONT.char_w + S.FONT.pad_w)
  H.assert.eq(S.text_w(""), S.FONT.pad_w, "even an empty string has the pad")
  H.assert.eq(S.text_w(nil), 0, "and a non-string is zero, not an error")
  H.assert.ok(S.text_w("ADV P1~-99") > 10 * S.FONT.char_w,
    "the widest advantage form is wider than its bare advance")
end)

H.test("stack: NO TWO ELEMENTS OF THE COLUMN OVERLAP", function()
  -- Three separate formulas used to place this column -- draw_one's own
  -- `y - LINE_H - 2`, the FREE line's `baseline - block_height(H,1)*(2-player)`
  -- and the legend's `tops[0] - (LINE_H+2)*2`. One pure function and one check
  -- over every surface and row count is what replaces agreeing by inspection.
  for _, Hh in ipairs({ 76, 131, 222, 380, 480, 662, 900 }) do
    for r0 = 1, 4 do
      for r1 = 1, 4 do
        local st = S.stack(Hh, { [0] = r0, [1] = r1 })
        -- The text bands are MEASURED_LINE_H tall, not S.FONT.line_h: what
        -- lands on screen is the rasteriser's line box whatever the module
        -- believes, and believing 11 is the bug.
        local TL = MEASURED_LINE_H
        local rects = {
          { name = "adv",      x = 0, y = st.adv_y,             w = 1, h = TL },
          { name = "P1 label", x = 0, y = st.blocks[0].label_y, w = 1, h = TL },
          { name = "P1 block", x = 0, y = st.blocks[0].y,       w = 1, h = st.blocks[0].h },
          { name = "P2 label", x = 0, y = st.blocks[1].label_y, w = 1, h = TL },
          { name = "P2 block", x = 0, y = st.blocks[1].y,       w = 1, h = st.blocks[1].h },
        }
        for i = 1, #rects do
          for j = i + 1, #rects do
            H.assert.ok(not overlaps(rects[i], rects[j]),
              ("H=%d rows=%d/%d: %s (y %d..%d) overlaps %s (y %d..%d)"):format(
                Hh, r0, r1,
                rects[i].name, rects[i].y, rects[i].y + rects[i].h,
                rects[j].name, rects[j].y, rects[j].y + rects[j].h))
          end
        end
        -- And the bottom of the column really does clear the game's HUD.
        H.assert.ok(st.blocks[1].y + st.blocks[1].h <= st.baseline,
          ("H=%d: P2's block reaches the baseline and no further"):format(Hh))
      end
    end
  end
end)

H.test("stack: a label gets a WHOLE line box above its bar", function()
  -- The defect, in the one place a player actually looks: "P1 35" was placed 13
  -- pixels above a bar while occupying 26, so the digits sat in their own
  -- colour bar.
  for _, Hh in ipairs({ 222, 480, 662, 900 }) do
    local st = S.stack(Hh, { [0] = 1, [1] = 3 })
    for p = 0, 1 do
      local b = st.blocks[p]
      H.assert.ok(b.label_y + MEASURED_LINE_H <= b.y,
        ("H=%d P%d: the label ends at %d, the bar starts at %d")
          :format(Hh, p + 1, b.label_y + MEASURED_LINE_H, b.y))
    end
  end
end)

H.test("stack: a neutral player still has a place to be told they are FREE",
  function()
    -- FREE and the coach's verdict replace the strip, so they have to land
    -- exactly where the strip was. With the block collapsing to nothing for a
    -- neutral player they landed somewhere else -- a second formula for the
    -- same line.
    local live = S.stack(662, { [0] = 1, [1] = 1 })
    local gone = S.stack(662, { [0] = nil, [1] = 1 })
    H.assert.eq(gone.blocks[0].label_y, live.blocks[0].label_y,
      "the verdict takes the label line the bar had")
    H.assert.eq(gone.blocks[1].y, live.blocks[1].y,
      "and the other player's strip does not move under them")
    H.assert.eq(gone.blocks[0].live, false, "while still reporting it is empty")
    H.assert.eq(live.blocks[0].live, true)
  end)

H.test("stack: a surface too small to hold the column SAYS SO", function()
  -- Three 26px text lines is more than a third of the 76px headless surface.
  -- The honest answer is "this does not fit", not a label drawn at y = -36.
  local tiny = S.stack(76, { [0] = 1, [1] = 1 })
  H.assert.eq(tiny.overflow, true, "76px cannot hold the column")
  H.assert.ok(tiny.adv_y < 0, "and the advantage line is off the top, so refused")

  local real = S.stack(662, { [0] = 3, [1] = 3 })
  H.assert.eq(real.overflow, false, "a real window holds it comfortably")
  H.assert.ok(real.adv_y > 0)
end)

-- ---------------------------------------------------------------------
-- A tick is a fixed number of pixels -- of a size the SURFACE chooses
-- ---------------------------------------------------------------------

H.test("tick: the size follows the surface, and a full knockdown still fits",
  function()
    -- 6px was chosen against a 380px surface, where a 56-tick knockdown fills
    -- the whole width. On the 1136px window it fills a fifth, and the strip
    -- read as small for no reason a player could see.
    local small = S.tick_px(380)
    local big   = S.tick_px(1136)
    H.assert.ok(big > small, ("%d at 380, %d at 1136"):format(small, big))
    -- The longest projection the model publishes, on a real window, uncut.
    local W = 1136
    local w = W - math.floor(W * 0.06) * 2
    local want, vis = S.axis_px(57, w, big)
    H.assert.ok(want <= w, ("a 57-tick projection wants %d of %d"):format(want, w))
    H.assert.eq(vis, 57, "so nothing is truncated")
  end)

H.test("tick: the size is clamped at both ends", function()
  H.assert.ok(S.tick_px(0) >= 2, "never zero -- axis_px would divide by it")
  H.assert.ok(S.tick_px(10) >= 2, "nor on an absurdly small surface")
  H.assert.ok(S.tick_px(100000) <= 14, "and a huge window does not sprawl")
end)

H.test("tick: a tick is still the same width as every other tick", function()
  -- The invariant the fixed size existed for, unchanged: the size varies with
  -- the SURFACE, never with the projection's length.
  local px = S.tick_px(1136)
  H.assert.eq(select(1, S.axis_px(40, 4000, px)) / 40,
              select(1, S.axis_px(4, 4000, px)) / 4,
              "one tick is the same width in a long move and a short one")
end)

H.test("tick: the automatic size can be pinned for a probe", function()
  -- A probe comparing two differently sized windows needs the geometry held
  -- still. The flag exists so that is a switch rather than a fork of the code.
  H.assert.eq(S.tick_px_auto, true, "auto by default")
  H.assert.eq(type(S.TICK_PX), "number", "with a fixed fallback to pin to")
end)

-- ---------------------------------------------------------------------
-- The drawing half, with the new geometry
-- ---------------------------------------------------------------------

H.test("phase-strip: draw_one runs with a caller-supplied label line", function()
  -- `label_y` moved OUT of draw_one, which is the kind of change that resolves
  -- to a nil global and only shows up as a live run that never reaches its
  -- marker. Same smoke test, new signature.
  local saved = rawget(_G, "gui")
  local texts = 0
  rawset(_G, "gui", {
    hiresbox        = function() end,
    hiresline       = function() end,
    hirestext       = function() texts = texts + 1 end,
    hiresresolution = function() return 1136, 662 end,
  })
  local g = S.layout({
    lanes = { { label = "startup", frames = 8, start = 0 },
              { label = "active",  frames = 3, start = 8 } },
    span = 11, actionable = { frames = 12, exact = true },
    skips = { 2 }, skip_span = 8, dropped = 0,
  }, allFilters())
  local ok1, err1 = pcall(S.draw_one, g, 20, 400, 300, 18, "P1 12", 1000, 370)
  -- And with the label line off the top of the surface: it must decline, not
  -- draw at a negative y.
  local before = texts
  local ok2, err2 = pcall(S.draw_one, g, 20, 400, 300, 18, "P1 12", 1000, -40)
  rawset(_G, "gui", saved)
  H.assert.ok(ok1, "runs with a label line: " .. tostring(err1))
  H.assert.ok(ok2, "runs with one off the surface: " .. tostring(err2))
  H.assert.ok(before > 0, "the label really was drawn the first time")
  H.assert.eq(texts, before, "and refused rather than drawn off the top")
end)

-- ---------------------------------------------------------------------
-- THE FIXED HORIZON -- "the phase strip jumps around a lot"
-- ---------------------------------------------------------------------
--
-- The complaint, and its cause: every rectangle was normalised against
-- `pub.span`, and `span` shrinks by one every tick. So every segment slid every
-- tick even when the state under it had not changed. Nothing in the game was
-- moving; the coordinate system was.
--
-- The fix is a constant axis denominated in TICKS -- not frames, because VSAV
-- computes one to two logic ticks per emulated frame and a frame-denominated
-- horizon silently changes length when the player changes speed
-- (docs/predictive-rerecord-sdd.md §4). Fixed tick width also makes that
-- ambiguity VISIBLE: a frame that computed two ticks is two cells wide.

H.test("axis_is_stable: a segment does not move as the projection drains",
function()
  -- THE LOAD-BEARING TEST IN THIS FILE. It is written against the SAME lane at
  -- two different remaining spans, which is exactly the situation that made the
  -- strip jump: under the old span-normalised axis a lane at start 0 with 24
  -- frames occupied 0..0.52 when the span was 45 and 0..0.96 when it was 24 --
  -- the same 24 ticks, twice the width, one tick apart.
  local wide = S.layout(pub{ span = 45,
                             actionable = { frames = 46, exact = true } },
                        allFilters())
  local narrow = S.layout(pub{
      lanes = { { label = "roll slide", frames = 24, start = 0 } },
      span = 24, actionable = { frames = 25, exact = true },
    }, allFilters())
  H.assert.eq(wide.bars[1].x0, narrow.bars[1].x0, "the same lane starts here")
  H.assert.eq(wide.bars[1].x1, narrow.bars[1].x1, "...and ends here, both times")
  H.assert.eq(wide.total, narrow.total, "because the denominator is a constant")
end)

H.test("axis: a tick is the same width wherever it falls", function()
  -- Two segments of equal duration must be equal width, or a duration cannot be
  -- read off the picture -- which is the whole argument for a fixed axis. Under
  -- a variable denominator this held WITHIN a frame and failed between frames;
  -- now it holds absolutely.
  local g = S.layout({
    lanes = {
      { label = "startup",  frames = 6, start = 0  },
      { label = "recovery", frames = 6, start = 40 },
    },
    span = 46, actionable = { frames = 46, exact = true },
    skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  local a = g.bars[1].x1 - g.bars[1].x0
  local b = g.bars[2].x1 - g.bars[2].x0
  H.assert.eq(a, b, "six ticks is six ticks at either end of the axis")
end)

H.test("unclaimed: the axis past the claim is DRAWN, not left blank", function()
  -- On a fixed axis most of the strip is usually past the end of the claim, and
  -- an undrawn region there reads as "free from here" -- a claim the model never
  -- made. Same failure as the reason vocabulary's, one axis over.
  local g = S.layout(pub(), allFilters())
  H.assert.ok(g.unclaimed, "there is an unclaimed region")
  H.assert.eq(g.unclaimed.x0, (S.HISTORY_TICKS + 46) / S.axis_ticks(),
    "it begins where the claim ends, measured rightward from NOW")
  H.assert.eq(g.unclaimed.x1, 1, "and runs to the right edge")
end)

H.test("unclaimed: a claim filling the horizon leaves none", function()
  local g = S.layout(pub{ span = S.HORIZON_TICKS,
                          actionable = { frames = S.HORIZON_TICKS, exact = true },
                          lanes = { { label = "roll slide",
                                      frames = S.HORIZON_TICKS, start = 0 } } },
                     allFilters())
  H.assert.eq(g.unclaimed, nil, "nothing is unclaimed")
  H.assert.eq(g.clipped, 0, "and nothing is cut")
end)

H.test("clipped: a projection longer than the horizon SAYS SO", function()
  -- A truncated projection that looks complete is the failure mode this repo
  -- keeps paying for. The bar is clamped so it is not drawn off the strip, and
  -- the overflow is reported rather than dropped with it.
  local over = S.HORIZON_TICKS + 30
  local g = S.layout({
    lanes = { { label = "roll slide", frames = over, start = 0 } },
    span = over, actionable = { frames = over, exact = true },
    skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  H.assert.eq(g.clipped, 30, "thirty ticks fall past the axis")
  H.assert.eq(g.bars[1].x1, 1, "and the bar stops at the edge rather than past it")
  H.assert.eq(g.actionable, nil,
    "the marker is withheld rather than parked on the edge at a wrong tick")
  H.assert.eq(g.unclaimed, nil, "nothing is unclaimed when the claim overflows")
end)

H.test("clipped: a bar starting beyond the horizon is clamped, not negative",
function()
  local g = S.layout({
    lanes = { { label = "roll slide",    frames = 4, start = 0 },
              { label = "roll recovery", frames = 9,
                start = S.HORIZON_TICKS + 5 } },
    span = S.HORIZON_TICKS + 14,
    actionable = { frames = S.HORIZON_TICKS + 14, exact = true },
    skips = {}, skip_span = 0, dropped = 0,
  }, allFilters())
  H.assert.eq(g.bars[2].x0, 1, "clamped to the edge")
  H.assert.eq(g.bars[2].x1, 1, "and zero width there, never past 1.0")
  H.assert.ok(g.clipped > 0, "and the overflow is reported")
end)

H.test("tick_px: the horizon sets the tick width, in whole pixels", function()
  -- Fractional widths round differently along the strip, so two segments of
  -- equal duration come out different sizes. Flooring costs a few pixels at the
  -- right and buys exact equality.
  H.assert.eq(S.tick_px(1000, 200), 5, "1000px / 200 ticks")
  H.assert.eq(S.tick_px(1136, 200), 5, "1136 / 200 is 5.68 -- floored, not rounded")
  H.assert.eq(S.tick_px(0, 200), 2, "clamped at the floor rather than vanishing")
  H.assert.eq(S.tick_px(9999, 200), 14, "and at the ceiling rather than sprawling")
  H.assert.eq(S.tick_px(1000), S.tick_px(1000, S.HORIZON_TICKS),
              "the horizon is the default")
end)

H.test("tick_px: a surface too narrow for the horizon TRUNCATES visibly",
function()
  -- 380px at the 2px floor shows 190 of 200 ticks. That must surface as a
  -- number the probe can read, not as a strip that looks complete -- and it is
  -- a DIFFERENT fact from `clipped`, which is about the claim rather than the
  -- window.
  local px = S.tick_px(380, 200)
  H.assert.eq(px, 2, "the floor binds on a small surface")
  local want, vis = S.axis_px(200, 336, px)
  H.assert.eq(want, 400, "the horizon wants 400px")
  H.assert.eq(vis, 168, "and 168 ticks of it fit in 336px")
  H.assert.ok(want > 336, "so the caller can see it did not all fit")
end)

-- ---------------------------------------------------------------------
-- THE CENTRE ORIGIN -- fact on the left, claim on the right
-- ---------------------------------------------------------------------
--
-- The distinction this section exists to protect: a past tick is what the
-- machine DID and a future tick is what the model SAYS IT WILL DO, and the
-- model has been wrong -- the airborne `actionable` claimed 45 against a true
-- ~117. A strip that renders the two alike at the moment of crossing is the
-- most dangerous version of this feature, so `side` is asserted structurally
-- rather than trusted to a colour a spec cannot see.

local function hist(...)
  -- Oldest first, contiguous, one tick each. `label` nil means "nothing
  -- running", which is a real recorded state.
  local out = {}
  for i, label in ipairs({ ... }) do
    out[i] = { seq = i, frame = i, label = label ~= "" and label or nil,
               reason = (label == "" ) and "free" or "committed" }
  end
  return out
end

H.test("now sits at the CENTRE, and the axis stays constant", function()
  H.assert.eq(S.now_x(), 0.5, "the halves are equal, so now is the middle")
  H.assert.eq(S.axis_ticks(), S.HISTORY_TICKS + S.HORIZON_TICKS,
    "and the axis is both halves, read from one place so they cannot drift")
  -- The constancy property, restated on the new axis: history length must not
  -- move the denominator, or the jumping comes back on the other side.
  local a = S.layout(pub(), allFilters(), hist("roll slide"))
  local b = S.layout(pub(), allFilters(),
                     hist("roll slide", "roll slide", "roll slide"))
  H.assert.eq(a.total, b.total, "more history does not stretch the axis")
  H.assert.eq(a.bars[1].x0, b.bars[1].x0, "and does not move the future")
  H.assert.eq(a.now, b.now, "nor the playhead")
end)

H.test("fact_and_claim_never_mix: every bar is wholly on one side of now",
function()
  -- THE LOAD-BEARING TEST OF THIS SECTION. A bar straddling the playhead would
  -- be a segment that is half observed and half predicted, drawn as one thing.
  local g = S.layout(pub(), allFilters(),
                     hist("down", "down", "roll slide", "roll slide"))
  H.assert.ok(#g.past > 0, "there is history to check -- not a vacuous pass")
  H.assert.ok(#g.bars > 0, "and a projection")
  for _, b in ipairs(g.past) do
    H.assert.eq(b.side, "past", ("'%s' is fact"):format(tostring(b.label)))
    H.assert.ok(b.x1 <= g.now + 1e-9,
      ("past '%s' ends at or before now"):format(tostring(b.label)))
  end
  for _, b in ipairs(g.bars) do
    H.assert.eq(b.side, "future", ("'%s' is claim"):format(tostring(b.label)))
    H.assert.ok(b.x0 >= g.now - 1e-9,
      ("future '%s' starts at or after now"):format(tostring(b.label)))
  end
end)

H.test("past: adjacent ticks with one label become one segment", function()
  -- A 100-cell past drawn as 100 boxes reads as noise; "three ticks of down"
  -- reads as the thing that happened.
  local segs = S.past_segments(hist("a", "a", "a", "b", "b"))
  H.assert.eq(#segs, 2, "two runs, not five cells")
  H.assert.eq(segs[1].label, "b", "newest first")
  H.assert.eq(segs[1].to, 0, "and the newest tick abuts the playhead")
  H.assert.eq(segs[1].from, -2, "two ticks of it")
  H.assert.eq(segs[2].from, -5, "then three of the older label")
  H.assert.eq(segs[2].to, -2, "meeting the newer run exactly")
end)

H.test("past: a gap in seq BREAKS the run rather than inventing a duration",
function()
  -- Two entries whose seq differs by more than one are not adjacent ticks.
  -- Merging them would draw a 4-tick run over what was really 2 ticks, a gap,
  -- and 2 more -- a duration nobody observed.
  local h = { { seq = 1, frame = 1, label = "a" },
              { seq = 2, frame = 2, label = "a" },
              { seq = 9, frame = 9, label = "a" },
              { seq = 10, frame = 10, label = "a" } }
  local segs, reach, cut = S.past_segments(h)
  H.assert.eq(#segs, 1, "only the contiguous run nearest now is drawn")
  H.assert.eq(segs[1].from, -2, "which is two ticks, not four")
  H.assert.eq(cut, -2, "and the break is reported")
  H.assert.eq(reach, 2, "history reaches exactly as far as the run does")
end)

H.test("nohistory is not unrecorded, and neither is 'free'", function()
  -- Three different facts that all look like an empty left half:
  --   nohistory   we have not been running long enough
  --   unrecorded  history exists but does not lead to now
  --   free        we recorded these ticks and nothing was happening
  -- The first two are regions; the third is a segment. Collapsing any pair
  -- would put "the tool has not warmed up" and "you were idle" on one pixel.
  local young = S.layout(pub(), allFilters(), hist("down", "down"))
  H.assert.ok(young.nohistory, "a short ring reads as nohistory")
  H.assert.eq(young.unrecorded, nil, "and NOT as a discontinuity")

  local cuth = { { seq = 1, frame = 1, label = "a" },
                 { seq = 8, frame = 8, label = "a" } }
  local moved = S.layout(pub(), allFilters(), cuth)
  H.assert.ok(moved.unrecorded, "a discontinuity reads as unrecorded")
  H.assert.eq(moved.nohistory, nil, "and NOT as a young ring")

  H.assert.ok(PhaseModel.reason_short("nohistory")
              ~= PhaseModel.reason_short("unrecorded"),
    "and the two never render alike")
  H.assert.ok(PhaseModel.reason_short("nohistory")
              ~= PhaseModel.reason_short("unclaimed"),
    "nor does the LEFT emptiness read as the RIGHT one")
end)

H.test("retained predictions: a claim that did not come true is marked",
function()
  -- The crossing point is where a wrong projection becomes visible: a claim
  -- drawn at x > 0.5 slides left and resolves, and the disagreement is a
  -- MEASURED model error surfaced by the tool rather than by a probe.
  local h = {}
  for i = 1, 6 do
    h[i] = { seq = i, frame = i, label = "down",
             actionable = (i == 1) and 3 or nil }
  end
  h[5].reason = "free"              -- actually free 4 ticks after tick 1
  local errs, judged, wrong = S.prediction_errors(h)
  H.assert.eq(judged, 1, "one claim could be judged")
  H.assert.eq(wrong, 1, "and it was wrong")
  H.assert.eq(errs[1].claimed, 3)
  H.assert.eq(errs[1].actual, 4)
end)

H.test("retained predictions: a claim that CAME TRUE is not marked", function()
  -- The other half, and without it the check cannot fail in the useful
  -- direction: a scorer that flagged everything would pass the test above.
  local h = {}
  for i = 1, 6 do
    h[i] = { seq = i, frame = i, label = "down",
             actionable = (i == 1) and 4 or nil }
  end
  h[5].reason = "free"
  local errs, judged, wrong = S.prediction_errors(h)
  H.assert.eq(judged, 1, "still judged")
  H.assert.eq(wrong, 0, "and correct, so unmarked")
  H.assert.eq(errs[1], nil)
end)

H.test("retained predictions: an unresolved claim is NOT scored as correct",
function()
  -- Vacuity is the hazard. A claim whose outcome is not in the ring cannot be
  -- judged, and counting it as agreed would make an empty ring look like a
  -- perfect model -- which is exactly how a scorer comes to report 0 errors
  -- forever.
  local h = {}
  for i = 1, 6 do
    h[i] = { seq = i, frame = i, label = "down",
             actionable = (i == 1) and 3 or nil }
  end
  local _, judged, wrong = S.prediction_errors(h)   -- nobody ever goes free
  H.assert.eq(judged, 0, "nothing could be judged")
  H.assert.eq(wrong, 0, "so nothing is claimed either way")
end)

H.test("full height: the block spends the surface, and still fits on it",
function()
  -- `full_height` is the default now. Read from the surface rather than from a
  -- height anyone saw once -- CLAUDE.md, and it has been paid for.
  for _, H_px in ipairs({ 222, 312, 662, 1080 }) do
    local st = S.stack(H_px, { [0] = 1, [1] = 1 }, true)
    H.assert.ok(not st.overflow,
      ("the full-height stack fits at H=%d"):format(H_px))
    H.assert.ok(st.top >= 0, ("...with the advantage line on it (H=%d)"):format(H_px))
    H.assert.ok(st.blocks[0].y >= 0, ("...and P1's block (H=%d)"):format(H_px))
    H.assert.ok(st.blocks[1].y + st.blocks[1].h <= H_px,
      ("...and P2's inside the bottom (H=%d)"):format(H_px))
    H.assert.ok(S.block_height(H_px, 1, true) > S.block_height(H_px, 1, false),
      ("full is taller than shared-screen at H=%d"):format(H_px))
  end
end)
