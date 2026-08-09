--[[
  Spec for scripts/state/tape-marks.lua -- the list of transitions on the phase
  tape, what the filter leaves of it, and which of them can be jumped to.

    lua scripts/tests/run.lua      # register as "tape_marks_spec"

  PASS: the whole suite green including every `tape-marks:` case.

  ---------------------------------------------------------------------------
  THE CHECKS THAT CAN FAIL, and what each one breaks. Every one of these was
  perturbed and watched go red before it was left green.
  ---------------------------------------------------------------------------

    the_detector_vocabulary_is_ranked
        DRIVES `PhaseFeed.detect_events` through all five branches and asserts
        the kinds it actually pushed are exactly `TapeMarks.KIND_ORDER`.
        Behavioural on purpose: comparing two literal tables would pass while
        the detector pushed "atack". Fails if a sixth kind is added to the
        detector and not ranked here -- which would otherwise sort last by
        accident and draw in the legend's fallback grey with nothing saying so.

    off_the_tape_is_unknown_not_gone
        Fails the moment the off-tape test is dropped and `Scrub.classify` is
        called for every offset -- which reports `gone`, i.e. "the ring no
        longer holds that frame", about a mark whose frame was never known. It
        is the difference between a refusal we can justify and one we cannot,
        and the ring is about ten times deeper than the history that stamps it.

    filter_runs_before_classify
        Fails if `build` classifies first: `tally.jumpable` then counts marks
        the filter removed, so the heading advertises jumps that are not in the
        list.

    cursor_is_at_or_before_never_nearest
        Fails on a "nearest either side" cursor, which flips forwards while the
        hand drags backwards.

    previous_skips_the_unreachable
        Fails if the jump target is "the next mark whatever its verdict" -- the
        key would then refuse at exactly the point the list is longest, because
        the far end of the list is where the unstamped marks are.

    every_string_fits_the_readout_caps
        Sweeps the widest row every state can produce against the publish
        binding's own 48/64 byte caps. This is `PhaseStrip.advantage_text`'s
        discipline -- that one caught `ADV P2 ~-99` at 121px on a 117px surface
        before a pixel was drawn.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local TM        = require("scripts.state.tape-marks")
local Scrub     = require("scripts.state.scrub")
local PhaseFeed = require("scripts.state.phase-feed")

-- ---------------------------------------------------------------------
-- fixtures
-- ---------------------------------------------------------------------

-- A ring holding an explicit set of frames, in the shape scrub.lua expects.
local function ring(...)
  local held = {}
  for _, f in ipairs({ ... }) do held[f] = true end
  return { has = function(f) return held[f] == true end,
           oldest = function() return nil end,
           newest = function() return nil end }
end

-- Cells oldest-first, as PhaseFeed.recent produces them. Speed 0: one tick per
-- frame, so every cell is the first of its frame and every one is landable.
local function cells_1to1(n, base)
  local out = {}
  for i = 1, n do
    out[i] = { seq = i, cframe = (base or 100) + i, first = true }
  end
  return out
end

-- Frames every cell holds, for a ring that retains the whole tape.
local function frames_of(cells)
  local fs = {}
  for _, c in ipairs(cells) do fs[#fs + 1] = c.cframe end
  return fs
end

local function ev(at, kind) return { at = at, kind = kind } end

-- ---------------------------------------------------------------------
-- the vocabulary
-- ---------------------------------------------------------------------

--[[
  THE DETECTOR'S OWN OUTPUT, not its declared list.

  `PhaseFeed.EVENT_KINDS` is a table sitting beside `detect_events`, and
  asserting this module's ranks against THAT would pass while the detector
  pushed a misspelling -- the declaration and the behaviour are exactly the two
  things that can disagree. So this drives every branch and reads the ring.
]]
H.test("tape-marks: the_detector_vocabulary_is_ranked", function()
  PhaseFeed.reset(0)

  -- First sample seeds `prev` and must emit nothing; every later one is an edge.
  PhaseFeed.detect_events(0, 1, { attacking = 0, st2 = 0, substate = 0 })
  PhaseFeed.detect_events(0, 2, { attacking = 1, st2 = 0, substate = 0 })
  PhaseFeed.detect_events(0, 3, { attacking = 0, st2 = 0x02, substate = 0,
                                  hit_type = 0x01 })                      -- hit
  PhaseFeed.detect_events(0, 4, { attacking = 0, st2 = 0, substate = 0 })
  PhaseFeed.detect_events(0, 5, { attacking = 0, st2 = 0x02, substate = 0,
                                  hit_type = 0xFF })                      -- blocked
  PhaseFeed.detect_events(0, 6, { attacking = 0, st2 = 0, substate = 4 })
  PhaseFeed.detect_events(0, 7, { attacking = 0, st2 = 0, substate = 10 })

  local seen = {}
  for _, e in ipairs(PhaseFeed.recent_events(0)) do seen[e.kind] = true end

  -- NON-VACUITY FIRST: a detector that pushed nothing would satisfy "every kind
  -- pushed is ranked" trivially, and that is exactly what a broken edge test
  -- looks like.
  local n = 0
  for _ in pairs(seen) do n = n + 1 end
  eq(n, #TM.KIND_ORDER,
     "every branch of detect_events fired -- if this is short, the fixture "
     .. "stopped exercising a branch and the check below is vacuous")

  for kind in pairs(seen) do
    ok(TM.RANK[kind] ~= nil,
       ("detect_events pushes %q and tape-marks does not rank it"):format(kind))
  end
  for _, kind in ipairs(TM.KIND_ORDER) do
    ok(seen[kind] == true,
       ("tape-marks ranks %q and detect_events never pushes it"):format(kind))
  end

  PhaseFeed.reset(0)
end)

H.test("tape-marks: an_unranked_kind_sorts_last_and_is_still_listed", function()
  -- A kind this module has not met must not be dropped: it is somebody's real
  -- history, and an unranked kind is this module's bug rather than a reason to
  -- lose it.
  local marks = TM.merge{ [0] = { ev(-5, "hit"), ev(-5, "supernova") } }
  eq(#marks, 1, "one tick, one mark")
  eq(#marks[1].events, 2, "the unknown kind is kept")
  eq(marks[1].events[1].kind, "hit", "a ranked kind sorts before an unranked one")
  eq(marks[1].events[2].kind, "supernova", "the unranked kind sorts last")
end)

-- ---------------------------------------------------------------------
-- merging
-- ---------------------------------------------------------------------

H.test("tape-marks: one_tick_is_one_mark_across_both_seats", function()
  local marks = TM.merge{ [0] = { ev(-12, "attack") },
                          [1] = { ev(-12, "blocked") } }
  eq(#marks, 1, "P1 attacking and P2 blocking on one tick is ONE place to jump")
  eq(#marks[1].events, 2, "both events are on it")
  eq(marks[1].events[1].kind, "attack", "initiation is written first")
  eq(marks[1].events[1].player, 0, "and it is P1's")
  eq(marks[1].events[2].kind, "blocked", "then the contact")
end)

H.test("tape-marks: same_kind_both_seats_orders_by_player", function()
  local marks = TM.merge{ [0] = { ev(-3, "hit") }, [1] = { ev(-3, "hit") } }
  eq(#marks[1].events, 2, "a trade is two events on one tick")
  eq(marks[1].events[1].player, 0, "P1 first")
  eq(marks[1].events[2].player, 1, "then P2 -- stable, so the row cannot swap "
                                   .. "between draws while nothing changed")
end)

H.test("tape-marks: marks_are_oldest_first", function()
  local marks = TM.merge{ [0] = { ev(-2, "hit"), ev(-40, "attack"), ev(-9, "downed") } }
  eq(#marks, 3, "three ticks")
  eq(marks[1].at, -40, "oldest first")
  eq(marks[2].at, -9, "")
  eq(marks[3].at, -2, "newest last")
end)

H.test("tape-marks: a_future_offset_is_not_a_transition", function()
  -- recent_events documents its offsets as <= 0. A positive one is a ring read
  -- mid-write or a caller's bug, and listing it would put a jump target on the
  -- claim half of the tape, where nothing can be seeked to.
  local marks = TM.merge{ [0] = { ev(3, "hit"), ev(-3, "hit") } }
  eq(#marks, 1, "only the one that happened")
  eq(marks[1].at, -3, "")
end)

-- ---------------------------------------------------------------------
-- the toggle
-- ---------------------------------------------------------------------

H.test("tape-marks: the_filter_hides_kinds_and_counts_what_it_hid", function()
  local marks = TM.merge{ [0] = { ev(-5, "attack"), ev(-5, "hit"), ev(-9, "downed") } }
  local kept, hidden_events, hidden_marks =
    TM.filter(marks, function(k) return k ~= "downed" and k ~= "hit" end)
  eq(#kept, 1, "the tick that lost every kind is gone from the list")
  eq(#kept[1].events, 1, "the surviving tick keeps only what survived")
  eq(hidden_events, 2, "two events hidden")
  eq(hidden_marks, 1, "one whole place-to-jump hidden")
end)

H.test("tape-marks: an_emptied_mark_is_removed_not_shown_blank", function()
  local marks = TM.merge{ [0] = { ev(-5, "attack") } }
  local kept = TM.filter(marks, function() return false end)
  eq(#kept, 0, "a row saying a transition happened and declining to say what "
               .. "is worse than no row")
end)

H.test("tape-marks: no_predicate_shows_everything", function()
  local marks = TM.merge{ [0] = { ev(-5, "attack"), ev(-9, "downed") } }
  local kept, he, hm = TM.filter(marks, nil)
  eq(#kept, 2, "an absent filter is not an empty filter")
  eq(he, 0, ""); eq(hm, 0, "")
end)

-- ---------------------------------------------------------------------
-- reachability
-- ---------------------------------------------------------------------

H.test("tape-marks: off_the_tape_is_unknown_not_gone", function()
  local cells = cells_1to1(100)
  -- `(table.unpack or unpack)(t)` and NOT `table.unpack and table.unpack(t) or
  -- unpack(t)`: the second form is an operator expression, so the call is
  -- adjusted to ONE result and the ring ends up holding a single frame. It
  -- fails as "landable expected, got gone", which reads as a bug in the module
  -- rather than in the fixture.
  local r = ring((table.unpack or unpack)(frames_of(cells)))

  -- On the tape and retained.
  eq(TM.reach(cells, -5, r).state, Scrub.STATE.landable,
     "a stamped cell whose frame the ring holds is landable")

  -- Older than the 100-tick history ring. The mark is REAL -- the event ring
  -- holds 100 EVENTS, which reach much further back in time than 100 TICKS --
  -- and the rewind ring may well still hold that moment. We simply have no
  -- frame stamp for it any more.
  local far = TM.reach(cells, -400, r)
  eq(far.state, Scrub.STATE.unknown,
     "off the recorded tape is `no stamp`, NOT `the ring dropped it` -- "
     .. "swap this for a bare Scrub.classify and it goes `gone`, which is a "
     .. "refusal nothing measured")
  eq(far.frame, nil, "and there is no frame to name")

  -- Ahead of now genuinely IS gone: it has not happened.
  eq(TM.reach(cells, 4, r).state, Scrub.STATE.gone,
     "the future is not `unknown`, it is `has not happened`")
end)

H.test("tape-marks: a_dropped_frame_is_gone_and_is_not_confused_with_unknown", function()
  local cells = cells_1to1(20)
  -- The ring holds only the newest ten frames.
  local held = {}
  for i = 11, 20 do held[#held + 1] = cells[i].cframe end
  local r = ring((table.unpack or unpack)(held))

  eq(TM.reach(cells, -2, r).state, Scrub.STATE.landable, "recent is landable")
  local old = TM.reach(cells, -15, r)
  eq(old.state, Scrub.STATE.gone,
     "ON the tape, stamped, and the ring dropped it -- that IS `gone`")
  ok(old.frame ~= nil,
     "and `gone` names the frame it knows about, which is what tells it from "
     .. "`unknown`")
end)

H.test("tape-marks: near_is_not_landable_and_carries_its_cost", function()
  -- Two ticks in one frame: the second has no state behind it.
  local cells = {
    { seq = 1, cframe = 500, first = true },
    { seq = 2, cframe = 500, first = false },
  }
  local r = ring(500)
  eq(TM.reach(cells, 0, r).state, Scrub.STATE.near, "the later tick is near")
  eq(TM.reach(cells, 0, r).behind, 1, "and it says how far early a seek lands")
  ok(TM.jumpable(Scrub.STATE.near), "near is still a jump -- it works, and the "
                                    .. "cost is stated rather than hidden")
  ok(not TM.jumpable(Scrub.STATE.gone), "")
  ok(not TM.jumpable(Scrub.STATE.unknown), "")
end)

H.test("tape-marks: classify_tallies_what_the_heading_claims", function()
  local cells = cells_1to1(20)
  local held = {}
  for i = 11, 20 do held[#held + 1] = cells[i].cframe end
  local r = ring((table.unpack or unpack)(held))

  local marks = TM.merge{ [0] = { ev(-2, "hit"), ev(-15, "attack"), ev(-90, "downed") } }
  local out, tally = TM.classify(marks, cells, r)
  eq(#out, 3, "every mark keeps its row")
  eq(tally.landable, 1, "")
  eq(tally.gone, 1, "")
  eq(tally.unknown, 1, "")
  eq(tally.jumpable, 1, "only the landable one can be acted on")
end)

-- ---------------------------------------------------------------------
-- where the machine is
-- ---------------------------------------------------------------------

H.test("tape-marks: playhead_is_the_frames_first_tick_only", function()
  local cells = {
    { seq = 1, cframe = 500, first = true  },
    { seq = 2, cframe = 500, first = false },
    { seq = 3, cframe = 501, first = true  },
    { seq = 4, cframe = 501, first = false },
  }
  eq(TM.playhead_off(cells, 500), -3,
     "the machine stands on the FIRST tick of frame 500 -- matching any tick "
     .. "with that frame number would report it on a tick it cannot be on")
  eq(TM.playhead_off(cells, 501), -1, "")
  eq(TM.playhead_off(cells, 499), nil,
     "a frame not on the tape is nil, not a guess")
  eq(TM.playhead_off(cells, nil), nil, "and no reading at all is nil")
end)

H.test("tape-marks: cursor_is_at_or_before_never_nearest", function()
  local marks = TM.merge{ [0] = { ev(-40, "attack"), ev(-10, "hit") } }

  -- Standing at -38: NEAREST would say -40. At-or-before also says -40.
  eq(TM.cursor(marks, -38).index, 1, "")
  -- Standing at -12: NEAREST would say -10 (two away, against 28). At-or-before
  -- says -40, because -10 has not been reached yet.
  eq(TM.cursor(marks, -12).index, 1,
     "at-or-before -- a `nearest` cursor jumps FORWARD to -10 here while the "
     .. "hand is dragging backwards, and that is what this asserts against")
  eq(TM.cursor(marks, -10).index, 2, "landing exactly on a mark selects it")
  eq(TM.cursor(marks, -2).index, 2, "past it, it stays selected")
end)

H.test("tape-marks: cursor_says_why_it_cannot_say", function()
  eq(TM.cursor({}, -5).index, nil, "")
  ok(#TM.cursor({}, -5).why > 0, "an empty tape gets a reason, not row 0")

  local marks = TM.merge{ [0] = { ev(-10, "hit") } }
  eq(TM.cursor(marks, nil).index, nil, "no playhead, no claim")
  ok(#TM.cursor(marks, nil).why > 0, "")
  eq(TM.cursor(marks, -50).index, nil, "before every mark is not mark 1")
  ok(#TM.cursor(marks, -50).why > 0, "")
end)

-- ---------------------------------------------------------------------
-- the jump target
-- ---------------------------------------------------------------------

H.test("tape-marks: previous_skips_the_unreachable", function()
  local cells = cells_1to1(30)
  local held = {}
  for i = 21, 30 do held[#held + 1] = cells[i].cframe end
  local r = ring((table.unpack or unpack)(held))

  -- -5 is landable; -15 is on the tape but dropped by the ring; -80 is off the
  -- tape entirely.
  local marks = TM.merge{ [0] = { ev(-5, "hit"), ev(-15, "attack"), ev(-80, "downed") } }
  marks = select(1, TM.classify(marks, cells, r))

  local i, skipped = TM.previous(marks, -2)
  eq(marks[i].at, -5, "the newest reachable mark older than the playhead")
  eq(skipped, 0, "")

  -- From -5 itself: strictly older, and the two behind it cannot be acted on.
  local j, sk = TM.previous(marks, -5)
  eq(j, nil, "no reachable mark further back")
  eq(sk, 2, "and it says how many it passed over rather than silently ignoring "
            .. "two rows the user can plainly see")
end)

H.test("tape-marks: previous_is_strictly_older_so_pressing_twice_walks", function()
  local cells = cells_1to1(60)
  local r = ring((table.unpack or unpack)(frames_of(cells)))
  local marks = select(1, TM.classify(
    TM.merge{ [0] = { ev(-5, "hit"), ev(-20, "attack"), ev(-40, "downed") } },
    cells, r))

  local a = TM.previous(marks, 1)          -- nothing pressed yet: right of all
  eq(marks[a].at, -5, "first press: the newest transition")
  local b = TM.previous(marks, marks[a].at)
  eq(marks[b].at, -20, "second press walks -- it does not re-seek to -5")
  local c = TM.previous(marks, marks[b].at)
  eq(marks[c].at, -40, "third press keeps walking")
end)

-- ---------------------------------------------------------------------
-- build: the order of operations
-- ---------------------------------------------------------------------

H.test("tape-marks: filter_runs_before_classify", function()
  local cells = cells_1to1(30)
  local r = ring((table.unpack or unpack)(frames_of(cells)))

  local st = TM.build{
    events = { [0] = { ev(-5, "hit"), ev(-9, "downed"), ev(-12, "attack") } },
    cells = cells, ring = r,
    shown = function(k) return k == "hit" end,
  }

  eq(#st.marks, 1, "only the shown kind survives")
  eq(st.total, 3, "and the heading still knows how many there were")
  eq(st.hidden_marks, 2, "")
  eq(st.tally.jumpable, 1,
     "jumpable counts the SHOWN list -- classify before filter and this is 3, "
     .. "so the heading advertises two jumps that are not on screen")
end)

H.test("tape-marks: the_cursor_is_computed_over_the_filtered_list", function()
  local cells = cells_1to1(30)
  local r = ring((table.unpack or unpack)(frames_of(cells)))
  local st = TM.build{
    events = { [0] = { ev(-5, "downed"), ev(-20, "hit") } },
    cells = cells, ring = r, current = cells[#cells].cframe,
    shown = function(k) return k == "hit" end,
  }
  eq(#st.marks, 1, "")
  eq(st.cursor.index, 1, "the cursor lands on a row that is actually shown")
  eq(st.marks[st.cursor.index].at, -20, "")
end)

H.test("tape-marks: highlight_is_the_cursor_and_nothing_else", function()
  local cells = cells_1to1(30)
  local r = ring((table.unpack or unpack)(frames_of(cells)))
  local st = TM.build{
    events = { [0] = { ev(-5, "hit"), ev(-20, "attack") } },
    cells = cells, ring = r, current = cells[#cells].cframe,
  }
  local hl = TM.highlight(st)
  local n = 0
  for _ in pairs(hl) do n = n + 1 end
  eq(n, 1, "ONE tick is marked -- marking every surviving mark is a treatment "
           .. "applied to all of them, which is a treatment applied to none")
  ok(hl[-5] == true, "and it is the cursor's tick")

  eq(next(TM.highlight(nil)), nil, "no build, no marks -- not a stale one")
  eq(next(TM.highlight{ marks = {}, cursor = {} }), nil, "no cursor, no marks")
end)

-- ---------------------------------------------------------------------
-- the text
-- ---------------------------------------------------------------------

H.test("tape-marks: every_string_fits_the_readout_caps", function()
  local cells = cells_1to1(30)
  local r = ring((table.unpack or unpack)(frames_of(cells)))

  -- THE WIDEST ROW THIS MODULE CAN PRODUCE: every kind, both seats, on one
  -- tick -- ten events -- plus the longest verdict.
  local evs = {}
  for _, k in ipairs(TM.KIND_ORDER) do evs[#evs + 1] = ev(-9999, k) end
  local st = TM.build{
    events = { [0] = evs, [1] = evs },
    cells = cells, ring = r, current = cells[#cells].cframe,
  }
  st.key = "LEFT CONTROL or alt+5"
  st.last_jump = { ok = false,
                   message = "no reachable transition further back (99 unstamped)" }

  local rows = TM.rows(st)
  ok(#rows > 0, "there are rows to check -- an empty sweep passes vacuously")
  for _, row in ipairs(rows) do
    ok(#tostring(row.label) <= TM.LABEL_MAX,
       ("label %q is %d bytes, over %d"):format(row.label, #tostring(row.label),
                                                TM.LABEL_MAX))
    ok(#tostring(row.value) <= TM.VALUE_MAX,
       ("value %q is %d bytes, over %d"):format(row.value, #tostring(row.value),
                                                TM.VALUE_MAX))
    ok(#tostring(row.group) <= 32, "group fits the binding's 32-byte cap")
    ok(row.kind == "info" or row.kind == "good" or row.kind == "warn"
       or row.kind == "bad",
       ("kind %q is not one publishreadout accepts -- an unrecognised name is "
        .. "an error there, not a silent info"):format(tostring(row.kind)))
  end
end)

H.test("tape-marks: a_truncated_value_says_it_is_truncated", function()
  local evs = {}
  for _, k in ipairs(TM.KIND_ORDER) do evs[#evs + 1] = { kind = k, player = 0 } end
  for _, k in ipairs(TM.KIND_ORDER) do evs[#evs + 1] = { kind = k, player = 1 } end
  local v = TM.mark_value{ at = -1, events = evs, state = Scrub.STATE.landable }
  ok(#v <= TM.VALUE_MAX, "it fits")
  ok(v:find("%+%d"), "and it says how many events it could not print -- a cut "
                     .. "list with no count reads as a complete one")
  ok(v:find("landable"), "the verdict is never the thing dropped: it is the "
                         .. "half that says whether the row is actionable")
end)

H.test("tape-marks: the_row_cap_is_announced_not_silent", function()
  local cells = cells_1to1(120)
  local r = ring((table.unpack or unpack)(frames_of(cells)))
  local evs = {}
  for i = 1, TM.MAX_ROWS + 7 do evs[#evs + 1] = ev(-i, "hit") end
  local st = TM.build{ events = { [0] = evs }, cells = cells, ring = r }
  local rows = TM.rows(st)

  local said = false
  for _, row in ipairs(rows) do
    if tostring(row.value):find("older transition") then said = true end
  end
  ok(said, "a list showing 12 of 19 must say so -- the panel's own dropped "
           .. "banner cannot report rows this module never sent")
end)

H.test("tape-marks: the_two_empties_are_worded_differently", function()
  local a = TM.rows{ marks = {}, total = 0, tally = {} }
  local b = TM.rows{ marks = {}, total = 6, tally = {}, hidden_marks = 6 }
  local function joined(rows)
    local t = {}
    for _, r in ipairs(rows) do t[#t + 1] = r.value end
    return table.concat(t, " | ")
  end
  ok(joined(a):find("no transitions recorded"),
     "nothing has happened -- answered by playing")
  ok(joined(b):find("hidden by the lane filter"),
     "everything is switched off -- answered by unchecking a box. One sentence "
     .. "for both sends the reader to the wrong fix five times out of six")
end)

H.test("tape-marks: the_cursor_row_is_marked_in_the_list", function()
  local cells = cells_1to1(30)
  local r = ring((table.unpack or unpack)(frames_of(cells)))
  local st = TM.build{
    events = { [0] = { ev(-5, "hit"), ev(-20, "attack") } },
    cells = cells, ring = r, current = cells[#cells].cframe,
  }
  local marked = 0
  for _, row in ipairs(TM.rows(st)) do
    if tostring(row.label):sub(1, 1) == ">" then marked = marked + 1 end
  end
  eq(marked, 1, "exactly one row carries the cursor marker")
end)

H.test("tape-marks: an_unreachable_row_is_visibly_distinct", function()
  local cells = cells_1to1(30)
  local held = {}
  for i = 21, 30 do held[#held + 1] = cells[i].cframe end
  local r = ring((table.unpack or unpack)(held))
  local st = TM.build{
    events = { [0] = { ev(-2, "hit"), ev(-15, "attack"), ev(-90, "downed") } },
    cells = cells, ring = r,
  }
  local kinds = {}
  for _, row in ipairs(TM.rows(st)) do
    if tostring(row.label):find("t%-") then kinds[#kinds + 1] = row.kind end
  end
  -- Newest first on screen: landable, gone, unknown.
  eq(kinds[1], "good", "a jumpable row is good")
  eq(kinds[2], "bad", "a row the ring dropped is bad")
  eq(kinds[3], "info", "a row with no stamp is info -- the tape's memory "
                       .. "running out is not a fault, and it must not read "
                       .. "as one; what it must NOT be is the same as good")
  ok(kinds[1] ~= kinds[2] and kinds[2] ~= kinds[3] and kinds[1] ~= kinds[3],
     "all three verdicts are distinguishable on the tab")
end)

H.test("tape-marks: the_key_row_never_invents_a_key", function()
  local st = { marks = {}, total = 0, tally = {} }
  local rows = TM.rows(st)   -- no `key`
  local found
  for _, r in ipairs(rows) do if r.label == "JUMP" then found = r end end
  -- The empty-list branch returns early, so ask a populated one.
  local cells = cells_1to1(10)
  local r2 = ring((table.unpack or unpack)(frames_of(cells)))
  local st2 = TM.build{ events = { [0] = { ev(-2, "hit") } }, cells = cells, ring = r2 }
  for _, row in ipairs(TM.rows(st2)) do if row.label == "JUMP" then found = row end end
  ok(found ~= nil, "there is a JUMP row")
  ok(tostring(found.value):find("no key reaches"),
     "with no binding it says so rather than instructing the user to press a "
     .. "key that does not exist")
  eq(found.kind, "warn", "and it is not dressed as working")

  st2.key = "alt+5"
  for _, row in ipairs(TM.rows(st2)) do if row.label == "JUMP" then found = row end end
  ok(tostring(found.value):find("alt%+5"), "given one, it names it")
end)

H.test("tape-marks: at_text_is_fixed_width", function()
  eq(#TM.at_text(-1), #TM.at_text(-9999),
     "the column cannot move while it is being read")
  eq(TM.at_text(-42), "t-0042", "")
  eq(TM.at_text(0), "t-0000", "")
end)

-- ---------------------------------------------------------------------
-- THE JOIN TO THE TAPE -- the half that had no coverage at all
-- ---------------------------------------------------------------------
--
-- These live HERE and not in `phase_strip_spec` for a contention reason rather
-- than a design one: scripts/ui/phase-strip.lua and its spec are another
-- session's live edit today, and CLAUDE.md's rule for a contended file is to
-- put the bulk somewhere nobody else is typing. The seam is one optional
-- argument, so it is re-appliable by hand if it ever does collide.
--
-- WHAT THEY PROTECT. `TapeMarks.highlight` producing a perfectly correct set is
-- worth nothing if `layout` drops it on the floor, and a highlight that never
-- reaches the tape looks exactly like a highlight nobody selected. That is the
-- same shape of gap `scrub_spec`'s `scrub_reaches_the_strip` was written to
-- close for the reachability verdicts.

local PhaseStrip = require("scripts.ui.phase-strip")

-- The minimum `layout` needs to emit an event: no publication, no lanes, just
-- the past and the events, which is exactly what a scrubbed tape has.
local function laid_out(events, marked, filters)
  return PhaseStrip.layout(nil,
                           filters or { hide = {}, hide_empty = true },
                           {}, events, nil, marked)
end

H.test("tape-marks: the_highlight_reaches_the_tape", function()
  local g = laid_out({ { at = -5, kind = "hit" }, { at = -20, kind = "attack" } },
                     { [-5] = true })
  ok(g ~= nil, "there is a layout")
  eq(#g.events, 2, "both events are drawn")

  local by_at = {}
  for _, e in ipairs(g.events) do by_at[e.at] = e end
  eq(by_at[-5].marked, true, "the marked tick is marked")
  eq(by_at[-20].marked, false,
     "and the other one is NOT -- `marked` on every event is a treatment "
     .. "applied to all of them, which is a treatment applied to none")
end)

H.test("tape-marks: no_marks_set_leaves_every_event_unmarked", function()
  -- The five-argument callers -- four probes and every offline caller -- must
  -- keep working, and must not start drawing marks they never asked for.
  local g = PhaseStrip.layout(nil, { hide = {}, hide_empty = true }, {},
                              { { at = -5, kind = "hit" } }, nil)
  eq(#g.events, 1, "")
  eq(g.events[1].marked, false, "absent means unmarked, not nil-and-truthy-later")
end)

H.test("tape-marks: a_mark_on_a_hidden_kind_cannot_survive_its_event", function()
  -- The list computes its cursor over the FILTERED marks, so this pairing
  -- should be unreachable in practice. Asserted anyway: if it ever happens, the
  -- mark must go with the event rather than float on a tick with nothing under
  -- it, which would draw a tick above an empty cell.
  local g = laid_out({ { at = -5, kind = "hit" } }, { [-5] = true },
                     { hide = { hit = true }, hide_empty = true })
  eq(g, nil, "the only event was hidden, so there is nothing to draw at all")
end)
