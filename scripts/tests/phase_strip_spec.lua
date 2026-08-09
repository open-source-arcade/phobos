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


H.test("strip: segments keep their order and do not overlap", function()
  local g = S.layout(pub(), allFilters())
  H.assert.eq(#g.bars, 2)
  H.assert.eq(g.bars[1].from, 0, "the running phase begins at NOW, which is 0")
  H.assert.ok(g.bars[1].to <= g.bars[2].from,
    "the recovery starts where the slide ends")
end)

H.test("strip: a segment that has not started is marked as a prediction", function()
  local g = S.layout(pub(), allFilters())
  -- `future` as a FLAG is gone: on a tape the question answers itself from
  -- position, which cannot be got wrong. A bar at offset 0 is running; a bar
  -- at a positive offset has not started.
  H.assert.eq(g.bars[1].from, 0, "the running one starts at now")
  H.assert.ok(g.bars[2].from > 0, "the one ahead has not started")
  H.assert.eq(g.bars[1].side, "future", "both are still CLAIMS, not history")
  H.assert.eq(g.bars[2].side, "future")
end)

H.test("strip: a lane with no length is a MARK, never a bar of invented width", function()
  -- "Length not knowable" must not become a bar, because a bar has a width and
  -- a width is a claim. known=false is how draw_one knows to put a tick there.
  local g = S.layout(pub{ lanes = {
    { label = "roll slide", start = 4, pending = true },   -- no frames
  } }, allFilters())
  H.assert.eq(#g.bars, 1)
  H.assert.eq(g.bars[1].known, false)
  H.assert.eq(g.bars[1].from, g.bars[1].to, "it has no width at all")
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
  H.assert.eq(g2.skips[1].to - g2.skips[1].from, 1, "and each covers one tick")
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
  H.assert.eq(g.reach, 35, "the claim reaches 35 ticks ahead")
  H.assert.ok(g.bars[1].from == 0, "startup begins at NOW, the centre")
  H.assert.ok(g.bars[2].from > g.bars[1].from,
    "the active window opens AFTER the startup, not from the left edge -- "
    .. "drawing a chain from a common origin is the bug `start` exists to fix")
  H.assert.ok(g.bars[3].from > g.bars[2].from, "and recovery after that")
  H.assert.ok(g.bars[2].from > 0,
    "a window that has not opened sits ahead of now -- which IS the prediction")
  H.assert.eq(g.bars[1].from, 0, "the one that has, sits on now")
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
  H.assert.eq(gap.from, gap.to, "so it is a MARK, never a bar of invented width")
  H.assert.ok(gap.from > 0, "placed after the known lanes, not at now")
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
  H.assert.eq(g.bars[1].from, 0, "both begin now")
  H.assert.eq(g.bars[2].from, 0, "both begin now")
  -- The EXTENT rule still holds; it just lives on `reach` now that the axis is
  -- a constant. 20 and 9 concurrent is a reach of 20, never 29.
  H.assert.eq(g.reach, 20, "the reach is the LONGER of them, not the sum")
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
  -- WAS `eq(colours_for("roll slide"), colours_for("roll slide"))`, which is
  -- the same call on both sides of an equals and could not fail under any
  -- implementation. `[MEASURED 2026-08-08]` It is also not even a table
  -- identity comparison -- `colours_for` returns a NUMBER -- so nothing about
  -- it was load-bearing.
  --
  -- Worse, it could not fail at the thing its own message claims. "A two-word
  -- label resolves" means `key_for` finds a stem rather than falling through to
  -- `fallback`; if "roll slide" resolved to the fallback GREY, that line still
  -- passed. Nothing else in this file pinned it. Assert the claim.
  H.assert.ok(S.key_for("roll slide") ~= "fallback",
    "a two-word label resolves to a real key, not the grey wash")
  -- AND IT IS THE TWO-WORD STEM THAT MATCHES, not the first word. `roll slide`
  -- has its own LABEL_COL row and `roll` matches a different one, so comparing
  -- those two is a real disagreement rather than a stem check -- which is what
  -- the replacement for the tautology above got wrong on its first draft, and
  -- the spec said so. A suffixed form is the honest test of a two-word stem.
  H.assert.eq(S.colours_for("roll slide 3/7"), S.colours_for("roll slide"),
    "a suffix after a two-word stem still colours as that stem")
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
  local small = S.row_height(222)
  local big   = S.row_height(662)
  H.assert.ok(big > small,
    ("a bar is taller on a bigger surface (%d at 222, %d at 662)")
      :format(small, big))
  H.assert.ok(big >= 12, ("...and readable at a glance (%d)"):format(big))
  -- BOUNDED, so it stays a bar. The opposite failure has now been shipped once:
  -- read as "expand to fill", the blocks grew to consume the surface and
  -- covered the fighters. A lane is a bar, not a wall.
  H.assert.ok(S.row_height(4000) <= 16, "a huge surface does not give a huge bar")
  local st = S.stack(1400, { [0] = 1, [1] = 1 })
  H.assert.ok(not st.overflow, "the stack fits at 1400")
  H.assert.ok(st.top >= 0, "with the advantage line on the surface")
  H.assert.ok(st.blocks[0].y > 1400 * 0.4,
    "and the whole strip sits low, leaving the play area visible")
end)

H.test("reserve_does_not_depend_on_lane_count", function()
  -- THE PROPERTY THE USER ASKED FOR, asserted as a property rather than as a
  -- height constant: "i meant to accommodate for multiple lanes so the ui
  -- didnt shift".
  --
  -- The container reserves room for MAX_ROWS whatever is actually drawn, so a
  -- second or third lane appearing changes nothing about where anything sits.
  -- This is the fixed axis rotated 90 degrees -- and it fails the moment any
  -- height starts dividing by, or multiplying by, the row count again.
  for _, H_px in ipairs({ 222, 312, 662, 1080 }) do
    local one   = S.stack(H_px, { [0] = 1, [1] = 1 })
    local three = S.stack(H_px, { [0] = 3, [1] = 3 })
    local mixed = S.stack(H_px, { [0] = 1, [1] = 3 })
    for _, other in ipairs({ three, mixed }) do
      H.assert.eq(other.adv_y, one.adv_y,
        ("the advantage line does not move (H=%d)"):format(H_px))
      for p = 0, 1 do
        H.assert.eq(other.blocks[p].y, one.blocks[p].y,
          ("P%d's block does not move (H=%d)"):format(p + 1, H_px))
        H.assert.eq(other.blocks[p].label_y, one.blocks[p].label_y,
          ("P%d's label does not move (H=%d)"):format(p + 1, H_px))
        H.assert.eq(other.blocks[p].h, one.blocks[p].h,
          ("P%d's reserve is the same height (H=%d)"):format(p + 1, H_px))
      end
    end
    H.assert.eq(S.block_height(H_px),
                S.MAX_ROWS * (S.row_height(H_px) + 1),
                ("the reserve holds MAX_ROWS bars (H=%d)"):format(H_px))
  end
end)

H.test("reserve: a packing wider than the reserve CLAMPS and says so",
function()
  -- MAX_ROWS is the measured maximum (3: down|slide|recovery, and
  -- reaction|pushback|blockstun). More than that must not draw outside the
  -- container -- that would put a bar through a label -- and must not grow it,
  -- because a container that grows is the shift this removes. So it folds onto
  -- the last row and reports how many did.
  local lanes = {}
  for i = 1, 6 do
    lanes[i] = { label = "pushback", frames = 10, start = 0 }   -- all concurrent
  end
  local g = S.layout({ lanes = lanes, span = 10,
                       actionable = { frames = 10, exact = true },
                       skips = {}, skip_span = 0, dropped = 0 }, allFilters())
  H.assert.eq(g.rows_wanted, 6, "the packing wanted six rows")
  H.assert.eq(g.rows, S.MAX_ROWS, "but only the reserve is drawn into")
  H.assert.eq(g.rows_dropped, 6 - S.MAX_ROWS, "and the overflow is counted")
  for _, b in ipairs(g.bars) do
    H.assert.ok(b.row <= S.MAX_ROWS - 1,
      ("no bar sits outside the reserve (row %d)"):format(b.row))
  end
end)

H.test("reserve: the ordinary cases fit inside it without clamping", function()
  -- Non-vacuity for the clamp above: if everything clamped, the test would pass
  -- while the reserve was too small for real play. Both shapes that reach three
  -- rows are real, measured, and must fit exactly.
  local downed = S.layout({
    lanes = { { label = "down", frames = 6, start = 0 },
              { label = "roll slide", frames = 24, start = 0 },
              { label = "roll recovery", frames = 21, start = 0 } },
    span = 24, actionable = { frames = 53, exact = true },
    skips = {}, skip_span = 0, dropped = 0 }, allFilters())
  H.assert.eq(downed.rows, 3, "the downed shape needs three")
  H.assert.eq(downed.rows_dropped, 0, "and gets them")

  local defender = S.layout({
    lanes = { { label = "reaction", frames = 12, start = 0 },
              { label = "pushback", frames = 20, start = 0 },
              { label = "blockstun", frames = 9, start = 0 } },
    span = 20, actionable = { frames = 20, exact = true },
    skips = {}, skip_span = 0, dropped = 0 }, allFilters())
  H.assert.eq(defender.rows, 3, "so does the defender shape")
  H.assert.eq(defender.rows_dropped, 0, "and gets them too")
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
  H.assert.eq(keys[n - 10], "committed")
  H.assert.eq(keys[n - 9], "free")
  H.assert.eq(keys[n - 8], "skipped")
  -- The four EVENT keys. Events are the other thing the tape carries, and an
  -- unexplained bright mark is worse than an unexplained bar.
  H.assert.eq(keys[n - 7], "hit")
  H.assert.eq(keys[n - 6], "blocked")
  H.assert.eq(keys[n - 5], "knockdown")
  H.assert.eq(keys[n - 4], "attack")
  -- The two BODY RIBBON keys close the list, and their position is a decision
  -- rather than an accident. They are annotations drawn in the tape's padding
  -- (scripts/ui/margin-layout.lua, body_row_y) rather than cells on it -- the
  -- same kind of thing as Margin.SCRUB_KEY_CHIPS, which are appended after
  -- these and are therefore their neighbours on the band.
  --
  -- IT IS ALSO THE SACRIFICE ORDER. DrawBand's `+N` overflow drops from the
  -- END, so a band too short to show everything gives up the scrub key first,
  -- then these, and only then a phase or event name. Moving them earlier would
  -- silently demote a lane key, which is why this is asserted positionally.
  --
  -- FOUR BODY KEYS SINCE 2026-08-09, not two: the airborne pair joined when
  -- fbneo-rr's wire enum grew past `MARGIN_BODY_GUARD` and the shell could
  -- finally paint codes 3 and 4. Within the four the order is ALSO a sacrifice
  -- order, and `jumped` is deliberately last: a bar under a player who is
  -- visibly off the ground reads as a jump without a key, whereas "you did not
  -- choose to be up there" is the one thing on this ribbon the picture does not
  -- say. Swapping these two would give up exactly the chip worth keeping, and
  -- that is why the pair is asserted in order rather than as a set.
  H.assert.eq(keys[n - 3], "guard")
  H.assert.eq(keys[n - 2], "crouch")
  H.assert.eq(keys[n - 1], "launched")
  H.assert.eq(keys[n], "jumped")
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

H.test("tape: a cell's position depends only on its distance from now",
  function()
    -- THE BUG THIS REPLACED. The axis used to be normalised 0..1 and scaled to
    -- the width, so a tick's PIXEL width was a function of `total`: the same
    -- 3-tick active window was fat at the end of a move and thin at the start,
    -- and the strip visibly breathed as the projection ran down.
    --
    -- On a tape it cannot happen by construction -- there is no denominator.
    -- A lane at offset N is at offset N whatever else is published, so the
    -- SAME lane in two completely different publications lands identically.
    local long = S.layout({
      lanes = { { label = "roll slide", frames = 4, start = 6 } },
      span = 60, actionable = { frames = 61, exact = true },
      skips = {}, skip_span = 0, dropped = 0 }, allFilters())
    local short = S.layout({
      lanes = { { label = "roll slide", frames = 4, start = 6 } },
      span = 10, actionable = { frames = 11, exact = true },
      skips = {}, skip_span = 0, dropped = 0 }, allFilters())
    H.assert.eq(long.bars[1].from, short.bars[1].from, "same start")
    H.assert.eq(long.bars[1].to, short.bars[1].to, "same end")
    H.assert.eq(long.bars[1].to - long.bars[1].from, 4, "and it is four ticks")

    -- And the pixel rule is whole-numbered, which is what stops the cells
    -- shimmering as they slide.
    H.assert.eq(S.PX_PER_TICK, math.floor(S.PX_PER_TICK), "whole pixels")
    local n, half = S.visible_ticks(1000)
    H.assert.eq(n, 200, "1000px at 5px/tick shows 200 ticks")
    H.assert.eq(half, 100, "100 each side of now")
  end)

-- ---------------------------------------------------------------------
-- visible_ticks AT EVERY WIDTH, INCLUDING THE ONES THAT CLAMP
--
-- The case above pinned exactly one width, 1000px, which is the only width at
-- which NEITHER of the function's two guards runs. Both clamps were therefore
-- unasserted, including on the 380px offscreen fixture this spec file's own
-- notes keep citing -- so a regression that deleted either of them left the
-- suite green.
--
-- What the clamps are actually protecting is not a crash. `vis` and `half` are
-- published on `PhaseStrip.last` as `ticks_visible` / `ticks_each_side`, and
-- `beyond = max(0, reach - half)`. A zero would tell every probe that reads
-- them the tape shows nothing and that the whole claim is off-screen -- a
-- confident wrong readout rather than an error, which is the shape that gets
-- believed.
-- ---------------------------------------------------------------------

H.test("visible_ticks: at least one tick at ANY width, and the sweep is not all clamp",
function()
  -- Below 5px there is no whole tick to show, and the honest answer is still 1
  -- rather than 0: the playhead's own cell always exists.
  local clamped = { [0] = true, [1] = true, [2] = true, [4] = true }
  local n_clamped = 0
  for _, w in ipairs({ 0, 1, 2, 4 }) do
    local n, half = S.visible_ticks(w)
    H.assert.eq(n, 1, ("%dpx still shows one cell, never zero"):format(w))
    H.assert.eq(half, 0, "with nothing either side of it")
    if clamped[w] then n_clamped = n_clamped + 1 end
  end
  H.assert.eq(n_clamped, 4, "four widths really did hit the clamp")

  -- A MISSING WIDTH IS A ZERO WIDTH, not an arithmetic error on nil.
  local nn, nh = S.visible_ticks(nil)
  H.assert.eq(nn, 1, "nil width clamps like 0 rather than throwing")
  H.assert.eq(nh, 0)

  -- ...AND THE OTHER SIDE OF THE CLAMP, which is what stops the case above
  -- passing against a function that returns 1 for everything.
  for _, case in ipairs({ { 5, 1, 0 }, { 9, 1, 0 }, { 10, 2, 1 },
                          { 380, 76, 38 }, { 1000, 200, 100 },
                          { 1136, 227, 113 } }) do
    local n, half = S.visible_ticks(case[1])
    H.assert.eq(n, case[2], ("%dpx shows %d ticks"):format(case[1], case[2]))
    H.assert.eq(half, case[3],
      ("...%d each side -- floor, so an odd count keeps the playhead centred")
      :format(case[3]))
  end
end)

H.test("visible_ticks: the two surfaces the module's own notes quote",
function()
  -- The header says "on the 1136px training window the strip gets ~1000px after
  -- margins, so 5px per tick shows 200 ticks -- 100 of history and 100 of
  -- claim. On the 380px offscreen fixture it shows ~67." Those are the numbers
  -- a reader trusts and nothing checked them, and neither is `visible_ticks(W)`
  -- -- both are `visible_ticks(W - 2*margin)`, which is a different figure (76,
  -- not 67, at 380). Same margin rule as PhaseStrip.draw: floor(W*0.06), min 2.
  local function drawable(W)
    local m = math.floor(W * 0.06)
    if m < 2 then m = 2 end
    return W - m * 2
  end
  H.assert.eq(drawable(1136), 1000, "the training window's drawable width")
  local n, half = S.visible_ticks(drawable(1136))
  H.assert.eq(n, 200, "which is the 200 ticks the notes claim")
  H.assert.eq(half, 100, "100 of history and 100 of claim")

  H.assert.eq(drawable(380), 336, "the offscreen fixture's drawable width")
  local n2, half2 = S.visible_ticks(drawable(380))
  H.assert.eq(n2, 67, "and the ~67 the notes claim, exactly")
  H.assert.eq(half2, 33)
  H.assert.ok(n2 < n, "the small surface really does show less tape")
end)

H.test("visible_ticks: PX_PER_TICK below 1 is clamped, or the answer is infinite",
function()
  -- THE SECOND CLAMP, unreachable from any width -- only from the constant. It
  -- looks like belt-and-braces and is not: at px 0, `math.floor(1000/0)` is
  -- `inf` and `math.floor(0/0)` is nan, and nan compares FALSE against every
  -- bound, so the `n < 1` guard does not catch it either. The tape would
  -- publish `ticks_visible = inf` and `beyond = nan` and draw without error.
  --
  -- RESTORED BEFORE ASSERTING. The assert helpers raise, so a constant left at
  -- 0 here would reach every spec that runs after this file.
  local saved = S.PX_PER_TICK
  S.PX_PER_TICK = 0
  local wide_n, wide_half = S.visible_ticks(1000)
  local zero_n, zero_half = S.visible_ticks(0)
  S.PX_PER_TICK = saved

  H.assert.eq(S.PX_PER_TICK, saved, "the constant is back before anything raises")
  H.assert.eq(wide_n, 1000, "px<1 is treated as 1px per tick, not as a division by zero")
  H.assert.eq(wide_half, 500)
  H.assert.eq(zero_n, 1, "and the width clamp still applies on top of it")
  H.assert.eq(zero_half, 0)
end)

-- ---------------------------------------------------------------------
-- THE TWO MODULE DEFAULTS
--
-- Neither was pinned, and one of them is load-bearing for a PROBE'S OWN
-- CONCLUSION rather than for the drawing: scripts/probes/engine/
-- playground_scrolling_tape.lua:33 tells its reader "THE TAPE IS IN THE BOTTOM
-- MARGIN BAND, not over the game: `draw_on_game` is false". Flip the default
-- and that probe passes identically while what it photographs has moved back
-- over the fighters -- the evidence inverts and nothing says so.
-- ---------------------------------------------------------------------

H.test("defaults: the tape does not draw over the game, and the legend is on",
function()
  H.assert.eq(S.draw_on_game, false,
    "false EXACTLY -- nil is falsy too, and would mean the flag was renamed "
    .. "out from under the draw site and the probe that cites it")
  H.assert.eq(S.legend_on, true,
    "the legend publishes by default; `margin_legend = off` is the user-facing "
    .. "switch, and this is the module-level kill switch behind it")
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
    H.assert.ok(b.to <= 0,
      ("past '%s' ends at or before now"):format(tostring(b.label)))
  end
  for _, b in ipairs(g.bars) do
    H.assert.eq(b.side, "future", ("'%s' is claim"):format(tostring(b.label)))
    H.assert.ok(b.from >= 0,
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

H.test("the reserve never obscures the play area", function()
  -- THE CONSTRAINT THAT WAS VIOLATED, and it is why this section was rewritten:
  -- read as "expand to fill", two blocks grew to cover the fighters. Whatever
  -- the reserve comes to, the game stays visible -- so the whole stack, three
  -- text lines included, is asserted to sit in the lower part of the surface.
  for _, H_px in ipairs({ 222, 312, 662, 1080 }) do
    local st = S.stack(H_px, { [0] = S.MAX_ROWS, [1] = S.MAX_ROWS })
    H.assert.ok(not st.overflow, ("the stack fits at H=%d"):format(H_px))
    H.assert.ok(st.top >= 0, ("...on the surface (H=%d)"):format(H_px))
    H.assert.ok(st.blocks[1].y + st.blocks[1].h <= H_px,
      ("...and inside the bottom (H=%d)"):format(H_px))
    -- Worst case -- both players at the full reserve -- and the BARS still
    -- begin below the middle. Asserted on the blocks rather than on `top`
    -- because the three text lines are a fixed 26px each and so eat a large
    -- fraction of the 222px offscreen fixture while costing nothing on a real
    -- 662px window. The bars are what covered the fighters.
    H.assert.ok(st.blocks[0].y >= H_px * 0.5,
      ("the bars start below halfway at H=%d (y %d)"):format(H_px, st.blocks[0].y))
  end
end)

-- ---------------------------------------------------------------------
-- THE TAPE SCROLLS -- and it must not jitter
-- ---------------------------------------------------------------------

local PhaseFeed = require("scripts.state.phase-feed")

local function fresh_feed()
  -- THE MODULE'S OWN RESET, not a hand-rolled replacement.
  --
  -- This used to build its own 8-slot rings and assign them over
  -- `PhaseFeed.history` / `.events`. Two things were wrong with that and only
  -- one was visible here: the copies drifted from `new_ring` (no `hi`, no
  -- `last_cframe`, both of which `record` writes), and because the rings are
  -- module-level singletons the small ones LEAKED into every spec file that ran
  -- afterwards. `scrub_spec` was recording 32 ticks into 8 slots and failing two
  -- cases in the suite while passing alone -- the documented standalone-green /
  -- suite-red hazard, arriving through a fixture rather than through a stub.
  PhaseFeed.reset()
end

local function tick_of(label, over)
  local m = { lanes = label and { { label = label, start = 0, frames = 4 } } or {},
              reason = { code = over and over.reason or "committed" },
              actionable = nil }
  return m
end

H.test("tape_scrolls_by_exactly_one: an event moves one cell per tick",
function()
  -- THE PROPERTY THE WHOLE DESIGN RESTS ON. Position is computed from the
  -- event's distance to now, never by incrementing a stored offset -- so the
  -- tape cannot drift, and drawing twice inside one tick draws the identical
  -- picture rather than advancing twice.
  --
  -- That is also why this is spec-able at all: if a scroll offset were held
  -- anywhere, this test would need a clock.
  fresh_feed()
  PhaseFeed.record(0, 1, tick_of("down"))
  PhaseFeed.detect_events(0, PhaseFeed.history[0].seq,
                          { attacking = 0, st2 = 0, substate = 0 })
  PhaseFeed.detect_events(0, PhaseFeed.history[0].seq,
                          { attacking = 1, st2 = 0, substate = 0 })  -- edge
  local first = PhaseFeed.recent_events(0)
  H.assert.eq(#first, 1, "one event was detected")
  H.assert.eq(first[1].kind, "attack")
  H.assert.eq(first[1].at, 0, "it happened on the newest recorded tick")

  -- One tick passes. Nothing else changes.
  PhaseFeed.record(0, 2, tick_of("down"))
  local later = PhaseFeed.recent_events(0)
  H.assert.eq(later[1].at, -1, "the same event is now one cell into the past")

  PhaseFeed.record(0, 3, tick_of("down"))
  H.assert.eq(PhaseFeed.recent_events(0)[1].at, -2, "and two, a tick later")
end)

H.test("tape: reading it twice without a tick gives the identical picture",
function()
  -- A stored scroll offset would advance here. Nothing does, because there is
  -- no offset to advance -- this is the anti-jitter property stated as a
  -- purity property, which is the only form of it a spec can see.
  fresh_feed()
  PhaseFeed.record(0, 1, tick_of("down"))
  PhaseFeed.detect_events(0, 1, { attacking = 0, st2 = 0, substate = 0 })
  PhaseFeed.detect_events(0, 1, { attacking = 0, st2 = 2, substate = 0 })
  local a = PhaseFeed.recent_events(0)[1]
  local b = PhaseFeed.recent_events(0)[1]
  H.assert.eq(a.at, b.at, "same offset")
  H.assert.eq(a.kind, b.kind, "same event")
end)

H.test("events: hit and block are the same edge, told apart by the sentinel",
function()
  -- GET_HIT_TYPE (+0x054) == 0xFF is the block sentinel -- this thread's own
  -- [ROM] finding, and the ONLY firm discriminator in the struct. If these two
  -- ever emit the same kind, the tape is telling a player they got hit when
  -- they blocked.
  fresh_feed()
  PhaseFeed.record(0, 1, tick_of(nil))
  PhaseFeed.detect_events(0, 1, { attacking = 0, st2 = 0, substate = 0 })
  PhaseFeed.detect_events(0, 1, { attacking = 0, st2 = 2, substate = 0,
                                  hit_type = 0xFF })
  H.assert.eq(PhaseFeed.recent_events(0)[1].kind, "blocked")

  fresh_feed()
  PhaseFeed.record(1, 1, tick_of(nil))
  PhaseFeed.detect_events(1, 1, { attacking = 0, st2 = 0, substate = 0 })
  PhaseFeed.detect_events(1, 1, { attacking = 0, st2 = 2, substate = 0,
                                  hit_type = 3 })
  H.assert.eq(PhaseFeed.recent_events(1)[1].kind, "hit")
end)

H.test("events: an edge fires ONCE, not on every tick it stays true", function()
  -- Otherwise a 40-tick knockdown paints 40 knockdown marks and the tape is a
  -- solid band -- which is the difference between an event and a span, lost.
  fresh_feed()
  PhaseFeed.record(0, 1, tick_of(nil))
  PhaseFeed.detect_events(0, 1, { attacking = 0, st2 = 0, substate = 0 })
  for i = 1, 5 do
    PhaseFeed.detect_events(0, 1, { attacking = 0, st2 = 0, substate = 4 })
  end
  local evs = PhaseFeed.recent_events(0)
  H.assert.eq(#evs, 1, "one knockdown, not five")
  H.assert.eq(evs[1].kind, "knockdown")
end)

H.test("events: the first sample cannot manufacture edges", function()
  -- With no previous tick to compare against, everything looks like a rising
  -- edge -- so a fresh ring would emit a burst of phantom events on the first
  -- tick after every savestate load.
  fresh_feed()
  PhaseFeed.record(0, 1, tick_of(nil))
  PhaseFeed.detect_events(0, 1, { attacking = 1, st2 = 2, substate = 4,
                                  hit_type = 3 })
  H.assert.eq(#PhaseFeed.recent_events(0), 0, "the first sample emits nothing")
end)

H.test("events: they land on the tape, on the correct side of now", function()
  fresh_feed()
  local g = S.layout(pub(), allFilters(), {},
                     { { kind = "hit", at = -12 },
                       { kind = "knockdown", at = -3 } })
  H.assert.eq(#g.events, 2, "both events are carried")
  for _, e in ipairs(g.events) do
    H.assert.eq(e.side, "past", "an event that happened is fact")
    H.assert.ok(e.at <= 0, "and sits at or left of now")
  end
end)

H.test("blank_tape: nothing to say draws nothing at all", function()
  -- "The timeline should be blank if there are no events." A layout is only
  -- produced when there is something on the tape -- no spans, no history, no
  -- events means nil, and `draw` renders nothing.
  H.assert.eq(S.layout({ lanes = {} }, allFilters(), {}, {}), nil)
  H.assert.eq(S.layout(nil, allFilters(), {}, {}), nil)
  -- An event ALONE is enough: something happened, so the tape exists.
  local g = S.layout({ lanes = {}, span = 0, skips = {}, skip_span = 0 },
                     allFilters(), {}, { { kind = "hit", at = -4 } })
  H.assert.ok(g ~= nil, "an event alone puts the tape on screen")
  H.assert.eq(#g.bars, 0, "with no spans")
end)

-- ---------------------------------------------------------------------
-- FILTERING REACHES THE WHOLE TAPE
-- ---------------------------------------------------------------------

H.test("key_for is TOTAL over phase labels AND event kinds", function()
  -- Two vocabularies meet on this function. Phase labels are phrases and
  -- resolve by prefix; event kinds are already legend keys and resolve to
  -- themselves. Without the second half `Margin.hide_filter` sent "hit" through
  -- the prefix table, got `fallback`, and the checkbox for hits hid nothing.
  H.assert.eq(S.key_for("active 3/7"), "active", "a phrase resolves by prefix")
  H.assert.eq(S.key_for("roll slide"), "slide")
  H.assert.eq(S.key_for("hit"), "hit", "an event kind is its own key")
  H.assert.eq(S.key_for("blocked"), "blocked")
  H.assert.eq(S.key_for("knockdown"), "knockdown")
  -- THE COLLISION THAT MAKES ORDER MATTER: `blocked` (event) and `blockstun`
  -- (phase) are one character apart at position six, so a prefix pass that ran
  -- second would capture the phase with the event's key.
  H.assert.eq(S.key_for("blockstun"), "blockstun", "the phase keeps its own key")
  H.assert.eq(S.key_for("nonsense"), "fallback")
  H.assert.eq(S.key_for(nil), "fallback", "and a non-string does not throw")
end)

H.test("key_for resolves EVERY legend key to itself", function()
  -- THE CHECK THAT WOULD HAVE CAUGHT IT. `key_for`'s self-test is
  -- `COL[label] ~= nil` -- "already a legend key? then it is its own answer" --
  -- and three of the twenty keys spelled their colour differently in the
  -- palette: `committed` was `COL.tail`, `free` was `COL.act`, `skipped` was
  -- `COL.skip`. So the function answered `fallback` for the three keys the
  -- legend itself advertises, and the Input Viewer's checkboxes for them hid
  -- nothing -- the same defect the events half of `key_for` was added to fix,
  -- left half-done.
  --
  -- Swept from `legend_entries()` rather than a list typed here, so a key added
  -- to the legend without a palette entry fails this the day it is added.
  local n = 0
  for _, e in ipairs(S.legend_entries()) do
    H.assert.eq(S.key_for(e.key), e.key,
                ("legend key %q does not resolve to itself"):format(e.key))
    H.assert.ok(e.col ~= nil, ("legend key %q has no colour"):format(e.key))
    n = n + 1
  end
  H.assert.ok(n >= 20, ("the legend really has keys to sweep (%d)"):format(n))
end)

-- Every `lane(KIND.x, "label", ...)` literal in a model, read out of the source
-- rather than restated here -- a list typed into a spec goes stale the first
-- time a model gains a label, which is exactly the case that has to fail.
local function model_labels()
  local out, seen = {}, {}
  for _, path in ipairs({ "scripts/state/phase-model.lua",
                          "scripts/state/wakeup-model.lua" }) do
    local fh = io.open(path, "r")
    -- NOT a skip. A sweep whose input is missing must fail, or it reports
    -- "nothing to check" and reads exactly like a pass.
    H.assert.ok(fh ~= nil, "cannot read " .. path .. " (run specs from the repo root)")
    local src = fh:read("*a")
    fh:close()
    for label in src:gmatch('lane%s*%(%s*[%w_.]+%s*,%s*"([^"]*)"') do
      if not seen[label] then seen[label] = true; out[#out + 1] = label end
    end
  end
  return out
end

H.test("key_for is TOTAL over every label the models actually emit", function()
  -- THE GREY WASH, AS A CHECK. `fallback` is documented as "a label this table
  -- has not met", so a label the models emit ROUTINELY resolving to it is the
  -- resolution failing, not the palette being complete. Two were:
  --
  --   "attacking"             phase-model.lua:457 -- attacking, block unreadable
  --   "roll (multi-segment)"  wakeup-model.lua:837 -- Felicia's second hop
  --
  -- and they painted the tape's "unclassified" grey for the whole of those
  -- states. Read from the source so the next one fails a test instead of
  -- painting a lane grey.
  local labels = model_labels()
  H.assert.ok(#labels >= 12,
              ("the scan really found labels (%d)"):format(#labels))
  for _, l in ipairs(labels) do
    H.assert.ok(S.key_for(l) ~= "fallback",
                ("model label %q falls through to fallback"):format(l))
  end
  -- The one label built at runtime rather than written as a literal, so the
  -- scan above cannot see it (phase-model.lua:393, ("active %d/%d")).
  H.assert.eq(S.key_for("active 2/5"), "active")
end)

H.test("gate: the label sweep can fail -- an unmet label is caught", function()
  -- Make it fail once. A sweep over a vocabulary that happens to be complete is
  -- indistinguishable from a sweep that resolves nothing.
  H.assert.eq(S.key_for("a phase nobody has named"), "fallback",
              "an unmet label must still reach fallback")
  local caught = false
  for _, l in ipairs({ "a phase nobody has named" }) do
    if S.key_for(l) == "fallback" then caught = true end
  end
  H.assert.ok(caught, "the sweep's own condition fires on an unmet label")
end)

-- ---------------------------------------------------------------------
-- A FREE TICK IS NOT A PHASE
-- ---------------------------------------------------------------------

H.test("free_past_is_not_painted: neutral history reaches the tape as nothing",
function()
  -- THE REPORTED BUG. A tick with no running lane is recorded with `label =
  -- nil` (phase-feed.lua:175); `key_for` answers `fallback` for a non-string,
  -- and `past_segments` merges the whole neutral run into ONE segment -- so the
  -- tape drew a single grey block over everything left of the playhead, in the
  -- one colour that means "a label this table has not met".
  local h = hist("", "", "", "", "roll slide", "roll slide")
  local g = S.layout(pub(), allFilters(), h, {})
  H.assert.ok(g ~= nil, "there is a layout to inspect")
  for _, p in ipairs(g.past) do
    H.assert.ok(p.label ~= nil,
                "a free stretch must not reach the past as a phase-less segment")
    H.assert.ok(S.key_for(p.label) ~= "fallback",
                ("past segment %q paints the unclassified grey"):format(
                  tostring(p.label)))
  end
  -- NON-VACUITY. Zero past segments would pass every line above by saying
  -- nothing, and that is precisely what a drop that dropped everything looks
  -- like: the slides have to survive.
  local slides = 0
  for _, p in ipairs(g.past) do
    if p.label == "roll slide" then slides = slides + 1 end
  end
  H.assert.ok(slides > 0, "the phases that DID happen are still on the tape")
  -- ...and the drop is not the filter. `hidden` is what the user's checkboxes
  -- removed; counting a free stretch there would say a checkbox hid something
  -- it never showed.
  H.assert.eq(g.hidden, 0, "dropping a free stretch is not 'hidden'")
end)

H.test("free_past: an ADMISSION is not dropped -- only `free` is", function()
  -- THE CONTROL, and the line that keeps the fix honest. Seven of the eight
  -- reasons are the model saying it CANNOT say (`unmapped`, `no_handler`,
  -- `no_block`, ...). Those are phase-less too, and they must stay visible in
  -- the colour that means "unclassified" -- dropping them would turn "I do not
  -- know" into "nothing happened", which is the one substitution this whole
  -- model exists to refuse.
  local h = {
    { seq = 1, frame = 1, label = nil, reason = "free"    },
    { seq = 2, frame = 2, label = nil, reason = "unmapped" },
  }
  local g = S.layout(pub(), allFilters(), h, {})
  H.assert.eq(#g.past, 1, "the admission survives and the free tick does not")
  H.assert.eq(g.past[1].reason, "unmapped")
  H.assert.eq(S.key_for(g.past[1].label), "fallback",
              "and it is still drawn in the unclassified grey, on purpose")
end)

H.test("past_segments: the counter WRAPPING does not cut the past", function()
  -- `frame` is the game's own counter and it is masked to 0-31
  -- (scripts/state/frameskip.lua, COUNTER_ADDR), so it wraps every 32 ticks.
  -- The walk's rule was "backwards by more than 8 means the machine moved",
  -- which 31 -> 0 satisfies -- so it stopped at EVERY wrap and the visible past
  -- was never longer than the ticks since the last multiple of 32, cycling.
  -- `PhaseFeed.record` had this same bug and fixed it (phase-feed.lua:129-145);
  -- the copy in this file did not get the fix.
  local h = {}
  for i = 1, 100 do
    h[i] = { seq = i, frame = i % 32, label = "roll slide",
             reason = "committed" }
  end
  local segs, oldest, cut = S.past_segments(h)
  H.assert.eq(cut, nil, "a wrap is not a discontinuity")
  H.assert.eq(#segs, 1, "one contiguous run, not one per 32 ticks")
  H.assert.eq(oldest, 100, "and it reaches all 100 ticks")
end)

H.test("past_segments: a REAL backwards jump still cuts", function()
  -- THE CONTROL, and the reason the rule is calibrated rather than removed. A
  -- savestate load or a rollout moves the machine, and everything older is no
  -- longer the history that led to now -- drawing it would invent a past. This
  -- is what tells that apart from the wrap above: it does NOT go from near the
  -- highest frame seen to near zero.
  local h = {}
  for i = 1, 30 do
    h[i] = { seq = i, frame = i, label = "roll slide", reason = "committed" }
  end
  h[31] = { seq = 31, frame = 10, label = "roll slide", reason = "committed" }
  local segs, oldest, cut = S.past_segments(h)
  H.assert.ok(cut ~= nil, "the machine moved, so the walk stops there")
  H.assert.eq(oldest, 1, "and the past is only the tick since the jump")
  H.assert.eq(#segs, 1)
end)

H.test("past_segments: a phase-less run breaks when its REASON changes",
function()
  -- Without this, `p.label ~= e.label` cannot separate the eight phase-less
  -- states from each other -- they are all nil -- so a run merges and takes the
  -- NEWEST entry's reason for the lot. One `unmapped` tick at the recent end
  -- would repaint two hundred free ones as an admission, which is the grey wash
  -- coming back intermittently.
  local h = {}
  for i = 1, 6 do h[i] = { seq = i, frame = i, label = nil, reason = "free" } end
  h[7] = { seq = 7, frame = 7, label = nil, reason = "unmapped" }
  local segs = S.past_segments(h)
  H.assert.eq(#segs, 2, "two runs, not one merged block")
  H.assert.eq(segs[1].reason, "unmapped")
  H.assert.eq(segs[2].reason, "free")
  H.assert.eq(segs[2].to - segs[2].from, 6, "the free run keeps all six ticks")
  -- A LABELLED run is deliberately NOT split on reason: `recovery` is still
  -- `recovery` whether the model called it committed or projected, and
  -- splitting there would shatter every span the tape draws.
  local k = {}
  for i = 1, 4 do
    k[i] = { seq = i, frame = i, label = "recovery",
             reason = (i > 2) and "projected" or "committed" }
  end
  H.assert.eq(#S.past_segments(k), 1, "a labelled run stays one segment")
end)

H.test("hidden_on_the_past_too: a switched-off kind leaves the WHOLE tape",
function()
  -- THE DEFECT THIS SECTION EXISTS FOR. `visible()` was applied to `pub.lanes`
  -- alone, so hiding a kind removed it from the CLAIM and left it on the
  -- HISTORY -- measured by verify_margin_tape as `slide` present on 42 ticks
  -- and removed on 14. On screen that is a phase you switched off still
  -- covering half the tape, which reads as a broken checkbox rather than a
  -- half-applied one.
  local h = hist("roll slide", "roll slide", "down", "down")
  local ev = { { kind = "hit", at = -6 }, { kind = "knockdown", at = -2 } }

  local all = S.layout(pub(), allFilters(), h, ev)
  local past_slides = 0
  for _, p in ipairs(all.past) do
    if p.label == "roll slide" then past_slides = past_slides + 1 end
  end
  H.assert.ok(past_slides > 0, "the past really does carry slides to hide")
  H.assert.eq(#all.events, 2, "and both events are present to begin with")

  local hidden = S.layout(pub(), allFilters{ hide = { ["roll slide"] = true } },
                          h, ev)
  for _, p in ipairs(hidden.past) do
    H.assert.ok(p.label ~= "roll slide", "no slide survives on the past")
  end
  for _, b in ipairs(hidden.bars) do
    H.assert.ok(b.label ~= "roll slide", "nor on the claim")
  end
end)

H.test("events filter on KIND, which is the only name they have", function()
  -- An event carries no phase label at all, so a filter keyed on labels could
  -- never touch one.
  local ev = { { kind = "hit", at = -6 }, { kind = "knockdown", at = -2 } }
  local g = S.layout(pub(), allFilters{ hide = { hit = true } }, {}, ev)
  H.assert.eq(#g.events, 1, "the hit is gone")
  H.assert.eq(g.events[1].kind, "knockdown", "and the knockdown stayed")
end)

H.test("hiding a kind does not empty the past of everything else", function()
  -- Non-vacuity for the two above: the first version of this fix applied
  -- `visible()` whole to the past, and `hide_empty` dropped EVERY segment --
  -- because a past segment has `from`/`to` and no `frames`. That passes any
  -- test asserting only that the hidden kind is gone.
  local h = hist("roll slide", "down", "down", "getup")
  local g = S.layout(pub(), allFilters{ hide = { ["roll slide"] = true } }, h, {})
  H.assert.ok(#g.past > 0, "the rest of the history survives")
  local kept = {}
  for _, p in ipairs(g.past) do kept[p.label] = true end
  H.assert.ok(kept["down"], "down is still there")
end)

H.test("the hide filter accepts a resolving table, as the band supplies",
function()
  -- `Margin.hide_filter` returns a table with no keys and an `__index` that
  -- resolves a label through `key_for`. `shown_label` must work with that, not
  -- just with a plain set -- it is the actual production shape.
  local hidden = { slide = true }
  local resolving = setmetatable({}, { __index = function(_, label)
    return hidden[S.key_for(label)] or nil
  end })
  local g = S.layout(pub(), allFilters{ hide = resolving },
                     hist("roll slide", "down"), { { kind = "hit", at = -3 } })
  for _, p in ipairs(g.past) do
    H.assert.ok(p.label ~= "roll slide", "resolved through key_for on the past")
  end
  for _, b in ipairs(g.bars) do
    H.assert.ok(b.label ~= "roll slide", "and on the claim")
  end
  H.assert.eq(#g.events, 1, "the hit is untouched by a slide filter")
end)

H.test("the_tape_says_what_it_hid: hidden is counted across ALL THREE",
function()
  -- The number the tape puts on its own face. It must count what the FILTER
  -- removed from lanes, from the past AND from events -- because moving the
  -- filter into `layout` silenced the count that used to be taken at the
  -- publisher, and a count taken from the survivors is 0 by construction.
  -- `verify_margin_tape` caught exactly that: "the tape SAID what it hid on
  -- every such tick (38/63)".
  local h  = hist("roll slide", "roll slide", "down")
  local ev = { { kind = "hit", at = -6 }, { kind = "knockdown", at = -2 } }

  local none = S.layout(pub(), allFilters(), h, ev)
  H.assert.eq(none.hidden, 0, "nothing hidden, nothing claimed")

  -- A kind that appears on the CLAIM and on the PAST at once.
  local slide = S.layout(pub(), allFilters{ hide = { ["roll slide"] = true } },
                         h, ev)
  -- TWO: one lane, plus ONE past SEGMENT. The two adjacent slide ticks are
  -- run-length encoded into a single segment, and the count is of things the
  -- tape would have DRAWN rather than of ticks -- which is the unit that
  -- matches what the user sees disappear.
  H.assert.eq(slide.hidden, 2, "one lane plus one past segment")

  -- AND A KIND THAT APPEARS ONLY AS AN EVENT. This is the case that reported 0
  -- before: no lane carries "hit", so a lane-only count sees nothing removed.
  local hitless = S.layout(pub(), allFilters{ hide = { hit = true } }, h, ev)
  H.assert.eq(hitless.hidden, 1, "the event counts, even with no lane to match")
  H.assert.eq(#hitless.events, 1, "and it really was removed")
end)

H.test("hide_empty is NOT counted as hiding", function()
  -- `hide_empty` drops a lane with nothing to say, which the user did not ask
  -- for. Counting it would tell them they are hiding phases they never
  -- switched off -- and the number is meant to be actionable.
  local p = pub{ lanes = { { label = "roll slide", frames = 24, start = 0 },
                           { label = "then a gap", frames = nil, start = 30,
                             pending = false } } }
  local g = S.layout(p, allFilters{ hide_empty = true }, {}, {})
  H.assert.eq(g.hidden, 0, "an empty lane is dropped but not 'hidden'")
end)
