--[[
  Guards scripts/state/wakeup-model.lua.

  Unit tests with literals, deliberately: "a defender who has just landed from
  the bounce with a 9-tick down-timer and a roll armed" is a state you cannot
  reliably produce by playing, and it is exactly the state the model has to get
  right.

  The numbers this pins are not invented for the test. They come from a live
  measurement -- but NOT the one they used to come from, and the difference is
  the point.

  ORIGINALLY (2026-08-02, verify_roll_timeline.lua, 23 checks over 3 rollouts):

      no roll   landing -> actionable   36 ticks  = 10 down + 1 + 25 getup
      roll away                         55 ticks  =  9 down + 2 + 24 + 20

  That probe sampled once per DRAWN FRAME and stopped at the end of the recovery
  ANIMATION. Both are wrong by a tick each, in the same direction, and neither
  shows up as a total that looks odd.

  NOW (2026-08-03, verify_actionable_total.lua) the same spans are measured on
  the TICK clock, and the boundary is the machine handing back -- MOVE_SUBSTATE
  leaving 10 -- which is a thing the game does rather than a thing the probe
  decides. In the same recording it also checks the model's claim at EVERY tick
  against `finish - i`, an oracle taken from the recording and not from the
  model:

      morrigan roll    45 exact claims, 0 wrong    machine 48 ticks
      morrigan getup   26 exact claims, 0 wrong    machine 28
      zabel roll       36 exact claims, 0 wrong    machine 39
      bulleta roll     29 exact claims, 0 wrong    machine 29 + 5 recovery

  Under that measurement the totals here are 38 and 57, not 36 and 55: the
  recovery and get-up each own an exit tick, and the machine spends one more
  tick handing back. Both numbers are `down timer + the measured machine`
  (9 + 48 = 57, 10 + 28 = 38), so nothing here is fitted.

  A t0-only check let this hide: the old spec asserted the total at the first
  tick and never at the 45 that follow, where 45 of 45 were wrong.

  So this file is a regression test against a live measurement, not against the
  model's own arithmetic -- and where a case below computes its expectation from
  the same table the model reads, that is a bug in the spec, not a feature.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local M = require("scripts.state.wakeup-model")
local Rom = require("scripts.state.wakeup-rom")

local MORRIGAN = 5

-- The observed tick, as scripts/state/observers.lua produces it.
local function landed(over)
  local s = { char = MORRIGAN, substate = 4, landed = 8, air = 0,
              hit_type = 73, kd_type = 0, timer = 10, roll_dir = 0 }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end

local function kinds(m)
  local out = {}
  for _, l in ipairs(m.lanes) do out[l.kind] = l end
  return out
end

-- ---------------------------------------------------------------------
-- Against the live measurement
-- ---------------------------------------------------------------------

H.test("wakeup: no-roll predicts the measured 38 ticks to actionable", function()
  -- 10 down + 1 dispatch + 26 get-up phase + 1 trailing. The get-up PHASE, not
  -- its animation block: 25 + the exit tick.
  local m = M.lanes(landed())
  eq(m.actionable.frames, 38)
  ok(m.actionable.exact, "the down-timer is counting, so the claim is exact")
end)

H.test("wakeup: rolling predicts the measured 57 ticks to actionable", function()
  -- 9 down + 2 dispatch + 24 slide + 21 recovery phase + 1 trailing, and the
  -- measured machine from the first downed tick is 48 -- so 9 + 48.
  local m = M.lanes(landed({ timer = 9, roll_dir = 0xFF }))
  eq(m.actionable.frames, 57)
  ok(m.actionable.exact)
end)

H.test("wakeup: toward and away take the same time", function()
  -- The ROM branches differ only in animation id and the sign of X velocity,
  -- so a model that produced different totals would be modelling noise. The
  -- live 55/56 split is the instrument, not the game.
  local away = M.lanes(landed({ timer = 9, roll_dir = 0xFF }))
  local toward = M.lanes(landed({ timer = 9, roll_dir = 0x01 }))
  eq(away.actionable.frames, toward.actionable.frames)
end)

H.test("wakeup: rolling costs more than not rolling", function()
  -- The wiki's "you are on the ground longer", as a number.
  local no_roll = M.lanes(landed()).actionable.frames
  local roll = M.lanes(landed({ timer = 9, roll_dir = 0xFF })).actionable.frames
  ok(roll > no_roll, "rolling keeps you down longer (" .. roll .. " vs " .. no_roll .. ")")
  eq(roll - no_roll, 19)
end)

-- ---------------------------------------------------------------------
-- Rule 1: lanes are concurrent, never summed
-- ---------------------------------------------------------------------

H.test("wakeup: span is the EXTENT, and lengths are never blindly summed", function()
  -- THIS SPEC USED TO ASSERT `span == the longest lane` AND `span < the sum`.
  -- Both were true only because every lane started at 0, and both became wrong
  -- the moment segments carried offsets: the wakeup chain is a SEQUENCE, so its
  -- extent is 55 while its lengths total 53 -- the difference is the dispatch
  -- ticks between phases, which are real time that belongs to no lane.
  --
  -- Rule 1 is not weakened. Its content is "do not add windows that overlap",
  -- and it was written for the BLOCK machine, where hit-freeze, block-stun and
  -- the pushback curve genuinely run together -- summing those overstated
  -- time-to-actionable by up to +7. That machine lives in C++
  -- (vsav_timeline_model.cpp) and keeps its own guard. This model has no
  -- overlapping windows to add, so the honest invariant here is the extent.
  local m = M.lanes(landed({ timer = 9, roll_dir = 0xFF }))
  ok(#m.lanes >= 2, "there are several lanes to confuse")

  local ends, total = 0, 0
  for _, l in ipairs(m.lanes) do
    total = total + (l.frames or 0)
    if l.frames then
      local e = (l.start or 0) + l.frames
      if e > ends then ends = e end
    end
  end
  eq(m.span, ends, "span is where the last segment ends")
  ok(m.span ~= total,
     ("and it is not the naive sum of lengths (%d vs %d)"):format(m.span, total))

  -- The guard that still bites: nothing may be counted twice. Overlapping
  -- segments must collapse into the extent rather than accumulate.
  for _, l in ipairs(m.lanes) do
    if l.frames then
      ok((l.start or 0) + l.frames <= m.span,
         ("lane '%s' fits inside the span"):format(l.label))
    end
  end
end)

-- ---------------------------------------------------------------------
-- Rule 2: exact or pending, never a number invented to look precise
-- ---------------------------------------------------------------------

H.test("wakeup: airborne makes no exact claim", function()
  -- AIR_STATE spans launch AND bounce, so how far in this tick sits is not
  -- knowable from one sample. The lane carries the total; the claim stays open.
  local m = M.lanes(landed({ air = 0xFF, timer = 0 }))
  eq(m.phase, "airborne")
  eq(m.actionable.frames, nil)
  ok(not m.actionable.exact)
  local k = kinds(m)
  ok(k.airborne ~= nil, "an airborne lane is projected")
  -- NO figure, deliberately. The ROM integration predicts launch 34 + bounce
  -- 11; a per-tick recording of kd_type 0 shows arcs of 45 and 11. The bounce
  -- matches, the launch does not, and the earlier "45, delta 0" was a false
  -- confirmation -- 34 + 11 coincidentally equalled the launch arc's true
  -- length, and only per-tick sampling separated the two arcs.
  eq(k.airborne.frames, nil)
  ok(k.airborne.pending, "and it is marked pending")
end)

H.test("wakeup: the airborne ARC is exact while the hit-freeze is counting",
function()
  -- Measured, record_animation_roll-bulleta.ndjson, KNOCKDOWN_TYPE 0. The
  -- first AIR_STATE run is 45 ticks and decomposes against an observable:
  -- HITFREEZE counts 11 -> 0 over 12 ticks with Y_POS not moving at all, then
  -- the launch flies. The landing tick is 213; at tick 168 freeze reads 11 and
  -- 45 ticks remain, and freeze + launch held for every one of the twelve.
  --
  -- IT IS THE LANE THAT CARRIES 45, NOT `actionable`. `[CORRECTED 2026-08-06]`
  -- This test used to assert `m.actionable.frames == 45, exact`. That was an
  -- instrument answering a different question from the one in its name: 45 is
  -- where the launch ARC ends, and `actionable` means "ticks until this player
  -- can act". Landing from the launch leads to a bounce, then the down-timer,
  -- then the whole downed machine -- in wakeup_detail-morrigan-roll.ndjson the
  -- airborne run starts at row 39 and the machine does not hand back until past
  -- row 156, so the true figure is around 117. The strip rendered the 45 as
  -- "P1 45", which reads as *free in 45*.
  local m = M.lanes(landed({ air = 0xFF, timer = 0, freeze = 11 }))
  local k = kinds(m)
  eq(k.airborne.frames, 11 + Rom.AIRBORNE[0].launch)
  eq(k.airborne.frames, 45, "which is the measured 45")
  ok(k.airborne.exact, "the ARC length is exact")
  eq(m.actionable.frames, nil, "but no time-to-actionable claim is made")
  ok(not m.actionable.exact)
end)

H.test("wakeup: airborne goes pending once the freeze reaches 0", function()
  -- freeze == 0 cannot distinguish the last frozen tick from the first flying
  -- one -- both read 0 -- and they differ by the whole launch. So the claim
  -- stops exactly where it stops being knowable. Rule 2.
  local m = M.lanes(landed({ air = 0xFF, timer = 0, freeze = 0 }))
  eq(m.actionable.frames, nil)
  ok(not m.actionable.exact)
end)

H.test("wakeup: the launch and the bounce are never summed", function()
  -- The retracted claim, pinned so it cannot come back: 34 + 11 = 45 matched a
  -- measured 45 and was reported "delta 0". The 45 was freeze + flight, not
  -- launch + bounce. Equal numbers, unrelated decompositions.
  local a = Rom.AIRBORNE[0]
  eq(a.launch, 34)
  eq(a.bounce, 11)
  -- At freeze 11 the two decompositions give the SAME number, which is why the
  -- original result looked confirmed. No assertion on that value can tell them
  -- apart. Vary the freeze instead: a model that sums would still say 45.
  -- Read off the LANE, which is where the arc length lives now -- see the
  -- correction above. A model that summed launch + bounce would answer 45 for
  -- every one of these instead of tracking the freeze down.
  local function arc(f)
    return kinds(M.lanes(landed({ air = 0xFF, timer = 0, freeze = f }))).airborne.frames
  end
  eq(arc(11), 45)
  eq(arc(5), 39)
  eq(arc(1), 35)
end)

H.test("wakeup: the mid-slide countdown reaches ACTIONABLE, not the animation", function()
  -- Phase 6 is the one place inside a roll where the remaining time is known:
  -- +0x26 is the slide's own countdown.
  --
  -- This asserted `7 + roll_recovery_away.ticks` and so could not fail for the
  -- reason it needed to: the expectation was the model's own arithmetic spelled
  -- out again, so both sides moved together. Measured per tick against the
  -- recording (verify_actionable_total.lua), the claim was short by two at
  -- EVERY tick of the slide -- 45 of 45 wrong, first seen as "claimed 44,
  -- truth 46".
  --
  -- What the slide is followed by is the recovery PHASE (its animation block
  -- plus the exit tick) and then the trailing tick, so:
  --
  --     slide left 7  +  recovery phase 21  +  trailing 1  =  29
  --
  -- The terms are literal here on purpose. A figure derived from the same table
  -- the model reads is not an oracle.
  local m = M.lanes({ char = MORRIGAN, substate = 10, landed = 6,
                      roll_dir = 0xFF, timer = 7 })
  eq(m.actionable.frames, 29)
  ok(m.actionable.exact)

  -- And the recovery's block really is 20, so the 21 above is the block plus
  -- the exit tick and not a tuned constant.
  eq(M.decoded_for(MORRIGAN).anims.roll_recovery_away.ticks, 20)
end)

H.test("wakeup: a stopped timer offers no figure", function()
  local m = M.lanes(landed({ timer = 0 }))
  eq(m.actionable.frames, nil)
  ok(not m.actionable.exact)
end)

-- ---------------------------------------------------------------------
-- Rule 3: an unknown input projects nothing
-- ---------------------------------------------------------------------

H.test("wakeup: a neutral player projects no lanes at all", function()
  local m = M.lanes({ char = MORRIGAN, substate = 0, landed = 0 })
  eq(#m.lanes, 0)
  eq(m.actionable, nil)
  eq(m.phase, "none")
end)

H.test("wakeup: a blocking player is not a knockdown", function()
  -- MOVE_SUBSTATE 2 is the block machine. Projecting knockdown lanes for it
  -- is precisely the confusion this model exists to end.
  local m = M.lanes({ char = MORRIGAN, substate = 2, landed = 2, timer = 9 })
  eq(#m.lanes, 0)
  eq(m.actionable, nil)
end)

H.test("wakeup: an unknown knockdown type projects no airborne lane", function()
  local m = M.lanes(landed({ air = 0xFF, kd_type = 999 }))
  eq(#m.lanes, 0)
end)

H.test("wakeup: an empty input projects nothing", function()
  local m = M.lanes({})
  eq(#m.lanes, 0)
  eq(m.actionable, nil)
end)

-- ---------------------------------------------------------------------
-- Segments: a sequence chains, concurrent windows share a start
-- ---------------------------------------------------------------------

H.test("wakeup: the wakeup chain is SEQUENTIAL, and says so", function()
  -- The panel draws every lane from the same left edge, so a chain carrying
  -- only lengths rendered as three things happening at once. down 9, slide 24
  -- and recovery 16 are one after another; the honest total is 49, and the
  -- longest bar is 24.
  local m = M.lanes(landed({ timer = 9, roll_dir = 0xFF }))
  local k = kinds(m)
  ok(k.downtime and k.roll_slide and k.roll_recovery, "all three lanes present")

  eq(k.downtime.start, 0, "the down-time is what is running NOW")
  ok(k.roll_slide.start > 0, "the slide has not started yet")
  ok(k.roll_recovery.start > k.roll_slide.start,
     "and the recovery starts after the slide")

  -- Each segment begins where the previous ends, with the dispatch ticks in
  -- between -- the same terms the actionable total is built from, so the
  -- offsets cannot drift away from the number beside them.
  eq(k.roll_recovery.start, k.roll_slide.start + k.roll_slide.frames,
     "recovery starts exactly where the slide ends")
  -- ...plus the trailing tick, which belongs to no segment. Same shape as the
  -- dispatch ticks between phases: real time nothing draws. Asserting equality
  -- here is what would quietly push the trailing tick back out of the total.
  eq(m.actionable.frames, k.roll_recovery.start + k.roll_recovery.frames + 1,
     "and actionable is one tick past where the LAST segment ends")
end)

H.test("wakeup: span is the extent, not the longest lane", function()
  -- With every lane at start 0 these are the same number, which is how the old
  -- form survived. A 49-tick chain must not report a span of 24.
  local m = M.lanes(landed({ timer = 9, roll_dir = 0xFF }))
  local longest = 0
  for _, l in ipairs(m.lanes) do
    if l.frames and l.frames > longest then longest = l.frames end
  end
  ok(m.span > longest,
     ("span %d exceeds the longest lane %d"):format(m.span, longest))
  eq(m.span + 1, m.actionable.frames,
     "the extent is the last segment's end; actionable is one tick later")
end)

H.test("wakeup: before the slide, the chain is PROJECTED rather than withheld", function()
  -- This used to assert the recovery's start defaulted to 0 here, on the
  -- grounds that nothing was knowable before the slide was armed. That was too
  -- pessimistic and it cost four ticks: the waits ahead are one tick each
  -- (measured across the cast) and the slide's length is a ROM constant, so the
  -- offset is arithmetic, not a guess.
  --
  -- Measured for Morrigan: the downed machine runs 48 ticks from LANDED_STATE 0
  -- -- wait 1, wait 1, slide 24, recovery 21, trailing 1 -- against a
  -- projection that said 44.
  local m = M.lanes({ char = MORRIGAN, substate = 10, landed = 0,
                      roll_dir = 0xFF, timer = 0 })
  local k = kinds(m)
  ok(k.roll_slide and k.roll_recovery, "both segments are projected")

  eq(k.roll_slide.start, 2, "two one-tick waits before the slide (phase 0, then 4)")
  eq(k.roll_recovery.start, 2 + k.roll_slide.frames,
     "the recovery follows the slide")
  eq(k.roll_recovery.frames, 21,
     "and its length is the PHASE, block 20 plus the exit tick")

  -- Still pending: these are projections of a phase that has not begun, and
  -- `pending` is what says so. A figure being computable does not make it
  -- observed.
  ok(k.roll_slide.pending and k.roll_recovery.pending,
     "both remain pending -- projected, not observed")

  eq(m.actionable.frames, 48, "and the total matches the measured machine")
  ok(not m.actionable.exact, "while still not claiming to be exact")
end)

H.test("wakeup: a start that really is unknowable stays 0", function()
  -- The case the previous spec was reaching for, kept where it genuinely
  -- holds: in the down-time branch with the countdown stopped there is no
  -- anchor to measure an offset from, so no offset is claimed.
  local m = M.lanes(landed({ timer = 0, roll_dir = 0xFF }))
  local k = kinds(m)
  if k.roll_slide then
    ok(k.roll_slide.pending, "the slide is pending")
    eq(k.roll_slide.start, 0, "and its start is not invented")
  end
end)

-- ---------------------------------------------------------------------
-- Rule 4: an undecoded handler withholds the figure
-- ---------------------------------------------------------------------

H.test("wakeup: Morrigan's handler is the decoded one", function()
  local dec, handler = M.decoded_for(MORRIGAN)
  eq(handler, 0x039112)
  ok(dec ~= nil, "and it has a decoded record")
  eq(dec.slide, 24)
end)

H.test("wakeup: every real character now decodes, with its OWN slide", function()
  -- All eleven handlers are decoded now, so the old form of this test -- "every
  -- handler that is not Morrigan's withholds" -- had nothing left to iterate
  -- and passed on an empty set. It is replaced by its opposite, which is the
  -- claim that actually needs guarding: each character resolves, and resolves
  -- to a slide of its own rather than to whichever one was decoded first.
  local seen = {}
  for id = 0, 15 do
    if id ~= 11 then                      -- 11 is Random Select, not a fighter
      local dec, handler = M.decoded_for(id)
      ok(dec ~= nil, "id " .. id .. " has a decoded record")
      ok(dec and dec.slide ~= nil, "id " .. id .. " has a slide")
      seen[id] = dec and dec.slide
      ok(handler ~= nil, "id " .. id .. " dispatches somewhere")
    end
  end
  -- Zabel and Aulbath share handler 0x024EA4 and MUST NOT share a number: the
  -- animation kind's slide is the length of that character's own roll block.
  eq(seen[4], 20, "Zabel slides 20")
  eq(seen[9], 24, "Aulbath, on the same handler, slides 24")
  eq(seen[8], 28, "Bishamon's hop is 28")
end)

H.test("wakeup: rule 4 still withholds when a record is missing", function()
  -- Rule 4 is the reason nothing here has been published wrong, and it must
  -- stay tested even though no shipping character exercises it any more. So
  -- the missing record is SYNTHETIC: drop Morrigan's entry, confirm the model
  -- says "cannot say" rather than reaching for someone else's numbers.
  --
  -- Restored BEFORE any assertion -- the assert helpers raise, so a stub put
  -- back afterwards leaks into every later spec.
  local handler = M.handler_for(MORRIGAN)
  local saved = Rom.DECODED[handler]
  Rom.DECODED[handler] = nil
  local dec = M.decoded_for(MORRIGAN)
  local m = M.lanes(landed({ char = MORRIGAN }))
  local k = kinds(m)
  Rom.DECODED[handler] = saved

  ok(dec == nil, "a missing record decodes to nil, not to a default")
  ok(not m.handler_known, "and the model reports handler_known = false")
  eq(m.actionable.frames, nil, "no total is offered")
  -- The tables at 0x028BE0/C40/CA0 are SHARED, not per-character, so the
  -- down-time lane is legitimate even when what follows it is not. Withholding
  -- everything would be as wrong as assuming everything.
  ok(k.downtime ~= nil, "but the shared down-time lane is still projected")
  eq(k.downtime.frames, 10)
end)

H.test("wakeup: an alias id inherits through a jmp trampoline", function()
  -- CORRECTS an earlier version of this spec, which asserted that 24 inherits
  -- NOTHING because 0x053CC0 was "a twelfth handler no base slot uses". It is
  -- not a handler at all: it is one instruction, `jmp 0x042F2E`, into
  -- Bishamon's. Slot 24 is Oboro/Shadow Bishamon and its roll IS Bishamon's.
  --
  -- Read literally, the pointer matches nothing and that character withholds
  -- every figure forever -- a wrong answer that looks like caution.
  local dec21 = M.decoded_for(21)          -- 0x15 -> Morrigan, direct
  ok(dec21 ~= nil, "21 inherits Morrigan's record")
  eq(dec21 and dec21.slide, 24)

  local dec24, h24 = M.decoded_for(24)     -- 0x18 -> thunk -> Bishamon
  ok(dec24 ~= nil, "24 resolves through the trampoline")
  eq(dec24 and dec24.slide, 28, "and gets Bishamon's 28-tick hop")
  eq(dec24 and dec24.kind, "physics")
  ok(h24 ~= M.handler_for(8),
     "while still reporting the pointer the game actually dispatches to")
  eq(Rom.THUNKS[h24], M.handler_for(8), "which the THUNKS table maps across")
end)

H.test("wakeup: an alias whose base is not a fighter still inherits nothing", function()
  -- The property the previous spec was reaching for, kept with a case that
  -- genuinely holds: 27 (0x1B) aliases slot 11, Random Select, which is a
  -- select-screen entry rather than a character and has no record to inherit.
  ok(M.decoded_for(11) == nil, "11 is Random Select, not a fighter")
  ok(M.decoded_for(27) == nil, "so 27 inherits nothing")
end)

-- ---------------------------------------------------------------------
-- The generated tables agree with what was measured live
-- ---------------------------------------------------------------------

H.test("wakeup: the ROM tables carry the measured constants", function()
  local d = M.decoded_for(MORRIGAN)
  eq(d.slide, 24)
  eq(d.anims.getup.ticks, 25)
  -- Recovery is DIRECTIONAL now (roll id + 1: 0x46 toward, 0x48 away). They
  -- agree for Morrigan, and three characters they do not agree for are pinned
  -- below -- that disagreement is why one value would not do.
  eq(d.anims.roll_recovery_toward.ticks, 20)
  eq(d.anims.roll_recovery_away.ticks, 20)
  eq(d.anims.roll_toward.ticks, 9)
  eq(d.anims.roll_away.ticks, 9)
  eq(Rom.AIRBORNE[0].launch, 34)
  eq(Rom.AIRBORNE[0].bounce, 11)
  eq(Rom.DOWNTIME.no_roll[73 + 1], 10)
  eq(Rom.DOWNTIME.roll_a[73 + 1], 9)
end)
