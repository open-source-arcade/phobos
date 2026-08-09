--[[
  Spec for scripts/state/scrub.lua -- can the machine be put back on this cell,
  and what happens when it cannot.

  WHY THIS IS THE HALF WORTH TESTING HARDEST. The rewind ring is frame-granular
  and the tape is tick-granular. VSAV computes one to two logic ticks per
  emulated frame, and the ring captures at the top of `RunFrame`, before the
  first tick -- so a cell that is the SECOND tick of its frame has no state
  behind it. `rewind.seeknearest` will happily seek anyway and return success.

  A scrubber built on that alone lands the user somewhere they did not point,
  says nothing, and looks like it worked. That is the same class of defect as
  the airborne `actionable` reporting 45 when the truth was 117: a confident
  answer to a question nobody checked. So the rules below are about REFUSING
  and about ANNOUNCING, and the ones that carry the most weight are the two
  that assert a silent success is impossible.

  MADE TO FAIL, in three places: `near_is_not_landable` fails if the first-tick
  rule is dropped; `a_moved_seek_always_says_so` fails if any non-zero `behind`
  ever comes back with no message; and the round-trip test fails on a
  truncating `cell_at`, which is the half-cell bias that is invisible at 5px.

  A fourth, added later and in a different place: `scrub_reaches_the_strip` and
  the two cases beside it fail if `PhaseStrip.layout`'s fifth argument stops
  carrying these verdicts faithfully -- see the section header down at the
  bottom of this file for why that join had no coverage at all.

    lua scripts/tests/run.lua      # register as "scrub_spec"
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok
local S = require("scripts.state.scrub")

-- A ring holding an explicit set of frames. Injected, so states that cannot be
-- produced by playing -- an empty ring, a hole in the middle -- are testable.
local function ring(...)
  local held = {}
  for _, f in ipairs({ ... }) do held[f] = true end
  return { has = function(f) return held[f] == true end,
           oldest = function() return nil end,
           newest = function() return nil end }
end

-- Cells oldest-first, as PhaseFeed.recent produces them. `spec` is a list of
-- {cframe, first} pairs.
local function cells(spec)
  local out = {}
  for i, c in ipairs(spec) do
    out[i] = { seq = i, cframe = c[1], first = c[2] }
  end
  return out
end

-- Speed 0: one tick per frame, so every cell is the first of its frame.
local function one_to_one(n, base)
  local spec = {}
  for i = 1, n do spec[i] = { (base or 100) + i, true } end
  return cells(spec)
end

-- Speed 14/15: two ticks per frame, so every other cell has no state.
local function two_per_frame(n, base)
  local spec = {}
  for i = 1, n do
    spec[i] = { (base or 100) + math.floor((i - 1) / 2), (i % 2) == 1 }
  end
  return cells(spec)
end

-- ---------------------------------------------------------------------
-- Pixels to cells
-- ---------------------------------------------------------------------

H.test("cell_at is the exact inverse of the tape's own drawing rule", function()
  -- draw: x = centre + off * px. If these two ever disagree, a click lands on a
  -- different cell from the one under the cursor -- and at 5px per tick that is
  -- invisible until someone scrubs to the wrong tick and blames the ring.
  for _, off in ipairs({ -37, -12, -1, 0 }) do
    eq(S.cell_at(S.x_of(off, 500, 5), 500, 5), off,
       ("offset %d round-trips"):format(off))
  end
end)

H.test("cell_at ROUNDS, so a click is not biased half a cell", function()
  -- Truncation biases every click toward the left on the past half. It is a
  -- systematic half-cell error, and it lands the user on the wrong tick about
  -- half the time.
  eq(S.cell_at(500 + 2, 500, 5), 0, "just right of centre is still cell 0")
  eq(S.cell_at(500 - 2, 500, 5), 0, "and just left of it")
  eq(S.cell_at(500 - 3, 500, 5), -1, "past the halfway point it is cell -1")
  eq(S.cell_at(500 - 7, 500, 5), -1)
  eq(S.cell_at(500 - 8, 500, 5), -2)
end)

-- ---------------------------------------------------------------------
-- The three states
-- ---------------------------------------------------------------------

H.test("speed 0: every cell is landable, and that is not vacuous", function()
  local c = one_to_one(20)
  local r = ring(101, 102, 103, 104, 105, 106, 107, 108, 109, 110,
                 111, 112, 113, 114, 115, 116, 117, 118, 119, 120)
  local cov = S.coverage(c, r)
  eq(cov.cells, 20, "twenty cells were classified -- not zero")
  eq(cov.landable, 20, "and all of them land")
  eq(cov.near, 0)
  eq(cov.gone, 0)
end)

H.test("near_is_not_landable: the second tick of a frame has NO state",
function()
  -- THE LOAD-BEARING RULE. The ring captures at the top of RunFrame, before
  -- SpecStep, so a retained state is the machine BEFORE the frame's first tick.
  -- Drop the `first` test and this whole module becomes a lie that always says
  -- yes.
  local c = two_per_frame(8, 200)          -- frames 200,200,201,201,202,...
  local r = ring(200, 201, 202, 203)
  -- Newest cell (off 0) is index 8: frame 203, second tick.
  local last = S.classify(c, 0, r)
  eq(last.state, S.STATE.near, "a second tick is NEAR, never landable")
  eq(last.frame, 203)
  eq(last.behind, 1, "and a seek lands exactly one tick early")

  local prev = S.classify(c, -1, r)
  eq(prev.state, S.STATE.landable, "the first tick of the same frame DOES land")
  eq(prev.behind, 0)
end)

H.test("a frame that has aged out is GONE, not near", function()
  -- Different cause, different remedy: `near` still seeks, `gone` cannot. A
  -- viewer that collapsed them would offer a seek that does nothing.
  local c = one_to_one(5, 300)             -- frames 301..305
  local r = ring(304, 305)                 -- the older three have aged out
  eq(S.classify(c, 0, r).state, S.STATE.landable)
  eq(S.classify(c, -3, r).state, S.STATE.gone, "aged out")
  eq(S.classify(c, -3, r).behind, nil, "and there is no distance to report")
end)

H.test("the FUTURE is gone, not near -- it has not happened", function()
  -- A positive offset is the projection. It has no state and never will, and
  -- calling it `near` would offer to seek into a prediction.
  local c = one_to_one(5)
  local r = ring(101, 102, 103, 104, 105)
  eq(S.classify(c, 3, r).state, S.STATE.gone)
  eq(S.plan(c, 3, r).message, "that has not happened yet")
end)

H.test("a cell with no frame stamp says UNKNOWN, never landable", function()
  -- Guessing landable here is the failure this module exists to prevent, and
  -- unstamped cells are real: every tick recorded before `emu.frame_confirmed`
  -- was wired, and any build without it.
  local c = cells({ { nil, false }, { nil, false } })
  eq(S.classify(c, 0, ring()).state, S.STATE.unknown)
  eq(S.plan(c, 0, ring()).ok, false)
end)

H.test("no ring at all is GONE for every cell, not landable", function()
  -- A build with no rewind surface must refuse, not silently accept.
  local c = one_to_one(4)
  local cov = S.coverage(c, ring())
  eq(cov.landable, 0)
  eq(cov.gone, 4)
end)

-- ---------------------------------------------------------------------
-- The plan, and saying so
-- ---------------------------------------------------------------------

H.test("a_moved_seek_always_says_so", function()
  -- RULE 3 OF THE FEATURE, asserted as a property over every cell rather than
  -- on one example: if a plan reports any non-zero `behind`, it MUST carry a
  -- message. `rewind.seeknearest` called bare always succeeds, so this is the
  -- only thing standing between the user and a silent move.
  local c = two_per_frame(24, 400)
  local r = ring(400, 401, 402, 403, 404, 405, 406, 407, 408, 409, 410, 411)
  local moved, exact = 0, 0
  for off = 0, -23, -1 do
    local p = S.plan(c, off, r)
    if p.ok and (p.behind or 0) > 0 then
      moved = moved + 1
      ok(p.message ~= nil,
         ("cell %d moves %d and must say so"):format(off, p.behind))
      ok(p.message:find(tostring(p.behind), 1, true) ~= nil,
         ("...and must say BY HOW MUCH (%s)"):format(p.message))
      eq(p.action, "seek_early")
    elseif p.ok then
      exact = exact + 1
      eq(p.message, nil, "an exact landing has nothing to apologise for")
      eq(p.action, "seek")
    end
  end
  ok(moved > 0, ("some cells really do move (%d) -- not a vacuous pass"):format(moved))
  ok(exact > 0, ("and some really do land (%d)"):format(exact))
end)

H.test("the message is singular for one tick and plural for more", function()
  -- Small, but this string is the entire user-facing account of a machine that
  -- did not do what was asked, and "moved 1 ticks early" reads as a bug in the
  -- tool rather than a fact about the ring.
  local c = two_per_frame(4, 500)
  local p = S.plan(c, 0, ring(500, 501))
  eq(p.message, "moved 1 tick early -- no state for that tick")
end)

H.test("coverage counts what is REACHABLE, not what is retained", function()
  -- The honest headline. "15 seconds of rewind" is true and answers the wrong
  -- question: at two ticks per frame only half the cells on screen can be
  -- reached, and a user told the first number and shown the second has been
  -- misled by a true statement.
  local c = two_per_frame(20, 600)
  local r = ring(600, 601, 602, 603, 604, 605, 606, 607, 608, 609)
  local cov = S.coverage(c, r)
  eq(cov.cells, 20)
  eq(cov.landable, 10, "half the cells land")
  eq(cov.near, 10, "and half are inside a frame")
  eq(cov.landable + cov.near + cov.gone, cov.cells, "and the split is total")
end)

-- ---------------------------------------------------------------------
-- What a seek does to the tape's own history
-- ---------------------------------------------------------------------

local PhaseFeed = require("scripts.state.phase-feed")

local function feed_reset()
  -- The module's own reset. `forget` alone is NOT enough between spec files:
  -- it clears the counters but keeps whatever rings are installed, so a
  -- fixture elsewhere that replaced them would still be in force here.
  PhaseFeed.reset()
end

local function tick(m)
  return m or { lanes = {}, reason = { code = "committed" }, actionable = nil }
end

H.test("the ring this spec gets is the CONFIGURED one", function()
  -- A NAMING GUARD, and it exists because the alternative was two failures that
  -- pointed at the wrong thing. When another spec file left 8-slot rings
  -- installed, the cases below failed as "expected 9, got 8" and "a full lap of
  -- the counter is on the tape" -- symptoms of a ring size, reading as bugs in
  -- the wrap rule and the seek rule. This fails first and says what is actually
  -- wrong.
  -- ASSERTED BEFORE RESETTING, which is the whole point. Written the other way
  -- round it resets and then checks its own reset -- a check that cannot fail,
  -- which reads exactly like a passing one. What is being tested is what this
  -- file INHERITED: no spec may leave the module's rings resized behind it.
  eq(PhaseFeed.history[0].n, PhaseFeed.HISTORY_TICKS,
     "history ring is HISTORY_TICKS deep -- if not, an EARLIER spec resized it")
  eq(PhaseFeed.events[0].n, PhaseFeed.EVENT_TICKS,
     "event ring is EVENT_TICKS deep")
  feed_reset()
  ok(PhaseFeed.HISTORY_TICKS > 32,
     "and deeper than one lap of the game's 0-31 counter, or the wrap case "
     .. "below cannot be written at all")
end)

H.test("a savestate load FORGETS -- the history is somebody else's timeline",
function()
  -- The existing rule, pinned here because the seek rule below is an exception
  -- to it and an exception is only meaningful against the rule.
  feed_reset()
  for f = 40, 50 do PhaseFeed.record(0, f, tick(), 1000 + f) end
  ok(#PhaseFeed.recent(0) > 0, "there is history to lose")
  -- Backwards from 50 to 20: not near the top of the range and not near zero,
  -- so it cannot be a wrap.
  PhaseFeed.record(0, 20, tick(), 2000)
  eq(#PhaseFeed.recent(0), 1, "everything before the jump is gone")
end)

H.test("scrub_keeps_the_tape: an ANNOUNCED seek does not forget", function()
  -- THE DECISION, and it is the one that decides whether this feature is usable
  -- at all. A rewind seek moves the playhead INTO history we already hold --
  -- that is the entire premise of scrubbing. Forgetting there would blank the
  -- past half on every scrub, so the tool would go empty at the exact moment it
  -- is being asked a question.
  --
  -- Same backwards jump as the case above; opposite correct response. The
  -- difference is that a seek announces itself rather than the feed inferring
  -- intent from a counter.
  feed_reset()
  for f = 40, 50 do PhaseFeed.record(0, f, tick(), 1000 + f) end
  local before = #PhaseFeed.recent(0)
  ok(before > 5, "there is a real tape to keep")
  PhaseFeed.expect_seek(0, 1045)
  PhaseFeed.record(0, 20, tick(), 1045)     -- the seek lands
  eq(#PhaseFeed.recent(0), before + 1, "the tape survived, plus the new tick")
end)

H.test("the announcement is ONE-SHOT and cannot suppress a later load",
function()
  -- Otherwise one scrub would disable forgetting for the rest of the session,
  -- and the next savestate load would splice two unrelated timelines together
  -- with no sign that it had.
  feed_reset()
  for f = 40, 50 do PhaseFeed.record(0, f, tick(), 1000 + f) end
  PhaseFeed.expect_seek(0, 1045)
  PhaseFeed.record(0, 20, tick(), 1045)         -- consumes the announcement
  local held = #PhaseFeed.recent(0)
  ok(held > 1, "the scrub kept the tape")
  PhaseFeed.record(0, 8, tick(), 9000)          -- an unannounced load
  eq(#PhaseFeed.recent(0), 1, "which is forgotten, as it should be")
end)

H.test("a COUNTER WRAP is not a savestate load", function()
  -- The game's frame counter is masked to 0-31, so it wraps every 32 ticks. The
  -- old rule read 31 -> 0 as "the machine was moved" and wiped the ring, which
  -- capped the visible past at about a second however deep the ring was. Found
  -- by a spec; playing would only ever have shown a tape that "does not
  -- remember much".
  feed_reset()
  for f = 0, 31 do PhaseFeed.record(0, f, tick(), 3000 + f) end
  local before = #PhaseFeed.recent(0)
  ok(before > 20, "a full lap of the counter is on the tape")
  PhaseFeed.record(0, 0, tick(), 3032)          -- 31 -> 0, a wrap
  eq(#PhaseFeed.recent(0), before + 1, "which keeps the tape")
  PhaseFeed.record(0, 1, tick(), 3033)
  eq(#PhaseFeed.recent(0), before + 2, "and carries on")
end)

H.test("...but a jump to mid-range still forgets", function()
  -- The wrap exemption must not become a blanket one: only near-top to
  -- near-zero is a wrap, and anything else is the machine being moved.
  feed_reset()
  for f = 0, 31 do PhaseFeed.record(0, f, tick(), 4000 + f) end
  PhaseFeed.record(0, 15, tick(), 4032)         -- 31 -> 15 is not a wrap
  eq(#PhaseFeed.recent(0), 1, "forgotten")
end)

-- ---------------------------------------------------------------------
-- THE JOIN INTO THE STRIP -- classify_all -> layout -> the wire
-- ---------------------------------------------------------------------
--
-- WHY THIS SECTION EXISTS, AND WHAT IT COVERS THAT NOTHING ELSE DID.
--
-- Everything above tests the classifier against literals. `margin_tape_spec`
-- tests the wire against a hand-written scrub row. NEITHER of them crosses
-- `PhaseStrip.layout`'s fifth argument, and that is the only place the two
-- meet -- five lines that read
--
--     out.scrub = {}
--     if scrub then
--       for off, c in pairs(scrub) do out.scrub[off] = c.state end
--     end
--
-- so a regression there -- the wrong key, the record instead of its state, one
-- state written for all of them -- leaves both spec files green. What reaches
-- the user is a cell that says it can be landed on and cannot, which is
-- precisely the failure this file's header is about: a scrubber that lands the
-- user somewhere they did not point, says nothing, and looks like it worked.
--
-- It is worse than a plain silence, because `Margin.scrub_row` packs a name it
-- does not recognise as `unknown` (margin.lua:397) rather than throwing. A
-- layout emitting the wrong vocabulary therefore arrives on the wire as "no
-- information anywhere", which is a legal payload and draws a legal tape.

local PS = require("scripts.ui.phase-strip")
local Margin = require("scripts.ui.margin")

-- A publication with something on it, because `layout` answers nil when there
-- are no bars, no past and no events -- a scrub map alone does not put a tape
-- on screen.
local function pub()
  return { lanes = { { label = "roll slide", frames = 24, start = 0 } },
           span = 24, actionable = { frames = 25, exact = true },
           skips = {}, skip_span = 0, dropped = 0 }
end

local function filters()
  return { only = nil, hide = {}, hide_empty = true }
end

-- ALL FOUR STATES ON ONE TAPE, which is what makes the join assertable at all:
-- with one state present, an implementation writing a constant passes.
--
--   off -5  frame 700 first   -> landable
--   off -4  frame 700 later   -> near      (second tick of a held frame)
--   off -3  frame 701 first   -> landable
--   off -2  frame 702         -> gone      (never in the ring)
--   off -1  no stamp          -> unknown
--   off  0  frame 703 first   -> landable
local function four_state_tape()
  return cells({ { 700, true }, { 700, false }, { 701, true },
                 { 702, true }, { nil, true },  { 703, true } }),
         ring(700, 701, 703)
end

H.test("scrub_reaches_the_strip: every verdict arrives, on its own tick offset",
function()
  local c, r = four_state_tape()
  local map = S.classify_all(c, r)

  -- NON-VACUITY FIRST, and it is the reason the fixture is built the way it is.
  -- A join asserted over a map of one state -- or of none -- passes against an
  -- implementation that writes a constant, or against one that writes nothing.
  local present, n_map = {}, 0
  for _, v in pairs(map) do n_map = n_map + 1; present[v.state] = true end
  eq(n_map, 6, "six cells were classified -- not zero")
  ok(present.landable and present.near and present.gone and present.unknown,
     "and all four states are really on the tape before the trip")

  local g = PS.layout(pub(), filters(), {}, {}, map)
  ok(g ~= nil, "the strip laid out")
  ok(type(g.scrub) == "table", "and carries a scrub row")

  -- FORWARDS: nothing is lost, nothing is altered.
  local n_out = 0
  for off, st in pairs(g.scrub) do
    n_out = n_out + 1
    ok(map[off] ~= nil,
       ("offset %s is on the strip and was never classified"):format(tostring(off)))
    eq(st, map[off].state, ("offset %d keeps its verdict"):format(off))
    eq(type(st), "string", "as a STATE NAME, not the classify record")
  end
  -- BACKWARDS: nothing is invented. Both directions, because a map that gained
  -- an entry and a map that lost one are different defects with the same
  -- symptom on screen.
  eq(n_out, n_map, "the same number of cells came out as went in")

  -- THE OFFSETS ARE THE TAPE'S, signed from the playhead, not 1..n. A reindex
  -- would put the oldest cell's verdict under the newest cell -- every cell
  -- labelled, none of them right, and the strip still draws.
  eq(g.scrub[0],  S.STATE.landable, "now")
  eq(g.scrub[-1], S.STATE.unknown,  "one back was never stamped")
  eq(g.scrub[-2], S.STATE.gone,     "two back has aged out of the ring")
  eq(g.scrub[-3], S.STATE.landable)
  eq(g.scrub[-4], S.STATE.near,     "four back is a second tick: it lands early")
  eq(g.scrub[-5], S.STATE.landable)
  eq(g.scrub[1], nil, "and the future carries no verdict at all")
end)

H.test("the four states stay DISTINGUISHABLE the whole way to the wire",
function()
  -- The end of the trip, and the reason it is worth walking. `Margin.scrub_row`
  -- maps an unrecognised name to `unknown` rather than failing, so the two ways
  -- the join can break -- wrong vocabulary, or one state for all of them --
  -- both arrive as a well-formed row that says nothing. Counting DISTINCT names
  -- out is the assertion that separates "carried" from "carried faithfully".
  local c, r = four_state_tape()
  local g = PS.layout(pub(), filters(), {}, {}, S.classify_all(c, r))
  local row = Margin.scrub_row(g.scrub)
  ok(row ~= nil, "there is a row on the wire to read back")

  local names = {}
  for _, off in ipairs({ 0, -1, -2, -3, -4, -5 }) do
    local n = Margin.scrub_at(row, off)
    eq(n, g.scrub[off], ("offset %d reads back as itself"):format(off))
    names[n] = true
  end
  local distinct = 0
  for _ in pairs(names) do distinct = distinct + 1 end
  eq(distinct, 4, "four states in, four out -- none collapsed into another")
end)

H.test("no scrub argument is NO INFORMATION, and never all-landable", function()
  -- The offline and early-match case: nothing has been classified yet. The
  -- dangerous shape here is a default, and the only safe default is absence --
  -- a caller reading a missing verdict as `landable` offers a seek that the
  -- ring cannot honour.
  local g = PS.layout(pub(), filters(), {}, {})
  ok(type(g.scrub) == "table", "the field is always present")
  local n = 0
  for _, st in pairs(g.scrub) do
    n = n + 1
    ok(st ~= S.STATE.landable, "no cell claims to be reachable")
  end
  eq(n, 0, "because there are no cells at all")
  eq(Margin.scrub_row(g.scrub), nil,
     "which the band publishes as nothing, rather than as a row of defaults")
end)

-- ---------------------------------------------------------------------
-- THE TICK YOU ARE ON IS NOT YET REWINDABLE, and that is correct.
--
-- Written after a photograph of the live ribbon showed exactly ONE `gone`
-- pixel, at the playhead, in all twelve live shots across two runs -- while
-- the same probe's `# scrub:` line reported `0 gone`. That reads as an
-- off-by-one in the dense packing and is not one: the two numbers are taken
-- at different TIMES, and only one of them is taken while the frame is still
-- in flight.
--
-- `RewindCapture` runs at the top of `RunFrame`, BEFORE `SpecStep` (this
-- module's own header says so). So while a frame is being drawn, the ring does
-- not yet hold it, and the newest cell classifies `gone` -- correctly, because
-- a seek to it genuinely cannot land. A count taken AFTER the loop sees that
-- frame captured and reports it landable. Both are right about their own
-- instant.
--
-- Specced because a permanent `gone` mark at the playhead looks like an
-- artifact, and the next person to see it should find this instead of
-- "fixing" the packing.

H.test("scrub: the newest tick is GONE while its frame is still in flight", function()
  -- Three ticks; the ring holds the two older frames but not the newest,
  -- which is the state of the world during the frame that is being drawn.
  local c = cells{ {100, true}, {101, true}, {102, true} }
  local r = ring(100, 101)
  eq(S.classify(c, 0, r).state, S.STATE.gone,
     "offset 0 cannot be landed on: the ring has not captured it yet")
  eq(S.classify(c, -1, r).state, S.STATE.landable,
     "the tick before it CAN be landed on, so this is not a broken ring")
  eq(S.classify(c, -2, r).state, S.STATE.landable, "and so can the one before that")
end)

H.test("scrub: once captured, that same tick becomes landable", function()
  -- The same three ticks, one instant later -- the only change is that the
  -- ring now holds 102. If this did not flip, the `gone` above would be a
  -- defect rather than a moment in time.
  local c = cells{ {100, true}, {101, true}, {102, true} }
  eq(S.classify(c, 0, ring(100, 101)).state, S.STATE.gone,   "in flight")
  eq(S.classify(c, 0, ring(100, 101, 102)).state, S.STATE.landable, "captured")
end)

H.test("scrub: coverage taken after the fact sees no gone at all", function()
  -- Why the probe's `# scrub:` line and the photograph disagree, in one
  -- assertion: coverage over a fully-captured ring reports 0 gone, which is
  -- what the log said, while the drawn row carried one.
  local c = cells{ {100, true}, {101, true}, {102, true} }
  local after = S.coverage(c, ring(100, 101, 102))
  eq(after.gone, 0, "nothing is gone once every frame is held")
  eq(after.landable, 3, "and all three are landable")
  local during = S.coverage(c, ring(100, 101))
  eq(during.gone, 1, "but exactly one is gone while the newest is in flight")
end)

-- ---------------------------------------------------------------------
-- THE DRAG -- a gesture, not a stream of clicks
-- ---------------------------------------------------------------------
--
-- What is actually at risk here, in order of what it costs to get wrong:
--
--   1. A SEEK PER FRAME instead of a seek per CHANGED CELL. A slow hand sits on
--      one cell for many frames, and every redundant seek is a SpecLoadFrom
--      plus an announcement to nineteen subscribers plus a republish -- for a
--      state the machine is already on. Nothing on screen would look wrong, so
--      only a counted assertion can catch it.
--   2. OPENING ON THE LEVEL. If a gesture can begin without a press edge over a
--      cell, then a press begun anywhere in the window and dragged onto the
--      tape scrubs -- to a cell the user never aimed at.
--   3. DYING OFF THE BAND. The tape is about twenty pixels tall and a
--      horizontal drag leaves it constantly. A gesture that ends there feels
--      like the tape dropping the pointer, and reads as a flaky click path.
--   4. THE RELEASE. It commits. A release that seeked back to `origin` would
--      undo the choice at the instant the user stopped to look at it.
--
-- MADE TO FAIL `[MEASURED 2026-08-09]`, suite 1780/0 before and after each
-- revert:
--
--   * `Scrub.drag` emitting `seek = off` on the hold branch (a seek every frame)
--     -> 3 reds: "a held pointer on one cell seeks ONCE", "a drag across cells
--     seeks once per CELL, not once per frame", and "a pointer that wanders off
--     the band holds".
--   * opening on `down` instead of `pressed` -> 1 red, "a press that began off
--     the tape never becomes a scrub".
--   * `end` carrying `seek = origin` (revert-on-release) -> 1 red, "releasing
--     commits where you are".
--   * the close branch reading the release edge rather than the level (i.e.
--     requiring an explicit `released` field) -> 1 red, "a gesture ends when
--     the button is not down, whether or not the release edge was seen".

local function drag_run(samples)
  -- Feed a whole gesture through and collect what it asked for. `seeks` is the
  -- list of offsets that would actually move the machine -- the number that
  -- matters, and the one a per-frame implementation inflates.
  local d, actions, seeks = nil, {}, {}
  for _, s in ipairs(samples) do
    d = S.drag(d, s)
    actions[#actions + 1] = d.action
    if d.seek then seeks[#seeks + 1] = d.seek end
  end
  return d, actions, seeks
end

H.test("scrub: a press over a cell opens a gesture and seeks to it", function()
  local d = S.drag(nil, { pressed = true, down = true, off = -12 })
  eq(d.active, true)
  eq(d.action, S.DRAG.open)
  eq(d.seek, -12, "the opening press seeks, exactly as a click did")
  eq(d.origin, -12)
  eq(d.at, -12)
  eq(d.steps, 1)
end)

H.test("scrub: a press that began off the tape never becomes a scrub", function()
  -- THE REASON THE EDGE IS READ AT ALL. Opening on the level means a press
  -- anywhere in the window that wanders onto the tape starts seeking, at a cell
  -- nobody aimed at.
  local d = S.drag(nil, { pressed = true, down = true, off = nil })
  eq(d.active, false, "a press off the tape opens nothing")
  eq(d.seek, nil)
  -- ...and holding it while moving ONTO the tape still opens nothing, because
  -- the edge has passed.
  d = S.drag(d, { pressed = false, down = true, off = -30 })
  eq(d.active, false, "arriving over a cell mid-press is not a press over a cell")
  eq(d.seek, nil, "and nothing moved")
end)

H.test("scrub: a held pointer on one cell seeks ONCE", function()
  -- THE COST ASSERTION. Sixty frames on the same cell is one seek, not sixty.
  local samples = { { pressed = true, down = true, off = -20 } }
  for _ = 1, 59 do samples[#samples + 1] = { down = true, off = -20 } end
  local d, actions, seeks = drag_run(samples)
  eq(#seeks, 1, "one seek for sixty frames on one cell")
  eq(seeks[1], -20)
  eq(actions[2], S.DRAG.hold, "every frame after the first is a hold")
  eq(actions[60], S.DRAG.hold)
  eq(d.steps, 1, "and the gesture counts one step")
  eq(d.frames, 60, "while still knowing how long it lasted")
end)

H.test("scrub: a drag across cells seeks once per CELL, not once per frame", function()
  -- Three frames per cell, five cells: five seeks, fifteen frames.
  local samples = { { pressed = true, down = true, off = -10 } }
  for _, off in ipairs({ -10, -10, -11, -11, -11, -12, -12, -12,
                         -13, -13, -13, -14, -14, -14 }) do
    samples[#samples + 1] = { down = true, off = off }
  end
  local d, _, seeks = drag_run(samples)
  eq(#seeks, 5, "five cells were visited, so five seeks")
  eq(table.concat(seeks, ","), "-10,-11,-12,-13,-14", "in order, each once")
  eq(d.at, -14, "and the gesture is on the last one")
  eq(d.origin, -10, "while still remembering where it began")
end)

H.test("scrub: a fast drag visits only the cell each frame ENDED on", function()
  -- A hand crossing thirty cells in one frame produces ONE seek. The
  -- twenty-nine passed through are not visited: nothing would have drawn them,
  -- and seeking through them is twenty-nine loads for no picture.
  local _, _, seeks = drag_run{
    { pressed = true, down = true, off = -5 },
    { down = true, off = -35 },
    { down = true, off = -65 },
  }
  eq(#seeks, 3, "one seek per frame at most, however far the pointer jumped")
  eq(seeks[3], -65)
end)

H.test("scrub: a pointer that wanders off the band holds, it does not end", function()
  -- The band is ~20px tall; a horizontal drag leaves it constantly. Ending
  -- there would read as the tape dropping the pointer.
  local d, actions, seeks = drag_run{
    { pressed = true, down = true, off = -8 },
    { down = true, off = nil },          -- off the band
    { down = true, off = nil },
    { down = true, off = -8 },           -- back on the same cell
    { down = true, off = -9 },           -- and onward
  }
  eq(actions[2], S.DRAG.hold, "off the band is a hold")
  eq(actions[3], S.DRAG.hold)
  eq(actions[4], S.DRAG.hold, "returning to the cell it never left is still a hold")
  eq(actions[5], S.DRAG.move, "and the gesture picks up again")
  eq(d.active, true, "it was alive the whole time")
  eq(table.concat(seeks, ","), "-8,-9", "and it seeked twice, not four times")
end)

H.test("scrub: dragging past the end of the track stops AT the edge", function()
  -- No clamp rule is written for this and none is needed: you passed through
  -- the edge cell on the way out, so holding IS stopping there. A second rule
  -- would be a second thing to disagree with the first.
  local d, _, seeks = drag_run{
    { pressed = true, down = true, off = -88 },
    { down = true, off = -90 },          -- the last drawn cell
    { down = true, off = nil },          -- past the track -- `hit` returns nil
    { down = true, off = nil },
  }
  eq(seeks[#seeks], -90, "the last seek is the edge cell")
  eq(d.at, -90, "and that is where the machine is left")
  eq(d.active, true, "with the gesture still live, so coming back resumes it")
end)

H.test("scrub: releasing commits where you are", function()
  -- It does not seek back to `origin`. The machine has been on these cells the
  -- whole gesture and the picture has been showing them; jumping back at the
  -- release would undo the choice at the instant it was made, and nothing on
  -- screen offers a cancel for it to be discoverable.
  local d, actions, seeks = drag_run{
    { pressed = true, down = true, off = -4 },
    { down = true, off = -40 },
    { down = false, off = -40 },
  }
  eq(actions[3], S.DRAG.close)
  eq(#seeks, 2, "the release moves nothing")
  eq(d.active, false, "and the gesture is over")
  eq(d.at, -40, "committed where the pointer left off")
  eq(d.origin, -4, "and it still says where that was, for a caller that reports")
end)

H.test("scrub: a gesture ends when the button is not down, edge or no edge", function()
  -- The close is driven by the LEVEL, so a frame on which no callback ran
  -- cannot strand a gesture open. A release edge is one frame's event and can
  -- be missed; a level cannot.
  local d = S.drag(nil, { pressed = true, down = true, off = -3 })
  d = S.drag(d, { down = false })          -- no `released` field anywhere
  eq(d.action, S.DRAG.close)
  eq(d.active, false)
end)

H.test("scrub: with no gesture and no press, nothing is active and nothing seeks", function()
  local d = S.drag(nil, { pressed = false, down = false, off = -7 })
  eq(d.active, false)
  eq(d.action, nil, "hovering is not an action")
  eq(d.seek, nil)
  eq(d.steps, 0)
  -- And a release with no gesture open is not an `end`.
  eq(S.drag(d, { down = false }).action, nil, "releasing a button nobody pressed")
end)

H.test("scrub: drag_idle hands out a fresh table every time", function()
  -- A shared constant is a table a caller can write into, and the next gesture
  -- would open on somebody else's leftovers -- the `reset` discipline.
  local a, b = S.drag_idle(), S.drag_idle()
  ok(a ~= b, "two calls, two tables")
  a.at = 99
  eq(b.at, nil, "and writing one does not reach the other")
end)

H.test("scrub: a build with only the press edge still clicks", function()
  -- `ScrubClick.mouse_down` falls back to the edge when `imgui.IsMouseDown` is
  -- absent, so `down` is true only on the opening frame. That has to degrade to
  -- exactly one seek per press rather than to no scrubbing at all.
  local d, actions, seeks = drag_run{
    { pressed = true, down = true, off = -15 },   -- level == edge
    { pressed = false, down = false, off = -15 },
    { pressed = false, down = false, off = -16 },
  }
  eq(#seeks, 1, "one press, one seek")
  eq(seeks[1], -15)
  eq(actions[2], S.DRAG.close, "and it closes on the very next frame")
  eq(d.active, false)
end)
