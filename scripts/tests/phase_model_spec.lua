--[[
  Spec for scripts/state/phase-model.lua.

  The attack block below is Demitri's 5HP far (0x12D4B2), verbatim ROM bytes,
  the same one anim_block_spec uses -- so a change that breaks the walk breaks
  both, and a change that breaks only the model is localised to the model.

  WHAT THIS SPEC IS MOSTLY ABOUT is the WITHHOLDING. Producing lanes when a
  move is happening is the easy half and a broken model would still do it. The
  cases that earn their keep are the ones where the honest answer is "no
  figure": a neutral player, a defender's post-curve gap, an unreadable block,
  and an attacker's actionable moment whose offset is still [OPEN].
]]

local H          = require("harness")
local PhaseModel = require("scripts.state.phase-model")

local function rom(base, frames)
  local mem = {}
  for i, f in ipairs(frames) do
    local at = base + (i - 1) * 0x18
    mem[at + 0x00] = f.dur
    mem[at + 0x01] = f.flags or 0
    mem[at + 0x0A] = f.slot or 0
  end
  return function(a) return mem[a] or 0 end
end

-- Demitri 5HP far: 8 startup / 3 active (box 0x07) / 24 recovery, total 35.
local D5HP = 0x12D4B2
local DEMITRI_5HP_FAR = {
  { dur = 2 }, { dur = 3 }, { dur = 3 },
  { dur = 3, slot = 0x07 },
  { dur = 10 }, { dur = 7 },
  { dur = 7, flags = 0x40 },
}
-- Cleared for the same reason `cradle()` below is -- anim_block_spec walks this
-- address too. Those two fixtures happen to agree today, so nothing is broken
-- by the leak; that is luck, and luck is what this call removes.
local function d5hp()
  require("scripts.state.anim-block").forget()
  return rom(D5HP, DEMITRI_5HP_FAR)
end

local function labels(o)
  local out = {}
  for i, l in ipairs(o.lanes) do out[i] = l.label end
  return out
end

local function by_label(o, want)
  for _, l in ipairs(o.lanes) do if l.label == want then return l end end
  return nil
end

-- ------------------------------------------------------------- rule 3 --

H.test("phase-model: a neutral player projects NOTHING", function()
  -- The control every live probe here leans on. "There were lanes during the
  -- move" is worth nothing on its own -- a model returning one fixed lane
  -- always would pass that -- so the absence has to be observable first.
  local o = PhaseModel.lanes({ attacking = 0, st2 = 0 }, d5hp())
  H.assert.eq(#o.lanes, 0, "no lanes")
  H.assert.eq(o.role, "none", "and it says why")
  H.assert.eq(o.actionable, nil, "and claims nothing")
  H.assert.eq(o.span, 0, "and occupies no axis")
end)

H.test("phase-model: a downed player is the wakeup model's, not this one's",
  function()
    -- Delegation, not re-derivation. The wakeup model answers this to the tick
    -- for all fifteen characters; a second implementation would be a second
    -- thing to keep in agreement.
    local o = PhaseModel.lanes({ substate = 10, char = 0x05 }, d5hp())
    H.assert.eq(o.role, "downed", "dispatched to the downed machine")
    -- handler_known is a wakeup-model field; its presence is the evidence that
    -- the wakeup model actually ran rather than this file faking the shape.
    H.assert.ok(o.handler_known ~= nil,
      "the returned table is the wakeup model's own")
  end)

H.test("phase-model: downed WINS over attacking and reacting", function()
  -- A downed player can read Status 1 == 0x02 too. The knockdown machines are
  -- the more specific answer and are asked first; getting this order wrong
  -- would hand a knockdown to the attack path, which reads the wrong block.
  H.assert.eq(PhaseModel.role({ substate = 4, st2 = 2, attacking = 1 }), "downed",
    "substate 4 is a knockdown whatever else is set")
  H.assert.eq(PhaseModel.role({ substate = 10, st2 = 2 }), "downed",
    "so is substate 10")
end)

-- ---------------------------------------------------------- attacking --

H.test("phase-model: an attack projects its published 8 / 3 / 24", function()
  local o = PhaseModel.lanes({ attacking = 1, anim = D5HP, anim_t = 2 }, d5hp())
  H.assert.eq(o.role, "attacking", "role")
  H.assert.same(labels(o), { "startup", "active", "recovery" },
    "three lanes, in order")

  local st = by_label(o, "startup")
  H.assert.eq(st.frames, 8, "2+3+3, the published startup (ROM column)")
  H.assert.eq(st.exact, true, "and it is a sum of the game's own durations")

  local ac = by_label(o, "active")
  H.assert.eq(ac.frames, 3, "3 active -- matches the published data EXACTLY")
  H.assert.eq(ac.start, 8, "opening after the startup, not at the left edge")

  local rc = by_label(o, "recovery")
  H.assert.eq(rc.frames, 24, "10+7+7")
  H.assert.eq(rc.start, 11, "8 + 3")

  H.assert.eq(o.span, 35, "the extent is where the LAST segment ends")
end)

H.test("phase-model: the attacker's actionable claim IS exact, and measured",
  function()
    -- `[MEASURED 2026-08-04]` This was flagged not-exact while the published
    -- +1/+2 offset was unresolved. It is a counting convention: IS_ATTACKING's
    -- own run equals block_end exactly -- 12/12, 28/28, 36/36, delta 0 -- with
    -- nothing subtracted, because that observable has no prejump in it.
    local o = PhaseModel.lanes({ attacking = 1, anim = D5HP, anim_t = 2 }, d5hp())
    -- 36, NOT the 35 the durations sum to: 5HP far ends on a 0x40 loop-back and
    -- that frame is spent for its duration PLUS ONE.
    H.assert.eq(o.actionable.frames, 36, "the tick the move ends")
    H.assert.eq(o.actionable.exact, true, "and it is now claimed exact")

    -- The lanes still sum to the duration total. Two numbers, two names --
    -- collapsing them is what broke a path in wakeup-model.lua once.
    local sum = 0
    for _, l in ipairs(o.lanes) do sum = sum + (l.frames or 0) end
    H.assert.eq(sum, 35, "while the PHASES still sum to 35")
  end)

H.test("phase-model: mid-move the countdown actually counts down", function()
  local a = PhaseModel.lanes({ attacking = 1, anim = D5HP, anim_t = 2 }, d5hp())
  local b = PhaseModel.lanes({ attacking = 1, anim = D5HP, anim_t = 1 }, d5hp())
  H.assert.eq(a.actionable.frames, 36, "at the first tick")
  H.assert.eq(b.actionable.frames, 35, "one tick later")
  H.assert.eq(by_label(b, "startup").frames, 7, "and startup shrank with it")
end)

H.test("phase-model: mid-window there is no startup lane at all", function()
  -- Sitting on the active frame. A "startup" lane here would be describing the
  -- gap to a window that has already opened.
  local o = PhaseModel.lanes(
    { attacking = 1, anim = D5HP + 3 * 0x18, anim_t = 2 }, d5hp())
  H.assert.eq(by_label(o, "startup"), nil, "no startup lane")
  H.assert.eq(by_label(o, "active").frames, 2, "2 active ticks left of 3")
  H.assert.eq(by_label(o, "active").start, 0, "and it is running NOW")
end)

H.test("phase-model: a multi-hit move numbers its windows and caps them loudly",
  function()
    -- Seven windows against a cap of five. The panel holds eight lanes per
    -- player; Morrigan's 13-hit super would want fifteen. Something has to
    -- give, and what must NOT happen is giving silently.
    local frames = { { dur = 4 } }
    for _ = 1, 7 do
      frames[#frames + 1] = { dur = 2, slot = 0x40 }
      frames[#frames + 1] = { dur = 3 }
    end
    frames[#frames + 1] = { dur = 5, flags = 0x80 }
    local o = PhaseModel.lanes(
      { attacking = 1, anim = 0x500000, anim_t = 4 }, rom(0x500000, frames))

    H.assert.eq(o.windows_dropped, 2, "seven windows, five shown, two DROPPED")
    H.assert.eq(by_label(o, "active 1/7").frames, 2,
      "and each says which of how many it is, so the cap is visible")
    H.assert.eq(by_label(o, "active 6/7"), nil, "the sixth is genuinely absent")
    -- The lane count must stay inside the binding's own cap, or the truncation
    -- happens again one layer down where nothing counts it.
    H.assert.ok(#o.lanes <= 8, "inside VSAV_MAX_LANES")
  end)

H.test("phase-model: attacking with an unreadable block says so", function()
  -- Every byte reads 0, so the walk never finds a terminator. Drawing nothing
  -- would read as NEUTRAL, which is a lie about the state; drawing a shape
  -- would be inventing one.
  local o = PhaseModel.lanes({ attacking = 1, anim = 0x600000, anim_t = 1 },
                             function() return 0 end)
  H.assert.eq(#o.lanes, 1, "one lane")
  H.assert.eq(o.lanes[1].label, "attacking", "naming the state, not a phase")
  H.assert.eq(o.lanes[1].frames, nil, "with no length")
  H.assert.eq(o.lanes[1].pending, true, "and marked pending")
  H.assert.eq(o.actionable.frames, nil, "and no figure")
end)

H.test("phase-model: off-emulator, block lanes are withheld not guessed",
  function()
    -- No read_byte at all -- a caller reducing a recording rather than running
    -- live. The model must degrade to "cannot say", not to a default.
    local o = PhaseModel.lanes({ attacking = 1, anim = D5HP, anim_t = 2 })
    H.assert.eq(o.lanes[1].frames, nil, "no length invented without a reader")
    H.assert.eq(o.actionable.frames, nil, "and no total")
  end)

-- ----------------------------------------------------------- reacting --

-- WALKING is the state where the pushback curve is actually advancing. The
-- dispatch chain that reaches the one instruction advancing the index
-- (0x027E06) requires all four of these, so a fixture must carry them or the
-- gate is correctly false and every figure is withheld.
local function stunned(over)
  local t = { st2 = 2, status2 = 2, substate = 2, landed = 2, strength = 2 }
  for k, v in pairs(over or {}) do t[k] = v end
  return t
end

H.test("phase-model: the pushback remainder is a derivation, not an estimate",
  function()
    -- Strength 2's curve is 20 frames (move-data.lua, cut at the first
    -- negative byte -- the game's own `bmi`). PUSHBACK_TIMER ASCENDS, so the
    -- remainder is length minus index.
    H.assert.eq(PhaseModel.pushback_remaining(stunned{ pushback = 0 }), 20,
      "at the start of the curve, all of it is ahead")
    H.assert.eq(PhaseModel.pushback_remaining(stunned{ pushback = 13 }), 7,
      "20 - 13")
    -- EXHAUSTION IS 0, NOT nil, and the distinction is the whole of Phase 30:
    -- the defender is actionable EXACTLY when the curve runs out, so at index
    -- == length they are free on this tick. Returning nil there collapses
    -- "free now" into "cannot say", and a live run caught it as one walking
    -- tick of twenty disagreeing.
    H.assert.eq(PhaseModel.pushback_remaining(stunned{ pushback = 20 }), 0,
      "index == length: free NOW, and 0 says so")
    H.assert.eq(PhaseModel.pushback_remaining(stunned{ pushback = 25 }), nil,
      "past the end entirely is 'cannot say', which is a different thing")
  end)

H.test("phase-model: a zero-length pushback lane is not DRAWN, but is claimed",
  function()
    -- 0 is banned as a lane length everywhere in this model, because a
    -- zero-width bar reads as "free next tick" when the truth is "free now".
    -- That rule is about lanes; it is not a reason to withhold the count.
    local o = PhaseModel.lanes(stunned{ pushback = 20 })
    H.assert.eq(by_label(o, "pushback"), nil, "no zero-length bar")
    H.assert.eq(o.actionable.frames, 0, "but the claim is made: free now")
    H.assert.eq(o.actionable.exact, true, "and it is exact")
  end)

H.test("phase-model: reading the pushback index as a COUNTDOWN is the bug",
  function()
    -- It ascends. A model treating it as ticks-remaining would report a number
    -- that GROWS as the curve runs out.
    local early = PhaseModel.pushback_remaining(stunned{ pushback = 2 })
    local late  = PhaseModel.pushback_remaining(stunned{ pushback = 17 })
    H.assert.ok(early > late, "the remainder must shrink as the index rises")
  end)

H.test("phase-model: a PINNED index reports nothing, however inviting it looks",
  function()
    -- THE DEFECT THIS GATE EXISTS FOR. Before the walk starts the index sits at
    -- 0, so `#curve - index` returns the full curve length -- not an estimate of
    -- the answer, a different number that looks like one. Phase 31 measured the
    -- overstatement at up to +7, always making the defender look more helpless
    -- than they are.
    --
    -- Status 2 is held at 0 by 0x0243E4 while HITFREEZE_TIMER counts down.
    local pinned = stunned{ pushback = 0, status2 = 0 }
    H.assert.eq(PhaseModel.pushback_remaining(pinned), nil,
      "pinned: no figure, even though the arithmetic would happily give 20")
    H.assert.eq(PhaseModel.walking(pinned), false, "and it says why")
    H.assert.eq(PhaseModel.walking(stunned{ pushback = 0 }), true,
      "the same index, walking, IS scorable -- the index alone cannot tell "
      .. "these apart, which is exactly why the gate reads +0x006")
  end)

H.test("phase-model: the gate needs the whole dispatch chain", function()
  -- +0x006 is load-bearing, but the walk is only reached through all four.
  -- LANDED_STATE 0 counts as well as 2: 0x024A36 is a bare `addq.b #2, 0x7(a6)`
  -- that FALLS THROUGH into the walk body.
  H.assert.eq(PhaseModel.walking(stunned{ landed = 0 }), true, "landed 0 falls through")
  H.assert.eq(PhaseModel.walking(stunned{ landed = 4 }), false, "landed 4 does not")
  H.assert.eq(PhaseModel.walking(stunned{ substate = 8 }), true, "substate 8 reaches it")
  H.assert.eq(PhaseModel.walking(stunned{ substate = 4 }), false, "substate 4 does not")
end)

H.test("phase-model: a defender WALKING gets an exact time-to-actionable",
  function()
    -- Phase 30: "the defender becomes actionable EXACTLY when the pushback
    -- curve is exhausted." This file used to withhold that figure entirely,
    -- citing a 20/30/38-tick gap after the curve that does not exist.
    local o = PhaseModel.lanes(stunned{
      pushback = 13, blockstun = 9, anim = 0x16E37A, anim_t = 4,
    }, rom(0x16E37A, {
      { dur = 4 }, { dur = 4 }, { dur = 4 }, { dur = 4 }, { dur = 4 },
      { dur = 4, flags = 0x80 },
    }))
    H.assert.eq(o.role, "reacting", "role")
    H.assert.eq(by_label(o, "pushback").frames, 7, "exact")
    H.assert.eq(by_label(o, "blockstun").frames, 9, "exact -- a real countdown")
    H.assert.eq(by_label(o, "reaction").frames, 20, "the block's remainder")

    H.assert.eq(by_label(o, "then a gap"), nil,
      "and NO phantom gap lane -- Phase 30 deleted the thing it described")
    H.assert.eq(o.actionable.frames, 7, "time-to-actionable IS the curve")
    H.assert.eq(o.actionable.exact, true, "and it is exact")
  end)

H.test("phase-model: a defender in hit-freeze is offered a figure, NOT exact",
  function()
    -- The pinned window is not unknowable: 0x0243E4 counts HITFREEZE_TIMER down
    -- and opens the gate on the tick it hits zero, so the wait IS `freeze` and
    -- then the whole curve.
    --
    -- Flagged not-exact because the sum is UNVERIFIED: against Phase 31's log
    -- `freeze + #curve` gives 19 where the truth was 17. Right shape, wrong by
    -- two, on the doubled clock.
    local o = PhaseModel.lanes(stunned{ status2 = 0, pushback = 0, freeze = 5 })
    local pb = by_label(o, "pushback")
    H.assert.eq(pb.frames, 20, "the whole curve is still ahead")
    H.assert.eq(pb.start, 5, "and it begins when hit-freeze ends, not NOW")
    H.assert.eq(pb.pending, true, "so it is a prediction")
    H.assert.eq(o.actionable.frames, 25, "5 + 20")
    H.assert.eq(o.actionable.exact, false, "offered, and NOT claimed exact")
  end)

H.test("phase-model: pinned with no freeze reading claims nothing", function()
  -- Rule 4 still has a live path: without the freeze byte there is no honest
  -- total, and the model says so rather than falling back to the curve alone.
  local o = PhaseModel.lanes(stunned{ status2 = 0, pushback = 0 })
  H.assert.eq(o.actionable.frames, nil, "no figure")
  H.assert.eq(by_label(o, "pushback").start, 0,
    "and the lane cannot say when it begins either")
end)

H.test("phase-model: blockstun 0 is not drawn as a zero-length lane", function()
  -- 0 would render as "free next tick", which is the opposite of what an
  -- absent countdown means.
  local o = PhaseModel.lanes({ st2 = 2, strength = 2, pushback = 3,
                               blockstun = 0 })
  H.assert.eq(by_label(o, "blockstun"), nil, "absent, not zero")
end)

H.test("phase-model: a reacting player with nothing readable draws no gap",
  function()
    -- The gap lane exists to say "after all THAT, something more". With no
    -- lanes at all there is no "that", and a bare gap lane would be a claim
    -- about a state we cannot see.
    local o = PhaseModel.lanes({ st2 = 2 })
    H.assert.eq(#o.lanes, 0, "nothing known, nothing drawn")
  end)

-- -------------------------------------------------------------- rule 1 --

H.test("phase-model: span is the EXTENT, never the sum of lane lengths",
  function()
    local o = PhaseModel.lanes({ attacking = 1, anim = D5HP, anim_t = 2 }, d5hp())
    -- 8 + 3 + 24 = 35 happens to equal the extent here BECAUSE the lanes chain.
    -- The check that discriminates is a concurrent pair: two lanes both
    -- starting at 0 must take the longer, not the sum.
    H.assert.eq(o.span, 35, "chained lanes: extent == end of the last")

    local c = PhaseModel.lanes({ st2 = 2, strength = 2, pushback = 0,
                                 blockstun = 9 })
    -- pushback 20 and blockstun 9 both run from NOW.
    H.assert.eq(c.span, 20,
      "concurrent lanes take the LONGEST, not 29 -- summing them overstated "
      .. "time-to-actionable by up to +7 in the model this rule came from")
  end)

H.test("phase-model: an attacker past the last active frame is NOT silent",
  function()
    -- FOUND LIVE. verify_phase_lanes.lua measured 50 attacking ticks that
    -- published ZERO lanes: once the cursor passes the last active frame
    -- anim-block withholds `recovery` (with no window ahead there is no window
    -- to recover FROM, and it is right not to name a phase relative to
    -- something it cannot see) -- and the model then added nothing at all.
    --
    -- On screen that is indistinguishable from being free, which is the
    -- dangerous direction: the whole point of the view is knowing you are
    -- still committed.
    local o = PhaseModel.lanes(
      -- Cursor on frame 4 (0-based), well past the single active frame.
      { attacking = 1, anim = D5HP + 4 * 0x18, anim_t = 10 }, d5hp())
    H.assert.eq(#o.lanes, 1, "one lane, not zero")
    H.assert.eq(o.lanes[1].label, "recovery", "named for what it is")
    H.assert.eq(o.lanes[1].frames, 24, "10+7+7 -- everything left in the block")
    H.assert.eq(o.lanes[1].exact, true, "and it is exact")
  end)

-- ---------------------------------------------------------------------
-- Frame advantage -- Phase 21's "single highest-value thing left"
-- ---------------------------------------------------------------------

H.test("phase-model: advantage is the difference, and exact when both are",
  function()
    local atk = { actionable = { frames = 12, exact = true } }
    local def = { actionable = { frames = 20, exact = true } }
    local adv = PhaseModel.advantage(atk, def)
    H.assert.eq(adv.frames, 8, "defender 20 - attacker 12: eight ticks ahead")
    H.assert.eq(adv.exact, true, "both exact, so the difference is")
  end)

H.test("phase-model: a NEGATIVE advantage is punishable, not an error",
  function()
    local adv = PhaseModel.advantage(
      { actionable = { frames = 30, exact = true } },
      { actionable = { frames = 6,  exact = true } })
    H.assert.eq(adv.frames, -24, "the defender recovers 24 ticks first")
  end)

H.test("phase-model: ONE estimated term makes the difference an estimate",
  function()
    -- The defender's figure is not exact while hit-freeze is counting, and an
    -- advantage number is the one a player would actually act on -- so it must
    -- not look precise when a term is not.
    local adv = PhaseModel.advantage(
      { actionable = { frames = 12, exact = true } },
      { actionable = { frames = 25, exact = false } })
    H.assert.eq(adv.frames, 13, "the figure is still offered")
    H.assert.eq(adv.exact, false, "but it does not claim exactness")
  end)

H.test("phase-model: a missing term withholds the whole difference", function()
  -- A difference is only as good as its weaker term. Treating a nil as zero
  -- would report the attacker's own recovery as though it were advantage.
  H.assert.eq(PhaseModel.advantage(
    { actionable = { frames = 12, exact = true } },
    { actionable = { frames = nil, exact = false } }), nil, "defender unknown")
  H.assert.eq(PhaseModel.advantage(
    { actionable = nil },
    { actionable = { frames = 20, exact = true } }), nil, "attacker neutral")
  H.assert.eq(PhaseModel.advantage(nil, nil), nil, "neither")
end)

-- exchange() -- the pairing decision, which is what stood between the figure
-- existing and it being displayable.

H.test("phase-model: exchange orients the figure to whoever is attacking",
  function()
    local R = PhaseModel.ROLE
    local p1 = { role = R.attacking, actionable = { frames = 12, exact = true } }
    local p2 = { role = R.reacting,  actionable = { frames = 20, exact = true } }

    local e = PhaseModel.exchange(p1, p2)
    H.assert.eq(e.attacker, 1, "P1 is the one attacking")
    H.assert.eq(e.frames, 8, "and is eight ticks ahead")

    -- THE SAME EXCHANGE WITH THE PLAYERS SWAPPED must give the same sign, not
    -- the negation: the number is oriented to the attacker, not to P1. Getting
    -- this backwards is silent -- it reads as a plausible figure of the wrong
    -- sign, which is worse than no figure.
    local swapped = PhaseModel.exchange(p2, p1)
    H.assert.eq(swapped.attacker, 2, "now it is P2 who attacks")
    H.assert.eq(swapped.frames, 8, "still +8 FOR THE ATTACKER, not -8")
  end)

H.test("phase-model: exchange refuses a trade and refuses neutral", function()
  local R = PhaseModel.ROLE
  local atk = { role = R.attacking, actionable = { frames = 12, exact = true } }
  local def = { role = R.reacting,  actionable = { frames = 20, exact = true } }
  local non = { role = R.none,      actionable = { frames = 20, exact = true } }

  -- Both attacking: there is no single "the attacker", so a sign would be
  -- whichever side this function happened to pick.
  H.assert.eq(PhaseModel.exchange(atk, atk), nil, "a trade has no advantage")
  -- Neither attacking is not an exchange at all.
  H.assert.eq(PhaseModel.exchange(non, non), nil, "neutral is not an exchange")
  H.assert.eq(PhaseModel.exchange(nil, def), nil, "a missing side")
  -- And the one that must still work, so the two refusals above are not just a
  -- function that always returns nil.
  H.assert.ok(PhaseModel.exchange(atk, def) ~= nil, "a real exchange still lands")
end)

H.test("phase-model: exchange inherits the withholding, it does not relax it",
  function()
    local R = PhaseModel.ROLE
    -- Defender has no figure -- the unencoded post-curve case.
    H.assert.eq(PhaseModel.exchange(
      { role = R.attacking, actionable = { frames = 12, exact = true } },
      { role = R.reacting,  actionable = nil }), nil,
      "no defender term, so no advantage -- not a zero")
    -- One estimated term survives, but marked.
    local e = PhaseModel.exchange(
      { role = R.attacking, actionable = { frames = 12, exact = false } },
      { role = R.reacting,  actionable = { frames = 25, exact = true } })
    H.assert.eq(e.frames, 13, "the figure is offered")
    H.assert.eq(e.exact, false, "and does not claim exactness")
  end)

H.test("phase-model: advantage composes with a DOWNED defender", function()
  -- Both arguments are lanes() results, so the defender's term can come from
  -- the wakeup model without this function knowing which role produced it.
  local downed = PhaseModel.lanes({ substate = 10, char = 0x05 }, d5hp())
  local atk    = PhaseModel.lanes({ attacking = 1, anim = D5HP, anim_t = 2 }, d5hp())
  local adv    = PhaseModel.advantage(atk, downed)
  -- Whatever the wakeup model says, this must not throw or invent a number.
  H.assert.ok(adv == nil or type(adv.frames) == "number",
    "either a real difference or nothing, never a partial one")
end)

H.test("phase-model: advantage_for re-seats the figure without changing the fact",
  function()
    -- exchange() orients to the ATTACKER, which is right for a record and wrong
    -- to glance at mid-match: the sign flips depending on who swung.
    local ex = { attacker = 2, frames = 5, exact = true }

    local p2 = PhaseModel.advantage_for(ex, 2)
    H.assert.eq(p2.frames, 5, "the attacker is five ahead")
    H.assert.eq(p2.attacking, true, "and knows they swung")

    local p1 = PhaseModel.advantage_for(ex, 1)
    H.assert.eq(p1.frames, -5, "which IS five behind from the other chair")
    H.assert.eq(p1.attacking, false, "who did not swing")

    -- The two readings must be exact negations, not independent estimates.
    H.assert.eq(p1.frames + p2.frames, 0, "same fact, opposite seats")
  end)

H.test("phase-model: re-seating does not soften or invent certainty", function()
  -- Negation is exact arithmetic; it must not upgrade an estimate...
  local est = PhaseModel.advantage_for(
    { attacker = 1, frames = 3, exact = false }, 2)
  H.assert.eq(est.exact, false, "an estimate stays an estimate from either seat")
  -- ...nor downgrade a real one.
  local ex = PhaseModel.advantage_for(
    { attacker = 1, frames = 3, exact = true }, 2)
  H.assert.eq(ex.exact, true, "and an exact figure survives the seat change")
  -- Nothing to re-seat is nothing, never 0 -- 0 means "even", which is a claim.
  H.assert.eq(PhaseModel.advantage_for(nil, 1), nil, "no exchange")
  H.assert.eq(PhaseModel.advantage_for({ attacker = 1 }, 1), nil, "no figure")
  H.assert.eq(PhaseModel.advantage_for({ frames = 3 }, 1), nil, "no attacker")
end)

H.test("phase-model: attacking is carried because the sign cannot say it",
  function()
    -- "+5 having attacked" and "+5 having blocked" are the same number and
    -- opposite decisions -- one is your pressure continuing, the other is your
    -- turn starting.
    local a = PhaseModel.advantage_for({ attacker = 1, frames = 5, exact = true }, 1)
    local b = PhaseModel.advantage_for({ attacker = 2, frames = -5, exact = true }, 1)
    H.assert.eq(a.frames, b.frames, "identical figures")
    H.assert.ok(a.attacking ~= b.attacking, "reached from opposite roles")
  end)

-- ------------------------------------- a special does not end with its block --
--
-- THE BUG THIS FILE DID NOT CATCH. Every fixture above is a Demitri NORMAL,
-- and all thirty of his normals terminate on a 0x40 where `block_end` really
-- is the end of the move. His specials do not: they terminate on a 0x80, which
-- is a GOTO, and 24 of his attack-carrying blocks jump back INSIDE themselves
-- and loop forever. The model published `block_end` as an exact
-- time-to-actionable for all of them, and `advantage` turned that into a wrong
-- frame-advantage number -- the one figure a player actually acts on.
--
-- Demitri LP_Demon_Cradle (0x12E9FA), verbatim ROM: seven frames terminating
-- 03/80, operand 0x12EA42 == 0x12E9FA + 3*0x18, frame 3 of itself.

local DEMON_CRADLE = 0x12E9FA
local DEMON_CRADLE_LP = {
  { dur = 4 }, { dur = 3 }, { dur = 3 },
  { dur = 3, slot = 0x11 },
  { dur = 3 }, { dur = 3 },
  { dur = 3, flags = 0x80, goto_to = 0x12EA42 },
}

-- The local `rom` above predates the jump operand, so this spec needs its own
-- reader rather than quietly changing the shared one under the tests that use
-- it. Same layout, plus the longword at the terminator record's +0x18.
local function rom_goto(base, frames)
  local mem = {}
  for i, f in ipairs(frames) do
    local at = base + (i - 1) * 0x18
    mem[at + 0x00] = f.dur
    mem[at + 0x01] = f.flags or 0
    mem[at + 0x0A] = f.slot or 0
    if f.goto_to then
      local o = at + 0x18
      mem[o + 0] = math.floor(f.goto_to / 0x1000000) % 0x100
      mem[o + 1] = math.floor(f.goto_to / 0x10000) % 0x100
      mem[o + 2] = math.floor(f.goto_to / 0x100) % 0x100
      mem[o + 3] = f.goto_to % 0x100
    end
  end
  return function(a) return mem[a] or 0 end
end
-- `AnimBlock.forget()` IS NOT OPTIONAL HERE, and leaving it out cost a real
-- debugging round. The walk is memoised BY POINTER and the cache is module
-- state, so anim_block_spec -- which walks this very address with a fixture
-- carrying no attack box -- poisons it for this file when both run in the same
-- suite. The symptom is a missing `startup` lane, which reads as a bug in the
-- model rather than as a leaked cache. CLAUDE.md: a spec that passes alone and
-- fails in the suite is a real defect, not a test-ordering annoyance.
local AnimBlock = require("scripts.state.anim-block")
local function cradle()
  AnimBlock.forget()
  return rom_goto(DEMON_CRADLE, DEMON_CRADLE_LP)
end

H.test("phase-model: a looping special publishes NO actionable figure",
function()
  local o = PhaseModel.lanes(
    { attacking = 1, anim = DEMON_CRADLE, anim_t = 4 }, cradle())
  H.assert.eq(o.actionable.frames, nil,
    "the animation loops forever -- a Demon Cradle ends when Demitri LANDS, "
    .. "which is physics and is not in the animation data")
  H.assert.eq(o.actionable.exact, false, "and nothing about it is exact")
  H.assert.eq(o.reason.code, PhaseModel.REASON.pending,
    "committed, length unknown -- not `free`, and not a number")
end)

H.test("phase-model: the same move still draws its startup and its hit",
function()
  -- Withholding the TOTAL must not withhold what IS known. The frames walked
  -- are real, and an empty strip would read as "you are free".
  local o = PhaseModel.lanes(
    { attacking = 1, anim = DEMON_CRADLE, anim_t = 4 }, cradle())
  H.assert.eq(by_label(o, "startup").frames, 10, "4+3+3, exact and knowable")
  H.assert.eq(by_label(o, "active").frames, 3, "the box is out for 3")
  local rc = by_label(o, "recovery")
  H.assert.ok(rc ~= nil, "and the player is visibly still committed after it")
  H.assert.eq(rc.frames, nil,
    "but the recovery carries NO figure: the animation does not stop there, "
    .. "so any number would be the ticks to the JUMP, not to being free")
end)

H.test("phase-model: frame advantage refuses when a term is a loop", function()
  -- `advantage` is only as good as its weaker term, and this is the case that
  -- used to poison it silently.
  local atk = PhaseModel.lanes(
    { attacking = 1, anim = DEMON_CRADLE, anim_t = 4 }, cradle())
  local def = PhaseModel.lanes(
    { st2 = 0x02, status2 = 0x02, substate = 0x00, landed = 0x00,
      strength = 0, pushback = 0 }, cradle())
  H.assert.eq(PhaseModel.advantage(atk, def), nil,
    "no figure at all, rather than one built on a number that is not the end")
end)

H.test("phase-model: THE CONTROL -- a normal is unaffected and still exact",
function()
  -- Without this the three tests above pass for a model that withholds
  -- everything, which is the failure this whole file exists to catch.
  local o = PhaseModel.lanes({ attacking = 1, anim = D5HP, anim_t = 2 }, d5hp())
  H.assert.eq(o.actionable.frames, 36, "5HP far still ends at 36")
  H.assert.eq(o.actionable.exact, true, "still exact")
  H.assert.eq(o.reason.code, PhaseModel.REASON.committed, "still `committed`")
  H.assert.eq(by_label(o, "recovery").frames, 24, "and still carries its 24")
end)

-- ------------------------------ an AIRBORNE attack ends when you LAND --------
--
-- THE SECOND HALF OF THE SAME BUG, and the live run is what found it.
-- `[MEASURED 2026-08-08]` special_extent-20260808-232628: LP_Demon_Cradle
-- loops out into Demon_Cradle_Air_Recovery (0x12ED0A), which DOES terminate on
-- a 0x40 -- so gating on `ends_here` alone let it publish a figure again, and
-- that figure was wrong on 18 of 18 ticks. Short by exactly 2 for fifteen of
-- them, then INVERTED to +2/+3 for the last three as the cursor parked on the
-- spent terminator and the countdown climbed 1 -> 4 -> 4.
--
-- The animation is 16 ticks. The move was 18, because Demitri was still in the
-- air, and landing is physics. Fired from a different height it differs again,
-- which is exactly why this is not a constant to subtract.
--
-- Demon_Cradle_Air_Recovery, verbatim from ROM: 3/00 x4 then 3/40.

local AIR_RECOVERY = 0x12ED0A
local DEMON_CRADLE_AIR_RECOVERY = {
  { dur = 3 }, { dur = 3 }, { dur = 3 }, { dur = 3 },
  { dur = 3, flags = 0x40 },
}
local function air_recovery()
  require("scripts.state.anim-block").forget()
  return rom_goto(AIR_RECOVERY, DEMON_CRADLE_AIR_RECOVERY)
end

H.test("phase-model: an airborne attacker names no length, even on a 0x40",
function()
  local o = PhaseModel.lanes(
    { attacking = 1, air = 1, anim = AIR_RECOVERY, anim_t = 3 }, air_recovery())
  H.assert.eq(o.actionable.frames, nil,
    "the block ends at 16 but the move ended at 18 -- landing decides, and "
    .. "the animation cannot see the floor")
  H.assert.eq(o.reason.code, PhaseModel.REASON.pending, "committed, length unknown")
  H.assert.eq(by_label(o, "recovery").frames, nil,
    "and the recovery lane carries no figure either")
end)

H.test("phase-model: THE CONTROL -- the same block GROUNDED still names it",
function()
  -- Without this the test above passes for a gate that withholds on every
  -- 0x40 block, which would silently break all thirty of Demitri's normals
  -- and every other character's. The ONLY difference between these two calls
  -- is `air`.
  local o = PhaseModel.lanes(
    { attacking = 1, air = 0, anim = AIR_RECOVERY, anim_t = 3 }, air_recovery())
  H.assert.eq(o.actionable.frames, 16, "3*5 + the 0x40's extra tick")
  H.assert.eq(o.actionable.exact, true, "and exact")
  H.assert.eq(o.reason.code, PhaseModel.REASON.committed, "committed")
end)

H.test("phase-model: airborne withholds the advantage rather than skewing it",
function()
  -- The -2 would have gone straight into the ADV readout with the wrong sign
  -- confidence. `advantage` is only as good as its weaker term.
  local atk = PhaseModel.lanes(
    { attacking = 1, air = 1, anim = AIR_RECOVERY, anim_t = 3 }, air_recovery())
  local def = PhaseModel.lanes(
    { attacking = 1, air = 0, anim = AIR_RECOVERY, anim_t = 3 }, air_recovery())
  H.assert.eq(PhaseModel.advantage(atk, def), nil, "no figure at all")
end)
