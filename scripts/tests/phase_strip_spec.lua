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

H.test("phase-strip: active gets its own colour, and multi-hit windows too",
  function()
    -- A photograph of Morrigan's 5HP held at its first active tick showed one
    -- flat amber band: every phase shared bar/ghost, so the only difference
    -- between "my hitbox is out RIGHT NOW" and "24 ticks of recovery" was
    -- opacity. For an attacker the active window IS the question.
    local hot = S.colours_for("active")
    local dflt = S.colours_for("recovery")
    H.assert.ok(hot ~= dflt, "active does not draw in the default colour")
    -- Matched on the STEM, or a multi-hit move's numbered windows fall through
    -- to the default and the numbering makes them LESS visible, not more.
    H.assert.eq(S.colours_for("active 3/7"), hot, "active 3/7 colours as active")
    H.assert.eq(S.colours_for("startup"), dflt, "startup does not")
    H.assert.eq(S.colours_for("then a gap"), dflt, "nor the unencoded gap")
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
