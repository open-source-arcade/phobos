--[[
  Spec for scripts/state/anim-block.lua.

  THE BLOCKS BELOW ARE REAL ROM BYTES, dumped with

      python3 tools/box_tables_from_rom.py --phases --char Demitri

  and by dumping the two roll blocks directly. They are not invented fixtures,
  and each of the three pins something that was measured live and independently
  of this walk:

    Demitri 5HP far  0x12D4B2   8 / 3 / 24, total 35   published frame data
    Zabel roll       0x16E37A   20 ticks, 0x80         measured slide, #15
    Aulbath roll     0x1DDFA8   24 ticks, 0x40         measured slide, #15

  Those three together are the only reason the terminator asymmetry is a rule
  rather than a coincidence: Zabel's block has NO 0x40 at all and Aulbath's
  terminates on one, so each anchors a different branch. A walk that got the
  asymmetry backwards would give Zabel 24 and Aulbath 22, and both are wrong
  against a live measurement.
]]

local H         = require("harness")
local AnimBlock = require("scripts.state.anim-block")

-- Build a read_byte over a table of frame records, laid out at `base` exactly
-- as the ROM lays them out: 24 bytes apart, duration at +0x00, flags at +0x01,
-- slot at +0x0A.
-- `goto_to` writes the 0x80 jump operand -- the longword at THIS record's
-- +0x18, i.e. where the next record would have begun (`movea.l 0x18(a0),a0`
-- at 0x015078). Without it a 0x80 fixture reads an operand of 0, which is
-- what every pre-existing fixture here does and is why they still pass.
local function rom(base, frames)
  local mem = {}
  for i, f in ipairs(frames) do
    local at = base + (i - 1) * 0x18
    mem[at + 0x00] = f.dur
    mem[at + 0x01] = f.flags or 0
    mem[at + 0x0A] = f.slot or 0
    mem[at + 0x03] = f.mark or 0
    if f.goto_to then
      local o = at + 0x18
      mem[o + 0] = math.floor(f.goto_to / 0x1000000) % 0x100
      mem[o + 1] = math.floor(f.goto_to / 0x10000) % 0x100
      mem[o + 2] = math.floor(f.goto_to / 0x100) % 0x100
      mem[o + 3] = f.goto_to % 0x100
    end
  end
  return function(a) return mem[a] or 0 end, mem
end

-- Demitri 5HP far, verbatim.
local DEMITRI_5HP_FAR = {
  { dur = 2 }, { dur = 3 }, { dur = 3 },
  { dur = 3, slot = 0x07 },
  { dur = 10 }, { dur = 7 },
  { dur = 7, flags = 0x40 },
}

local ZABEL_ROLL = {
  { dur = 4 }, { dur = 4 }, { dur = 4 }, { dur = 4 }, { dur = 4 },
  { dur = 4, flags = 0x80 },
}

local AULBATH_ROLL = {}
for i = 1, 11 do AULBATH_ROLL[i] = { dur = 2 } end
AULBATH_ROLL[12] = { dur = 2, flags = 0x40 }

-- ------------------------------------------------------------ the walk --

H.test("anim-block: 0x80 stops and its own duration does NOT count", function()
  AnimBlock.forget()
  local rb = rom(0x16E37A, ZABEL_ROLL)
  local b = AnimBlock.walk(rb, 0x16E37A)
  H.assert.eq(b.terminator, 0x80, "Zabel's roll block ends on a stop")
  H.assert.eq(#b.frames, 6, "six frames, the last one carrying the flag")
  -- 6 frames of 4 is 24; the answer is 20 because the terminator is not spent.
  H.assert.eq(b.total, 20,
    "20 ticks -- exactly the slide measured live for Zabel (wakeup-decoded #15)")
  H.assert.eq(b.frames[6].counts, false, "the stop frame is not spent")
end)

H.test("anim-block: 0x40 loops back and its own duration DOES count", function()
  AnimBlock.forget()
  local rb = rom(0x1DDFA8, AULBATH_ROLL)
  local b = AnimBlock.walk(rb, 0x1DDFA8)
  H.assert.eq(b.terminator, 0x40, "Aulbath's roll block ends on a loop-back")
  H.assert.eq(b.total, 24,
    "24 ticks -- Aulbath's measured slide. Excluding the terminator would "
    .. "give 22, which is wrong against a live capture")
  H.assert.eq(b.frames[12].counts, true, "the loop frame IS spent")
end)

H.test("anim-block: both branches at once -- a block cannot be read either way",
  function()
    -- The point of keeping both anchors: applying Zabel's rule to Aulbath or
    -- the reverse gives a number that is wrong against a live measurement.
    AnimBlock.forget()
    local zb = AnimBlock.walk(rom(0x16E37A, ZABEL_ROLL), 0x16E37A)
    AnimBlock.forget()
    local ab = AnimBlock.walk(rom(0x1DDFA8, AULBATH_ROLL), 0x1DDFA8)
    H.assert.eq(zb.total, 20, "Zabel 20")
    H.assert.eq(ab.total, 24, "Aulbath 24")
    -- If the asymmetry were dropped -- both counted, or neither -- these two
    -- would move in the same direction. They do not, and that is the check.
    H.assert.ok(zb.total ~= 24 and ab.total ~= 22,
      "the two branches disagree about their own terminator, by design")
  end)

H.test("anim-block: a frame carrying BOTH bits stops", function()
  AnimBlock.forget()
  -- 0xC0 is negative as a signed byte, and the handlers branch on the sign.
  -- Testing loop-back first would walk straight past the end of the block.
  local rb = rom(0x200000, { { dur = 5 }, { dur = 5, flags = 0xC0 }, { dur = 99 } })
  local b = AnimBlock.walk(rb, 0x200000)
  H.assert.eq(b.terminator, 0x80, "the sign bit wins over the loop bit")
  H.assert.eq(b.total, 5, "the 0xC0 frame is not spent, and 99 is never reached")
end)

H.test("anim-block: an unterminated block says nothing, not a plausible sum",
  function()
    AnimBlock.forget()
    -- Every byte reads 0, so no terminator is ever seen. This is what a
    -- MISREAD POINTER looks like, and the failure mode being guarded is a sum
    -- over 64 frames of unrelated ROM that looks like an answer.
    local b = AnimBlock.walk(function() return 0 end, 0x300000)
    H.assert.eq(b.terminator, nil, "no terminator found inside the guard")
    H.assert.eq(b.total, nil, "and therefore NO total -- 'cannot say', not 0")
    H.assert.eq(#b.frames, AnimBlock.MAX_FRAMES, "the guard bounded the walk")
  end)

H.test("anim-block: a bad pointer is not cached", function()
  AnimBlock.forget()
  local calls = 0
  local rb = function() calls = calls + 1 return 0 end
  AnimBlock.cached(rb, 0x300000)
  local first = calls
  AnimBlock.cached(rb, 0x300000)
  H.assert.ok(calls > first,
    "an unterminated walk is re-read, not frozen into a permanent 'cannot say'")

  AnimBlock.forget()
  calls = 0
  local good = rom(0x16E37A, ZABEL_ROLL)
  local counting = function(a) calls = calls + 1 return good(a) end
  AnimBlock.cached(counting, 0x16E37A)
  local n = calls
  AnimBlock.cached(counting, 0x16E37A)
  H.assert.eq(calls, n, "a good walk IS cached -- ROM bytes do not change")
end)

-- ----------------------------------------------------- what is ahead --

H.test("anim-block: Demitri 5HP far reproduces its published 8/3/24", function()
  AnimBlock.forget()
  local rb = rom(0x12D4B2, DEMITRI_5HP_FAR)
  -- At the very first tick of the move the whole 2-tick frame is ahead.
  local a = AnimBlock.ahead(rb, 0x12D4B2, 2)
  H.assert.eq(a.active_now, false, "startup: no attack box yet")
  H.assert.eq(a.startup, 8, "2+3+3 -- the published startup, ROM column")
  H.assert.eq(#a.windows, 1, "one active window; 5HP far is single-hit")
  H.assert.eq(a.windows[1].ticks, 3, "3 active frames -- matches published EXACTLY")
  H.assert.eq(a.windows[1].boxes[1], 0x07, "box id 0x07")
  H.assert.eq(a.recovery, 24, "10+7+7 -- the published recovery, ROM column")
  H.assert.eq(a.remaining, 35, "the whole block, terminator included (0x40)")
end)

H.test("anim-block: the cursor's own timer is spent, not its full duration",
  function()
    AnimBlock.forget()
    local rb = rom(0x12D4B2, DEMITRI_5HP_FAR)
    -- One tick into the 2-tick first frame: everything ahead shrinks by one.
    local a = AnimBlock.ahead(rb, 0x12D4B2, 1)
    H.assert.eq(a.startup, 7, "8 minus the tick already spent")
    H.assert.eq(a.remaining, 34, "35 minus the same tick")
    -- The bug this pins: using the frame's full duration leaves startup at 8
    -- forever while the frame plays, so the countdown stalls and then jumps.
    H.assert.ok(a.startup ~= 8, "the countdown must actually count down")
  end)

H.test("anim-block: mid-window there is no startup to report", function()
  AnimBlock.forget()
  local rb = rom(0x12D4B2, DEMITRI_5HP_FAR)
  -- Sitting on the active frame (index 3, 0-based) with 2 of its 3 ticks left.
  local a = AnimBlock.ahead(rb, 0x12D4B2 + 3 * 0x18, 2)
  H.assert.eq(a.active_now, true, "the box is out")
  H.assert.eq(a.slot, 0x07, "and it says which one")
  H.assert.eq(a.startup, nil,
    "startup is withheld mid-window -- reporting the gap to the NEXT window "
    .. "under that name is how a multi-hit move claims to be starting up "
    .. "in the middle of itself")
  H.assert.eq(a.windows[1].ticks, 2, "2 active ticks left, not 3")
  H.assert.eq(a.recovery, 24, "recovery is unchanged by where we are in the window")
end)

H.test("anim-block: a multi-hit move keeps its windows and gaps separate",
  function()
    AnimBlock.forget()
    -- The shape wakeup-decoded #21 describes: two hits with a gap between.
    -- Spanning first-active to last-active would call the gap "active".
    local rb = rom(0x400000, {
      { dur = 4 },
      { dur = 3, slot = 0x4F },
      { dur = 5 },
      { dur = 3, slot = 0x50 },
      { dur = 6, flags = 0x80 },
    })
    local a = AnimBlock.ahead(rb, 0x400000, 4)
    H.assert.eq(#a.windows, 2, "two windows, not one long one")
    H.assert.eq(a.windows[1].start, 4, "the first opens after startup")
    H.assert.eq(a.windows[2].start, 12, "4+3+5")
    H.assert.eq(a.startup, 4, "startup is to the FIRST window")
    H.assert.eq(a.recovery, 0,
      "nothing after the last active frame but the unspent stop frame")
    H.assert.eq(a.remaining, 15, "4+3+5+3, the 0x80 frame not spent")
  end)

H.test("anim-block: a block with no attack box reports no recovery", function()
  AnimBlock.forget()
  -- A hurt or movement block. About half of every character's animations are
  -- this (wakeup-decoded #21), and "recovery 0" would be a claim about a
  -- window that never existed.
  local rb = rom(0x16E37A, ZABEL_ROLL)
  local a = AnimBlock.ahead(rb, 0x16E37A, 4)
  H.assert.eq(#a.windows, 0, "no active frames")
  H.assert.eq(a.recovery, nil, "and so no recovery -- withheld, not zero")
  H.assert.eq(a.startup, nil, "nor a startup")
  H.assert.eq(a.remaining, 20, "but the block's remaining length is still known")
end)

H.test("anim-block: a truncated walk poisons nothing downstream", function()
  AnimBlock.forget()
  local a = AnimBlock.ahead(function() return 0 end, 0x300000, 1)
  H.assert.eq(a.truncated, true, "said so")
  H.assert.eq(a.remaining, nil, "and offered no figure at all")
end)

H.test("anim-block: a timer larger than the frame is clamped", function()
  AnimBlock.forget()
  local rb = rom(0x12D4B2, DEMITRI_5HP_FAR)
  -- Sampled across a write, or handed a pointer that is not a frame boundary.
  -- Trusting it would put the first window's start in the past.
  local a = AnimBlock.ahead(rb, 0x12D4B2, 99)
  H.assert.eq(a.startup, 8, "clamped to the frame's own duration")
  H.assert.eq(a.remaining, 35, "and the block length is unaffected")
end)

-- ---------------------------------------------------------------------
-- The loop-back terminator's extra tick. [MEASURED 2026-08-04]
-- ---------------------------------------------------------------------

H.test("anim-block: a 0x40 terminator costs ONE TICK MORE than its duration",
  function()
    -- Found live, two independent ways, and neither was looking for it:
    --   verify_anim_dwell.lua   17 of 17 loop-back frames dwelt duration + 1,
    --                           across Morrigan, Demitri and Zabel
    --   verify_phase_lanes.lua  every attack projection came out short by
    --                           exactly one against the observed move length
    --
    -- The mechanism is visible in the stream: an interior frame's ANIM_TIMER
    -- counts 3, 2, 1 and the cursor steps -- three ticks, never reaching 0.
    -- A 0x40 terminator counts 5, 4, 3, 2, 1, 0 -- six ticks for a five-tick
    -- frame. The loop-back handling costs the tick where the timer reads 0.
    AnimBlock.forget()
    local a = AnimBlock.ahead(rom(0x12D4B2, DEMITRI_5HP_FAR), 0x12D4B2, 2)
    H.assert.eq(a.remaining, 35, "the durations still sum to 35")
    H.assert.eq(a.block_end, 36, "but the cursor leaves on tick 36")
  end)

H.test("anim-block: a 0x80 terminator gets NO extra tick", function()
  -- That frame is never spent at all, so there is no timer-reads-0 tick to
  -- pay for. Applying the +1 uniformly is the tempting simplification and it
  -- would put Zabel's roll block at 21 against a measured 20.
  AnimBlock.forget()
  local a = AnimBlock.ahead(rom(0x16E37A, ZABEL_ROLL), 0x16E37A, 4)
  H.assert.eq(a.remaining, 20, "Zabel's measured slide")
  H.assert.eq(a.block_end, 20, "and no extra tick -- the stop frame is not spent")
end)

H.test("anim-block: the extra tick applies ON the terminator too", function()
  -- A `#frames > 1` guard was here first, on the theory that sitting on the
  -- terminator meant the timer already carried the tick. The live run refuted
  -- it: 11 of 77 ticks came out one short and every one was late in the move,
  -- which is exactly the stretch spent on that frame.
  --
  -- ANIM_TIMER counts 5, 4, 3, 2, 1, 0 -- so at t there are t+1 ticks left.
  AnimBlock.forget()
  local rb = rom(0x12D4B2, DEMITRI_5HP_FAR)
  local a = AnimBlock.ahead(rb, 0x12D4B2 + 6 * 0x18, 5)
  H.assert.eq(a.remaining, 5, "five by the duration sum")
  H.assert.eq(a.block_end, 6, "six ticks before the cursor actually leaves")

  -- And at the very end: the timer reads 0 and there is still THIS tick.
  local z = AnimBlock.ahead(rb, 0x12D4B2 + 6 * 0x18, 0)
  H.assert.eq(z.remaining, 0, "no duration left")
  H.assert.eq(z.block_end, 1, "but the move ends on the NEXT tick, not this one")
end)

-- ---------------------------------------------------------------------------
-- ptr_plausible -- extracted from two inline `memory.readbyte` guards for the
-- one reason that matters: inside a memory reader no spec could reach it, and a
-- perturbation of the condition changed nothing in the suite. A check that
-- cannot fail reads exactly like a passing one.
-- ---------------------------------------------------------------------------

H.test("anim block: ptr_plausible rejects what is not a dereferenceable pointer",
function()
  local A = H.assert
  A.eq(AnimBlock.ptr_plausible(nil), false, "nil")
  A.eq(AnimBlock.ptr_plausible(0), false, "zero -- nothing loaded")
  A.eq(AnimBlock.ptr_plausible(-1), false, "negative")
  A.eq(AnimBlock.ptr_plausible(0xFF), false, "a small counter, not an address")
  A.eq(AnimBlock.ptr_plausible("0x12D1AE"), false, "a string that looks like one")
  A.eq(AnimBlock.ptr_plausible(0x12D1AE + 0.5), false,
       "a fraction -- arithmetic was done on a read")
end)

H.test("anim block: ptr_plausible accepts a real animation block address",
function()
  -- THE CONTROL, and without it the test above passes for a predicate that
  -- rejects everything -- which would silently withhold the guard byte on every
  -- tick and look exactly like "nobody ever blocks".
  local A = H.assert
  A.eq(AnimBlock.ptr_plausible(0x12CC5A), true, "Demitri's guard run (guard.lua)")
  A.eq(AnimBlock.ptr_plausible(0x18C054), true, "Anakaris's")
  A.eq(AnimBlock.ptr_plausible(0x204066), true, "Q-Bee's")
  A.eq(AnimBlock.ptr_plausible(0x000100), true, "the floor itself is in")
end)

-- ------------------------------------------------- does it END, or GOTO? --
--
-- These are the specs that were missing, and their absence is the whole bug:
-- `block_end` is a perfectly good number for BOTH terminators, so nothing
-- downstream could tell "the animation is over" from "the animation jumps
-- somewhere else and carries on". phase-model.lua published the second as the
-- first for every special move in the game.
--
-- The fixtures below are Demitri's LP_Demon_Cradle, verbatim from ROM
-- (tools/ghidra_rom.py 0x12E9FA 0x12EAA6, and the operand at 0x12EAA2):
-- seven frames, terminating 03/80, whose operand points at 0x12EA42 -- which
-- is 0x12E9FA + 3*0x18, FRAME 3 OF ITSELF. It rises, then spins forever.

local DEMON_CRADLE_LP = {
  { dur = 4 }, { dur = 3 }, { dur = 3 }, { dur = 3 },
  { dur = 3 }, { dur = 3 },
  { dur = 3, flags = 0x80, goto_to = 0x12EA42 },
}

H.test("anim-block: a 0x40 block says the animation ENDS here", function()
  AnimBlock.forget()
  local b = AnimBlock.walk(rom(0x1DDFA8, AULBATH_ROLL), 0x1DDFA8)
  H.assert.eq(b.ends, true, "0x40 is the end of the animation")
  H.assert.eq(b.next_ptr, nil, "an END has no jump operand")
  H.assert.eq(b.loops, false, "and nothing to loop to")
end)

H.test("anim-block: a 0x80 block says the animation does NOT end here",
function()
  AnimBlock.forget()
  local b = AnimBlock.walk(rom(0x12E9FA, DEMON_CRADLE_LP), 0x12E9FA)
  H.assert.eq(b.terminator, 0x80, "Demon Cradle terminates on a GOTO")
  H.assert.eq(b.ends, false,
    "a GOTO is not an end -- the engine follows the pointer and keeps going")
  H.assert.eq(b.next_ptr, 0x12EA42,
    "the operand is the longword at the terminator record's own +0x18")
  H.assert.eq(b.loops, true,
    "and it points back inside this very block: frame 3 of 7, so the "
    .. "animation is an infinite cycle with no end at all")
  -- The old model's answer, kept explicit so the size of the error is visible.
  H.assert.eq(b.total, 19,
    "19 is the duration sum to the GOTO -- a real number about the block, "
    .. "and NOT when Demitri is actionable")
end)

H.test("anim-block: a GOTO that leaves the block is a chain, not a loop",
function()
  AnimBlock.forget()
  -- Zabel's roll block really does jump to 0x16E2D2, a different block that
  -- itself ends on a 0x40 (tools/ghidra_rom.py 0x16E3F2 0x16E45A).
  local ZA = {}
  for i = 1, 5 do ZA[i] = { dur = 4 } end
  ZA[6] = { dur = 4, flags = 0x80, goto_to = 0x16E2D2 }
  local b = AnimBlock.walk(rom(0x16E37A, ZA), 0x16E37A)
  H.assert.eq(b.ends, false, "still not an end")
  H.assert.eq(b.next_ptr, 0x16E2D2, "it chains onward")
  H.assert.eq(b.loops, false,
    "the target is OUTSIDE the frames just walked, so this one is a chain "
    .. "into another block rather than a cycle")
  H.assert.eq(b.total, 20, "the tick count is unchanged -- 20, as measured")
end)

H.test("anim-block: `ahead` carries ends_here out to its callers", function()
  AnimBlock.forget()
  local ends = AnimBlock.ahead(rom(0x1DDFA8, AULBATH_ROLL), 0x1DDFA8, 2)
  AnimBlock.forget()
  local goes = AnimBlock.ahead(rom(0x12E9FA, DEMON_CRADLE_LP), 0x12E9FA, 4)

  H.assert.eq(ends.ends_here, true, "the 0x40 block ends")
  H.assert.eq(goes.ends_here, false, "the 0x80 block does not")
  H.assert.eq(goes.loops, true, "and it loops")
  H.assert.eq(goes.next_ptr, 0x12EA42, "and says where it goes")

  -- THE CONTROL THIS SPEC NEEDS. Both still produce a block_end, which is
  -- exactly why `ends_here` had to exist: a caller reading only the number
  -- cannot tell these two apart, and for months none of them could.
  H.assert.ok(ends.block_end and ends.block_end > 0, "the END block has one")
  H.assert.ok(goes.block_end and goes.block_end > 0,
    "and so does the GOTO block -- the number alone carries no warning")
end)
