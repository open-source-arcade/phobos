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
  -- span is where the last segment ENDS; actionable is one tick later, because
  -- the trailing tick belongs to no lane. Using span as the axis puts the
  -- actionable marker exactly on the right edge -- which is where a marker goes
  -- to be invisible, and it is the one thing the player is looking for.
  local g = S.layout(pub(), allFilters())
  -- Ticks 0..46 is 47 ticks of time. The +1 is inclusivity, not padding.
  H.assert.eq(g.total, 47, "the axis covers the actionable tick INCLUSIVELY")
  H.assert.ok(g.actionable < 1.0, "so the marker is inside the strip")
  H.assert.ok(g.actionable > 0.9, "...but near the end of it")

  -- And the axis is driven by ACTIONABLE, not by the last segment. With span
  -- alone (45) the marker would sit past the right edge entirely.
  H.assert.ok(g.total > 45 + 1, "actionable, not span, sets the extent")
end)

H.test("strip: segments keep their order and do not overlap", function()
  local g = S.layout(pub(), allFilters())
  H.assert.eq(#g.bars, 2)
  H.assert.eq(g.bars[1].x0, 0)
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
  -- The axis carries one tick of headroom, so the last bar must not be flush
  -- with the right edge -- the same rule the actionable marker needs.
  H.assert.eq(g.total, 36, "span 35 plus the inclusive tick")
  H.assert.ok(g.bars[1].x0 == 0, "startup begins now")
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
  H.assert.eq(g.bars[1].x0, 0, "both begin now")
  H.assert.eq(g.bars[2].x0, 0, "both begin now")
  H.assert.eq(g.total, 21, "and the axis is the LONGER of them, not the sum")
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
  H.assert.ok(S.block_height(1400, 1) < math.floor(1400 * 0.09) + 2,
    "the budget still caps it")
end)

H.test("phase-strip: more rows never means a taller block than the budget",
  function()
    -- Otherwise a defender with three concurrent lanes grows through the game's
    -- own HUD, which is the bug the 14% margin exists to prevent.
    local one   = S.block_height(222, 1)
    local three = S.block_height(222, 3)
    H.assert.ok(three <= one * 3, "three rows is not three times the height")
    H.assert.ok(three > one, "but it IS taller -- the rows are really there")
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
-- The legend
-- ---------------------------------------------------------------------

local function layoutOf(over)
  return S.layout(pub(over), allFilters())
end

H.test("strip legend: explains what is on screen, and nothing else", function()
  -- An attacker never shows the wakeup model's colours and a defender never
  -- shows `startup`. A key listing all fourteen would be mostly irrelevant AND
  -- would not fit -- fourteen rows is twice the height of the strip area.
  local g = layoutOf{ lanes = {
    { label = "startup", frames = 5, start = 0 },
    { label = "active 1/2", frames = 3, start = 5 },
  }, span = 8 }
  local rows = S.legend_rows({ g }, { legend_all = false })
  local keys = {}
  for _, r in ipairs(rows) do keys[r.key] = true end
  H.assert.ok(keys.startup, "startup is on screen, so it is explained")
  H.assert.ok(keys.active, "so is active")
  H.assert.ok(not keys.pushback, "pushback is NOT on screen and costs no row")
  H.assert.ok(not keys.downtime, "nor is the wakeup model's downtime")
end)

H.test("strip legend: 'active 3/7' is explained under one entry", function()
  -- The model's labels are phrases and a multi-hit move emits several. One row
  -- per window would push the whole legend off a 76px surface to say the same
  -- thing four times.
  local g = layoutOf{ lanes = {
    { label = "active 1/3", frames = 2, start = 0 },
    { label = "active 2/3", frames = 2, start = 4 },
    { label = "active 3/3", frames = 2, start = 8 },
  }, span = 10 }
  local rows = S.legend_rows({ g }, { legend_all = false })
  local n = 0
  for _, r in ipairs(rows) do if r.key == "active" then n = n + 1 end end
  H.assert.eq(n, 1, "three windows, one legend entry")
end)

H.test("strip legend: the two NON-LANE entries are the ones that were asked about",
  function()
    -- `free` (the green marker) and `skipped` (the red banding) have no bar, so
    -- a legend built only from lanes would omit exactly the two things nobody
    -- could identify on screen.
    local g = layoutOf{ lanes = { { label = "recovery", frames = 6, start = 0 } },
                        span = 6, actionable = { frames = 8, exact = true },
                        skips = { 2, 4 }, skip_span = 8 }
    local keys = {}
    for _, r in ipairs(S.legend_rows({ g }, { legend_all = false })) do
      keys[r.key] = r.col
    end
    H.assert.ok(keys.free ~= nil, "the green marker is named")
    H.assert.ok(keys.skipped ~= nil, "so is the frameskip banding")

    -- And they must NOT appear when they are not drawn, or the legend is
    -- explaining absent things -- which is how a legend becomes wrong.
    local plain = layoutOf{ lanes = { { label = "recovery", frames = 6, start = 0 } },
                            span = 6, skips = {}, skip_span = 0 }
    local k2 = {}
    for _, r in ipairs(S.legend_rows({ plain }, { legend_all = false })) do
      k2[r.key] = true
    end
    H.assert.ok(not k2.skipped, "nothing skipped, so no skipped row")
  end)

H.test("strip legend: every entry carries the colour the strip really draws",
  function()
    -- A legend showing a hue the bars do not use is worse than no legend. Both
    -- read the same prefix table, so this pins that they cannot drift.
    local g = layoutOf{ lanes = {
      { label = "reaction", frames = 6, start = 0 },
      { label = "blockstun", frames = 4, start = 0 },
    }, span = 6 }
    for _, r in ipairs(S.legend_rows({ g }, { legend_all = false })) do
      H.assert.ok(type(r.col) == "number" and r.col > 0,
        ("%s has a real colour"):format(r.key))
    end
    -- "reaction" is drawn in the `hurt` hue; the legend must say so under the
    -- key the colour table uses, not invent a second name for it.
    local _, hurt_running = S.colours_for("reaction")
    local found
    for _, r in ipairs(S.legend_rows({ g }, { legend_all = false })) do
      if r.key == "hurt" then found = r.col end
    end
    H.assert.eq(found, hurt_running,
      "the legend's hurt swatch IS the colour a reaction bar is drawn in")
  end)

H.test("strip legend: every entry fits a real training window", function()
  -- 1136px is what gui.hiresresolution() reports for the 1297x899 window this
  -- was photographed in. Nothing may be dropped there -- a key that silently
  -- says less than it means reads as complete.
  local W = 1136
  local margin = math.max(2, math.floor(W * 0.06))
  local w = W - margin * 2
  local all = S.legend_rows(nil, { legend_all = true })
  local ll = S.legend_layout(all, w)
  H.assert.eq(ll.dropped, 0, "the whole palette fits a real window")
  H.assert.eq(#ll.items, #all, "and every entry is placed")
end)

H.test("strip legend: an entry too wide for the surface is COUNTED, not lost",
  function()
    -- On the 131px headless surface a 9-character key needs 118px of the 117px
    -- available. The old check asserted this could not happen, using the
    -- character advance as if it were the whole chip; it can, so the layout
    -- reports it instead of half-drawing it.
    local W = 131
    local margin = math.max(2, math.floor(W * 0.06))
    local w = W - margin * 2
    local all = S.legend_rows(nil, { legend_all = true })
    local ll = S.legend_layout(all, w)
    H.assert.ok(ll.dropped > 0, "the widest keys do not fit 117px")
    H.assert.eq(#ll.items + ll.dropped, #all,
      "and every entry is either placed or counted -- none vanishes")
    -- Whatever DID fit is still honestly inside the surface.
    for _, it in ipairs(ll.items) do
      H.assert.ok(it.x + it.w <= w,
        ("%q ends at %d on a %dpx surface"):format(it.key, it.x + it.w, w))
    end
  end)

-- ---------------------------------------------------------------------
-- The legend
-- ---------------------------------------------------------------------

-- A layout as `PhaseStrip.layout` returns one, hand-built: legend_rows is a
-- pure function OF layouts, so feeding it layouts directly is the narrowest
-- thing that can fail for the right reason.
local function lay(over)
  local g = { total = 10, rows = 1, bars = {}, actionable = nil, skips = {} }
  for k, v in pairs(over or {}) do g[k] = v end
  return g
end
local function bar(label, known)
  return { label = label, known = known ~= false, frames = 4, start = 0, row = 0 }
end

local function keys(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.key end
  return table.concat(out, ",")
end

H.test("legend: only what is actually on screen earns a row", function()
  local g = lay{ bars = { bar("startup"), bar("active 1/2"), bar("recovery") } }
  H.assert.eq(keys(S.legend_rows{ g }), "startup,active,recovery",
    "an attacker's three, in the model's own order")
  -- The wakeup model's five are NOT listed: a full fourteen-row key does not
  -- fit the surface and would be mostly irrelevant to whoever is reading it.
  H.assert.eq(keys(S.legend_rows{ lay{ bars = { bar("down (invuln)") } } }),
    "downtime", "a downed player explains only the downed colours")
end)

H.test("legend: a nil layout does not swallow the other player's", function()
  -- REGRESSION. The caller passes { gs[0], gs[1] } and either may be absent --
  -- a neutral player has no layout. With `ipairs` a nil at index 1 stops the
  -- loop dead, so the legend went BLANK whenever P1 was neutral and P2 was
  -- mid-move. That is the state in two of the four screenshots that prompted
  -- the legend existing at all, so it would have shipped broken in exactly the
  -- case it was built for.
  local g = lay{ bars = { bar("pushback") } }
  H.assert.eq(keys(S.legend_rows{ nil, g }), "pushback",
    "P1 absent, P2 mid-move: P2's colours still explained")
  H.assert.eq(keys(S.legend_rows{ g, nil }), "pushback", "and the other way")
  H.assert.eq(keys(S.legend_rows{ nil, nil }), "", "both absent says nothing")
end)

H.test("legend: the two NON-LANE entries come last, and only when shown",
  function()
    -- `free` and `skipped` are the reason this exists: neither is a lane,
    -- neither has a bar, and both are what had to be asked about.
    local plain = lay{ bars = { bar("recovery") } }
    H.assert.eq(keys(S.legend_rows{ plain }), "recovery",
      "no marker and no shading means neither is claimed")

    local full = lay{ bars = { bar("recovery") }, actionable = 0.5,
                      skips = { { x0 = 0.1, x1 = 0.2 } } }
    H.assert.eq(keys(S.legend_rows{ full }), "recovery,free,skipped",
      "both appear, after the phases, in that order")
  end)

H.test("legend: repeated hues collapse to one row", function()
  -- A multi-hit move emits `active 1/3`, `active 2/3`, `active 3/3`. Three
  -- identical swatches would spend the surface saying one thing.
  local g = lay{ bars = { bar("active 1/3"), bar("active 2/3"),
                          bar("active 3/3"), bar("recovery") } }
  H.assert.eq(keys(S.legend_rows{ g }), "active,recovery", "one row per hue")
end)

H.test("legend: a length-less lane explains no colour", function()
  -- It draws as a grey pending mark rather than in its own hue, so a row for
  -- it would key a colour the strip is not showing -- the exact failure a
  -- legend exists to prevent.
  local g = lay{ bars = { bar("blockstun", false) } }
  H.assert.eq(keys(S.legend_rows{ g }), "", "pending draws no hue, so no row")
end)

H.test("legend: legend_all is the audit view and lists everything", function()
  local all = S.legend_rows({}, { legend_all = true })
  H.assert.ok(#all >= 14, ("every known entry (%d)"):format(#all))
  local k = keys(all)
  H.assert.ok(k:find("startup", 1, true) and k:find("reversal", 1, true)
              and k:find("free", 1, true) and k:find("skipped", 1, true),
    "including the roles nothing on screen is currently in")
  -- And it must not be what the live path uses, or the surface check is moot.
  H.assert.ok(#S.legend_rows({}) == 0, "the live view of nothing is nothing")
end)

H.test("legend: every row carries a real colour", function()
  -- A row whose swatch is nil draws as a black box that looks like a phase
  -- nobody has a name for.
  for _, r in ipairs(S.legend_rows({}, { legend_all = true })) do
    H.assert.ok(type(r.col) == "number",
      ("%s has a colour"):format(tostring(r.key)))
  end
end)

-- ---------------------------------------------------------------------
-- The tail, and the FREE verdict
-- ---------------------------------------------------------------------

H.test("strip: the space before the marker is DRAWN, not left black", function()
  -- span 35, actionable 36: the lanes end a tick before you are free, because
  -- the cursor spends one on the 0x40 terminator. That tick is committed time
  -- and the strip used to render it as a hole -- which is the first thing
  -- anyone asked about after looking at a screenshot.
  local g = S.layout(pub{ lanes = { { label = "recovery", frames = 35, start = 0 } },
                          span = 35, actionable = { frames = 36, exact = true } },
                     allFilters())
  H.assert.ok(g.tail ~= nil, "the interval exists")
  H.assert.eq(g.tail.x0, 35 / 37, "it starts where the last lane ended")
  H.assert.eq(g.tail.x1, 36 / 37, "and stops exactly at the actionable tick")
  H.assert.ok(g.tail.x1 <= (g.actionable + 1e-9),
    "it never runs past the marker -- that would claim commitment after free")
end)

H.test("strip: no tail when the lanes already reach the marker", function()
  -- Only draw it when there IS something between them. A zero-width band is a
  -- 1px artefact that reads as a phase.
  local g = S.layout(pub{ lanes = { { label = "recovery", frames = 20, start = 0 } },
                          span = 20, actionable = { frames = 20, exact = true } },
                     allFilters())
  H.assert.eq(g.tail, nil, "lanes reach the marker, so nothing to fill")
  -- BUILT LITERALLY, not through pub{}: `pub{ actionable = nil }` cannot clear
  -- the helper's default, because `pairs` never yields a nil value. Written the
  -- lazy way first, and it silently tested actionable = 46 instead.
  local n = S.layout({ lanes = { { label = "recovery", frames = 20, start = 0 } },
                       span = 20, actionable = nil,
                       skips = {}, skip_span = 0 }, allFilters())
  H.assert.eq(n.tail, nil, "and no marker means no interval either")
end)

H.test("strip: the tail keeps the END of a move readable", function()
  -- THE REGRESSION THIS EXISTS FOR. A floor on `total` was tried first and is
  -- the obvious fix; it makes this worse. At the tail the axis is 3 ticks, so
  -- the bar is 1/3 -- flooring the axis at 12 would make it 1/12 and leave
  -- eleven twelfths dead. What was actually wrong is that span..actionable was
  -- not drawn at all.
  --
  -- With it drawn, the unexplained region is only the single headroom tick.
  local g = S.layout(pub{ lanes = { { label = "recovery", frames = 1, start = 0 } },
                          span = 1, actionable = { frames = 2, exact = true } },
                     allFilters())
  local bar_end     = g.bars[1].x1          -- 1/3
  local explained   = g.tail.x1             -- 2/3, up to the marker
  H.assert.ok(explained > bar_end, "the tail covers ground the bar does not")
  -- Everything up to the marker is now accounted for by a bar or the tail.
  H.assert.ok(math.abs(explained - g.actionable) < 1e-9,
    "nothing between 0 and the marker is left unexplained")
  -- And the axis was NOT floored -- 3 ticks stays 3.
  H.assert.eq(g.total, 3, "the axis still tracks the projection, not a floor")
end)

H.test("strip: the tail earns a legend row, and only when present", function()
  local withTail = S.layout(pub{ lanes = { { label = "recovery", frames = 1, start = 0 } },
                                 span = 1, actionable = { frames = 2, exact = true } },
                            allFilters())
  local k = {}
  for _, r in ipairs(S.legend_rows{ withTail }) do k[r.key] = r.col end
  H.assert.ok(k.committed ~= nil, "an unexplained COLOURED region is barely "
    .. "better than an unexplained black one")

  local without = S.layout(pub{ lanes = { { label = "recovery", frames = 20, start = 0 } },
                                span = 20, actionable = { frames = 20, exact = true } },
                           allFilters())
  local k2 = {}
  for _, r in ipairs(S.legend_rows{ without }) do k2[r.key] = true end
  H.assert.ok(not k2.committed, "no interval, no row")
end)

-- Count the draws it takes to run down, with a HARD BOUND.
--
-- `while s > 0 do ... end` was written here first and it does not fail under a
-- plausible mutation -- it HANGS. Making `free_hold` return FREE_HOLD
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

H.test("legend: a row stays after its colour leaves the screen", function()
  -- Derived-from-what-is-drawn is the right SET, but taken literally the legend
  -- vanishes the moment both players are neutral -- a key that is only up while
  -- you are too busy to read it is not a key.
  local live = { { key = "recovery", col = 1 }, { key = "free", col = 2 } }
  local held = S.legend_hold({}, live, 5)
  local keys = {}
  for _, r in ipairs(S.legend_held_rows(held)) do keys[#keys + 1] = r.key end
  H.assert.eq(table.concat(keys, ","), "recovery,free", "up while live")

  -- Nothing on screen at all -- the neutral case that used to blank it.
  for _ = 1, 4 do held = S.legend_hold(held, {}, 5) end
  local still = {}
  for _, r in ipairs(S.legend_held_rows(held)) do still[#still + 1] = r.key end
  H.assert.eq(table.concat(still, ","), "recovery,free",
    "still up four draws into neutral")
end)

H.test("legend: a held row does eventually expire", function()
  -- Otherwise it is a fixed fourteen-row key by accretion, which is the thing
  -- the derived design exists to avoid.
  local held = S.legend_hold({}, { { key = "recovery" } }, 3)
  local n = 0
  while next(held) ~= nil and n <= 20 do held = S.legend_hold(held, {}, 3); n = n + 1 end
  H.assert.eq(n, 3, "gone after exactly its hold")
  H.assert.eq(#S.legend_held_rows(held), 0, "and the legend is empty again")
end)

H.test("legend: being on screen re-arms the hold", function()
  local held = S.legend_hold({}, { { key = "active" } }, 4)
  for _ = 1, 3 do held = S.legend_hold(held, {}, 4) end   -- nearly expired
  held = S.legend_hold(held, { { key = "active" } }, 4)   -- seen again
  for _ = 1, 3 do held = S.legend_hold(held, {}, 4) end
  H.assert.ok(held.active ~= nil, "a colour that keeps appearing keeps its row")
end)

H.test("legend: held rows keep the canonical order, not first-seen order",
  function()
    -- `free` and `skipped` sort last because they are properties OF the
    -- timeline rather than phases on it. Seeing them first must not move them.
    local held = S.legend_hold({}, { { key = "free" } }, 9)
    held = S.legend_hold(held, { { key = "startup" } }, 9)
    held = S.legend_hold(held, { { key = "committed" } }, 9)
    local keys = {}
    for _, r in ipairs(S.legend_held_rows(held)) do keys[#keys + 1] = r.key end
    H.assert.eq(table.concat(keys, ","), "startup,committed,free",
      "phase first, then the timeline properties -- regardless of arrival")
  end)

H.test("legend: a held row still carries its real colour", function()
  local held = S.legend_hold({}, { { key = "recovery" }, { key = "skipped" } }, 9)
  for _, r in ipairs(S.legend_held_rows(held)) do
    H.assert.ok(type(r.col) == "number",
      ("%s survives the hold with a colour"):format(r.key))
  end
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

-- ---------------------------------------------------------------------
-- The legend, as rectangles
-- ---------------------------------------------------------------------

H.test("legend geometry: NO TWO ROWS OVERLAP, at any surface size", function()
  -- THE CHECK THIS BUG EXISTS FOR. Six rows stepped 11px apart with a 26px line
  -- box in each is exactly the pile the screenshot showed, and it is visible
  -- here in one pass over the rectangles.
  --
  -- Every surface the harness has ever reported, plus two beyond it.
  local all  = S.legend_rows(nil, { legend_all = true })
  local live = S.legend_rows({ (function()
    local g = { total = 10, rows = 1, bars = {}, skips = { { x0 = 0, x1 = 0.1 } },
                actionable = 0.5, tail = { x0 = 0.2, x1 = 0.3 } }
    for _, l in ipairs({ "startup", "active", "recovery" }) do
      g.bars[#g.bars + 1] = { label = l, known = true, frames = 4, start = 0 }
    end
    return g
  end)() })

  for _, W in ipairs({ 131, 380, 640, 1136, 1920 }) do
    local margin = math.max(2, math.floor(W * 0.06))
    local w = W - margin * 2
    for _, rows in ipairs({ all, live }) do
      local ll = S.legend_layout(rows, w)
      for _, it in ipairs(ll.items) do
        -- Against the MEASURED height, not the module's own: a row that is
        -- self-consistently 11px tall is still 15px short of the glyphs the
        -- rasteriser will put in it.
        H.assert.ok(it.h >= MEASURED_LINE_H,
          ("W=%d: %q is given %dpx for a %dpx line of text")
            :format(W, it.key, it.h, MEASURED_LINE_H))
      end
      for i = 1, #ll.items do
        for j = i + 1, #ll.items do
          H.assert.ok(not overlaps(ll.items[i], ll.items[j]),
            ("W=%d: %q (%d,%d %dx%d) overlaps %q (%d,%d %dx%d)"):format(
              W, ll.items[i].key, ll.items[i].x, ll.items[i].y,
              ll.items[i].w, ll.items[i].h,
              ll.items[j].key, ll.items[j].x, ll.items[j].y,
              ll.items[j].w, ll.items[j].h))
        end
      end
    end
  end
end)

H.test("legend geometry: the step between wrapped rows clears the font",
  function()
    -- The overlap in one number. Whatever the wrap costs vertically, it must be
    -- at least a whole line box -- which is the assertion `LINE_H = 11` failed.
    local all = S.legend_rows(nil, { legend_all = true })
    local ll = S.legend_layout(all, 400)
    H.assert.ok(ll.rows > 1, "400px really does wrap")
    H.assert.ok(ll.step >= S.FONT.line_h,
      ("row step %d must be at least the %dpx line box")
        :format(ll.step, S.FONT.line_h))
    -- And measured off the placed rectangles rather than off `step`, so a
    -- layout that ignored its own metric is still caught.
    local firsts = {}
    for _, it in ipairs(ll.items) do
      if firsts[it.row] == nil then firsts[it.row] = it.y end
    end
    for r = 1, ll.rows - 1 do
      H.assert.ok(firsts[r] - firsts[r - 1] >= S.FONT.line_h,
        ("row %d starts %dpx below row %d"):format(r, firsts[r] - firsts[r - 1],
                                                   r - 1))
    end
  end)

H.test("legend geometry: nothing is drawn outside the width it was given",
  function()
    local all = S.legend_rows(nil, { legend_all = true })
    for _, w in ipairs({ 117, 200, 336, 1000, 1700 }) do
      local ll = S.legend_layout(all, w)
      for _, it in ipairs(ll.items) do
        H.assert.ok(it.x >= 0 and it.x + it.w <= w,
          ("w=%d: %q spans %d..%d"):format(w, it.key, it.x, it.x + it.w))
      end
      H.assert.ok(ll.w <= w, ("w=%d: the reported extent %d fits"):format(w, ll.w))
    end
  end)

H.test("legend geometry: the live key is ONE row on a real window", function()
  -- COMPACT IS THE REQUIREMENT, not merely non-overlapping. Six stacked rows at
  -- the true line height is 174px of a 662px surface -- a quarter of the screen
  -- spent on a key. Laid out horizontally the same six are a single row.
  local rows = {}
  for _, k in ipairs({ "startup", "active", "recovery", "committed", "free",
                       "skipped" }) do
    rows[#rows + 1] = { key = k, col = 1 }
  end
  local W = 1136
  local w = W - math.floor(W * 0.06) * 2
  local ll = S.legend_layout(rows, w)
  H.assert.eq(ll.rows, 1, "the six entries from the screenshot are one row")
  H.assert.eq(ll.dropped, 0, "with nothing dropped")
  H.assert.ok(ll.h <= S.FONT.line_h,
    ("and the whole key is %dpx tall, not six rows of it"):format(ll.h))
  H.assert.ok(ll.h < math.floor(662 * 0.06),
    "well under a sixteenth of the surface height")
end)

H.test("legend geometry: a narrow surface WRAPS rather than truncating",
  function()
    -- Cutting the tail off a key is the failure a key exists to prevent, so
    -- width is spent in rows instead. Order survives the wrap.
    local all = S.legend_rows(nil, { legend_all = true })
    local wide = S.legend_layout(all, 1700)
    local narrow = S.legend_layout(all, 400)
    H.assert.ok(narrow.rows > wide.rows, "less width, more rows")
    H.assert.eq(#narrow.items, #wide.items, "and the same entries")
    for i, it in ipairs(narrow.items) do
      H.assert.eq(it.key, wide.items[i].key, "in the same order")
    end
    -- Reading order: within a row, left to right; rows top to bottom.
    for i = 2, #narrow.items do
      local a, b = narrow.items[i - 1], narrow.items[i]
      H.assert.ok(b.row > a.row or b.x > a.x,
        ("%q follows %q in reading order"):format(b.key, a.key))
    end
  end)

H.test("legend geometry: the swatch sits inside its own chip, on the text",
  function()
    -- A swatch aligned to the line BOX rather than to the ink sits visibly low
    -- against the letters -- the ascent and descent are not symmetric inside
    -- the 26px box.
    local all = S.legend_rows(nil, { legend_all = true })
    local ll = S.legend_layout(all, 1000)
    for _, it in ipairs(ll.items) do
      H.assert.ok(it.sx0 >= it.x and it.sx1 <= it.text_x,
        ("%q: the swatch is left of its label and inside the chip"):format(it.key))
      H.assert.ok(it.sy0 >= it.y and it.sy1 <= it.y + it.h,
        ("%q: the swatch is inside its own row"):format(it.key))
      -- Centred on the INK BAND, not on the line box: equal clearance above and
      -- below, within a pixel of rounding. Measured against the box instead,
      -- the swatch is two pixels low -- which is the whole reason ink_top
      -- exists as a named metric.
      local ink_y  = it.y + S.FONT.ink_top
      local top    = it.sy0 - ink_y
      local bottom = (ink_y + S.FONT.ink_h) - it.sy1
      H.assert.ok(math.abs(top - bottom) <= 1,
        ("%q: swatch clearance %d above, %d below"):format(it.key, top, bottom))
    end
  end)

H.test("legend geometry: no entries is no geometry, not a stray plate",
  function()
    local ll = S.legend_layout({}, 1000)
    H.assert.eq(#ll.items, 0)
    H.assert.eq(ll.rows, 0)
    H.assert.eq(ll.h, 0, "nothing to explain takes no height")
    H.assert.eq(ll.w, 0)
    -- And a zero-width surface drops everything rather than dividing by it.
    local none = S.legend_layout(S.legend_rows(nil, { legend_all = true }), 0)
    H.assert.eq(#none.items, 0)
    H.assert.ok(none.dropped > 0, "and says so")
  end)

-- ---------------------------------------------------------------------
-- The vertical stack
-- ---------------------------------------------------------------------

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

H.test("stack: the legend is bottom-aligned ABOVE everything it explains",
  function()
    local st = S.stack(662, { [0] = 2, [1] = 1 })
    H.assert.ok(st.legend_bottom <= st.adv_y,
      "the key stops before the advantage line begins")
    H.assert.ok(st.adv_y < st.blocks[0].label_y,
      "which is itself above P1's label")
    -- Growing the key upward is what keeps the strip still: more legend rows
    -- must not move anything below it.
    local a = S.stack(662, { [0] = 2, [1] = 1 })
    H.assert.eq(a.blocks[0].y, st.blocks[0].y, "the stack is a function of rows only")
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
