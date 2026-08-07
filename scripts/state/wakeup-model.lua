--[[
  Knockdown -> wakeup, as concurrent lanes and a claim about when the defender
  is actionable. A PURE function: no emulator globals, so every rule here is
  testable with literals, including states you cannot reliably produce by
  playing.

  WHAT THIS REPLACES. The panel's existing model (fbneo-rr `vsav.lanes`) takes
  blockstun, curve_len and pushback_index -- that is the BLOCK-recovery machine
  (MOVE_SUBSTATE 2, the pushback curve at 0x027DE4). It has no concept of a
  knockdown, a down-timer, a roll or a getup, and its own oracle currently
  overstates time-to-actionable by up to +7. This models the machines that
  actually run after a sweep, decoded in docs/wakeup-decoded.md #11.

  THREE RULES CARRIED OVER VERBATIM, because each replaced something measurably
  wrong and none of them is obvious:

    1. LANES ARE CONCURRENT, never summed. Summing them overstated
       time-to-actionable by up to +7 frames. `span` is the longest lane.
    2. A CLAIM IS EXACT OR PENDING. Never a number invented to look precise --
       a pinned index once measured 11 where the truth was 19. If the phase is
       not yet determined, say so and offer no figure.
    3. AN UNKNOWN INPUT PROJECTS NOTHING. A neutral player with a full curve
       once rendered a phantom "pushback 11".

  AND ONE RULE THIS MODEL ADDS, which is the likeliest way it could ship
  something confidently wrong:

    4. AN UNDECODED HANDLER PROJECTS NOTHING CHARACTER-SPECIFIC. All eleven of
       Roll_Handlers' (0x0BD47A) distinct handlers are decoded now, and they
       vindicated the rule rather than retiring it: they use THREE different
       slide mechanisms, run the slide in three different LANDED_STATE phases,
       and disagree on length even when sharing code -- Zabel slides 20 where
       the four characters on his own handler slide 24. Every generalisation
       this project has had to retract was one character's arrangement
       published as a property of the game. So the model still reports
       `handler_known = false` and withholds rather than substituting a
       neighbour's numbers, and a spec removes a record synthetically to keep
       that path exercised now that no shipping character does.

  The ROM constants come from scripts/state/wakeup-rom.lua, which is GENERATED
  by tools/wakeup_tables_from_rom.py and auditable with --check.
]]

local Rom = require 'scripts.state.wakeup-rom'

local WakeupModel = {}

WakeupModel.KIND = {
  airborne      = "airborne",       -- launched, integrating toward the floor
  downtime      = "downtime",       -- grounded, the +0x26 countdown
  roll_slide    = "roll_slide",     -- the 24-tick slide
  roll_recovery = "roll_recovery",  -- the animation after the slide
  getup         = "getup",          -- the no-roll getup animation
  reversal      = "reversal",       -- the window REVERSAL(+0x174) opens
}

-- MOVE_SUBSTATE values, from the 0x0247FE dispatch table.
--
-- THREE OF TWENTY-EIGHT. The table at 0x0247FE has 28 entries and every even
-- value 0..54 is written by an immediate somewhere, so all 28 are reachable;
-- these are the three that have been decoded. `tools/substate_graph.py --report`
-- prints the coverage (4 of 28 states observed as of 2026-08-06) and lists the
-- writer site for each undecoded value. A player in one of the other 25 is
-- committed to something this model cannot name -- see REASON.unmapped, which
-- is how that now reaches the screen instead of rendering as an empty strip.
WakeupModel.SUBSTATE = { block = 2, knockdown = 4, downed = 10 }

-- ---------------------------------------------------------------------
-- WHY THERE IS NOTHING TO DRAW -- a closed vocabulary
-- ---------------------------------------------------------------------
--
-- EVERY `lanes()` RESULT CARRIES ONE, and that is the point of it. This model
-- has ten places where it declines to answer, and before this they all arrived
-- at the display as the same thing: an empty lane list, or a lane with
-- `frames = nil`. On screen that is a bare track with a 2px mark -- which is
-- also what a working tool with nothing to say looks like, and also what an
-- invulnerable player looks like, and also what a genuinely free player looks
-- like. Three completely different facts, one pixel pattern.
--
-- So the code says WHICH KIND of nothing this is, and `at` names the exact
-- site, because "the model could not answer" is only actionable if you can find
-- out which of the ten did the declining.
--
--   committed  lengths here are observations. Nothing to explain.
--   projected  committed; the lengths are ROM projections of phases that have
--              not begun yet. Correct, but not measured off this tick.
--   pending    committed, phase known, remainder NOT derivable from one sample.
--   no_record  a ROM table has no row for this input (an unknown KNOCKDOWN_TYPE,
--              a GET_HIT_TYPE off the down-time table).
--   no_handler this CHARACTER's handler is not decoded. Rule 4: never substitute
--              a neighbour's numbers.
--   unmapped   the state is reached and its structure is not decoded -- 25 of
--              the 28 MOVE_SUBSTATE handlers, and Felicia's second roll hop.
--   free       not committed at all. A FACT, and the control every probe leans
--              on; it must never be confusable with the six above.
--   no_block   the animation block could not be walked (PhaseModel's, listed
--              here so the vocabulary has one home).
--
-- TWO OF THESE ARE ABOUT A STRETCH OF TIME, NOT ABOUT A PLAYER, and the
-- vocabulary was widened on purpose to hold them rather than growing a second
-- one beside it. `scripts/ui/phase-strip.lua` draws a FIXED 200-tick axis, so
-- most of the strip is usually past the end of the claim -- and an undrawn
-- region there reads as "free from here", which is a claim nobody made. That is
-- the same failure this table exists to end, one axis over.
--
--   unclaimed  axis time past where the model's claim ENDS. Not free, not
--              committed: no statement.
--   clipped    the claim runs PAST the axis, so what is drawn is incomplete.
--              A truncated projection that looks complete is the failure this
--              repo keeps paying for, so it is a word rather than a silence.
--
-- AND TWO MORE FOR THE LEFT OF THE PLAYHEAD, because `unclaimed` means
-- something different on each side of `now` and one word for both would be the
-- exact collapse this table exists to prevent. On the right it is "we did not
-- project this far". On the left:
--
--   nohistory  we have not been running long enough to have these ticks -- the
--              first seconds of a match. NOT "nothing happened": that is
--              `free`, which is an observation.
--   unrecorded history exists but does not lead to NOW. A savestate load or a
--              rollout moved the machine, so the older ticks belong to a
--              timeline that was abandoned.
WakeupModel.REASON = {
  committed  = "committed",
  projected  = "projected",
  pending    = "pending",
  no_record  = "no_record",
  no_handler = "no_handler",
  unmapped   = "unmapped",
  free       = "free",
  no_block   = "no_block",
  unclaimed  = "unclaimed",
  clipped    = "clipped",
  nohistory  = "nohistory",
  unrecorded = "unrecorded",
}

-- Build one. `at` is a stable short name for the SITE, never shown to a player
-- but carried into logs and probes so a bail-out is attributable.
local function why(code, at)
  return { code = code, at = at }
end

WakeupModel.why = why

-- 0x039178 / 0x024CD2: the getup ends by writing REVERSAL = 5.
local REVERSAL_TICKS = 5

-- Ticks spent in dispatch between the down-timer expiring and the first phase
-- of the character handler doing its work.
--
-- [MEASURED], and deliberately two named constants rather than one fitted
-- number. The no-roll path runs phase 0 and lands in phase 2 on the next tick;
-- the roll path runs phase 0, then waits a tick for +0x23 before phase 4 arms
-- the slide. Demitri 2HK on Morrigan: landing -> actionable measured 36 with
-- no roll (10 + 1 + 25) and 55/56 rolling (9 + 2 + 24 + 20). The 55/56 split
-- is sampling noise -- the ROM branches differ only in animation id and the
-- sign of X velocity -- so the model claims one number and the oracle carries
-- the tolerance, rather than the model being tuned per direction.
local DISPATCH_GETUP = 1
local DISPATCH_ROLL  = 2

-- ---------------------------------------------------------------------
-- Per-character dispatch
-- ---------------------------------------------------------------------

-- char_id -> handler address, or nil if the id is outside the table.
function WakeupModel.handler_for(char_id)
  if type(char_id) ~= "number" then return nil end
  local h = Rom.HANDLERS[char_id + 1]   -- Lua table is 1-based, ids are 0-based
  return h
end

-- A dispatch pointer, followed through a one-instruction `jmp` trampoline if it
-- is one. Only slot 24 has one, and it lands on Bishamon's handler.
local function resolved_handler(h)
  if not h then return nil end
  return (Rom.THUNKS and Rom.THUNKS[h]) or h
end

-- The decoded record FOR ONE CHARACTER, or nil. Callers must treat nil as
-- "cannot say", never as "behaves like the one we know".
--
-- Two levels, and the second one is load-bearing. WakeupRom.DECODED is keyed by
-- handler, but five characters share 0x024EA4 and each brings their own
-- animation blocks -- so the same handler slides 20 ticks for Zabel and 24 for
-- the other four, and every character's getup and recovery lengths differ.
-- Returning the handler record directly would hand a caller one character's
-- numbers for another's, which is the generalisation this file's rule 4 exists
-- to prevent. The per-character entry is flattened onto the handler's fields
-- so callers still read `dec.slide` and `dec.anims`.
function WakeupModel.decoded_for(char_id)
  local h = WakeupModel.handler_for(char_id)
  local real = resolved_handler(h)
  local rec = real and Rom.DECODED[real] or nil
  if not rec then return nil, h end
  -- Ids 0x10-0x1F are alias slots dispatching to their base character's
  -- handler, so they inherit that character's record.
  --
  -- The comparison is between RESOLVED handlers, not raw pointers. Id 24
  -- (0x18) dispatches to 0x053CC0, which is a single `jmp 0x042F2E` into
  -- Bishamon's handler -- so raw, it matches nothing and 24 withheld every
  -- figure as an unknown "twelfth handler". It is Bishamon's roll, reached
  -- through a trampoline, and one instruction was the whole difference.
  local per = rec.chars and rec.chars[char_id]
  if not per and char_id >= 16 and char_id <= 31 then
    local base = char_id - 16
    if resolved_handler(Rom.HANDLERS[base + 1]) == real then
      per = rec.chars and rec.chars[base]
    end
  end
  if not per then return nil, h end
  return {
    kind            = rec.kind,
    slide_state     = rec.slide_state,
    recovery_state  = rec.recovery_state,
    getup_state     = rec.getup_state,
    multi_segment   = rec.multi_segment,
    recovery_exit   = rec.recovery_exit,
    recovery_animates_first = rec.recovery_animates_first,
    getup_animates_first    = rec.getup_animates_first,
    getup_exit      = rec.getup_exit,
    recovery_anim_driven = rec.recovery_anim_driven,
    getup_anim_driven    = rec.getup_anim_driven,
    roll_next_state = rec.roll_next_state,
    n_phases        = rec.n_phases,
    y_vel           = rec.y_vel,
    y_acc           = rec.y_acc,
    -- Felicia's slide phase re-tests the floor itself -- no velocity condition
    -- and an INCLUSIVE floor -- so simulating her arc with the shared strict
    -- test is one tick long. Omitted from this list at first, which is a
    -- flattening that drops a field rather than a wrong value: the countdown
    -- was then +1 on all thirteen of her slide ticks, uniformly, which is
    -- exactly what a missing branch looks like and nothing like noise.
    own_ground_test = rec.own_ground_test,
    slide           = per.slide,
    hurt_table      = per.hurt_table,
    anims           = per.anims,
  }, h
end

-- ---------------------------------------------------------------------
-- ROM lookups
-- ---------------------------------------------------------------------

local function downtime_for(hit_type, rolling, facing_norm)
  if type(hit_type) ~= "number" then return nil end
  local t
  if not rolling then t = Rom.DOWNTIME.no_roll
  elseif facing_norm and facing_norm ~= 0 then t = Rom.DOWNTIME.roll_b
  else t = Rom.DOWNTIME.roll_a end
  return t[hit_type + 1]
end

local function airborne_for(kd_type)
  if type(kd_type) ~= "number" then return nil end
  return Rom.AIRBORNE[kd_type]
end

-- ---------------------------------------------------------------------
-- How much of the slide is LEFT
-- ---------------------------------------------------------------------
--
-- One question, three arithmetics, because the three roll mechanisms stop for
-- three different reasons. Each reads the same bytes the GAME reads to make the
-- same decision, so none of this is an estimate:
--
--   timer      +0x26 IS the countdown. Read it.
--   animation  the cursor says which frame record is current (+0x1C) and how
--              many ticks are left of it (+0x20); the rest of the block is in
--              ROM. Remainder = those ticks + every later frame's duration.
--   physics    the arc is deterministic, so run the integrator forward from the
--              CURRENT velocity and position -- the same four adds and a
--              compare the game runs, and the same loop the ROM extractor uses
--              offline to derive the total.
--
-- This is what lets twelve of the fifteen characters have a countdown at all.
-- Before it, only the timer kind could say anything mid-slide.

-- ROLL_DIRECTION (+0x0A) is SIGNED, and the game branches on `bmi`: a negative
-- byte is AWAY, anything positive is TOWARD. Read as a plain byte, 0xFF is 255
-- and `> 0` calls it toward -- the wrong branch for every away roll. It went
-- unnoticed because the two directions agree in length for most characters;
-- they do NOT for the recovery (Q-Bee 59 vs 52, Demitri 22 vs 26).
local function rolled_away(roll_dir)
  return type(roll_dir) == "number" and roll_dir >= 0x80
end

local function anim_dir(dec, toward_key, away_key, roll_dir)
  local a = dec.anims or {}
  return rolled_away(roll_dir) and a[away_key] or a[toward_key]
end

local function signed32(v)
  if type(v) ~= "number" then return nil end
  return v >= 0x80000000 and v - 0x100000000 or v
end

-- The +1 IS THE EXIT TICK, and it is measured rather than reasoned.
-- ANIM_NEW_FLAG goes negative on the tick AFTER the block's last frame is
-- spent, and the handler is still in the slide phase when it reads it. Aulbath
-- at his first phase-6 tick: anim_t 1, eleven 2-tick frames left, phase ran 24
-- more ticks == 1 + 22 + 1.
-- `keys` names which animation blocks the cursor may legitimately be inside.
-- The arithmetic is identical whichever phase is running, because they all end
-- the same way -- `tst.b 0x21(a6) / bpl` -- so the roll, the recovery and the
-- get-up are one function with a different candidate list.
local function anim_remaining(dec, s, keys)
  local ptr, left = s.anim, s.anim_t
  if type(ptr) ~= "number" or type(left) ~= "number" then return nil end
  keys = keys or { "roll_toward", "roll_away" }
  -- TWO PASSES, and the order is not cosmetic. The blocks sit CONSECUTIVELY in
  -- ROM, so "one past the end of the toward block" is the same address as "the
  -- first frame of the away block" -- Sasquatch's toward block is 0x1F2C12 with
  -- twelve frames, and 0x1F2C12 + 12*0x18 is 0x1F2D32, which is his away block.
  -- Matching terminators in the same sweep as interior frames therefore
  -- answered "1 tick left" on the FIRST tick of an away roll, off by 23.
  --
  -- So: any interior match anywhere wins first, and a terminator match is only
  -- accepted once no block claims the cursor as a real frame. The
  -- direction-appropriate block is tried first within each pass, which makes
  -- the common case exact without relying on ROLL_DIRECTION being right.
  local order = keys
  if #keys == 2 and rolled_away(s.roll_dir) then
    order = { keys[2], keys[1] }
  end

  for _, key in ipairs(order) do
    local a = dec.anims and dec.anims[key]
    if a and a.durations and a.block then
      local i = (a and (ptr - a.block) / 0x18) or -1
      if i >= 0 and i < #a.durations and i == math.floor(i) then
        local rest = 0
        for k = i + 2, #a.durations do rest = rest + a.durations[k] end
        return left + rest + 1
      end
    end
  end

  for _, key in ipairs(order) do
    local a = dec.anims and dec.anims[key]
    if a and a.durations and a.block then
      -- ON THE TERMINATOR FRAME: exactly one tick left, this one.
      --
      -- The two terminators leave the cursor in different places on the exit
      -- tick, which is the same 0x40/0x80 asymmetry the block lengths have. A
      -- 0x40 block counts its terminator, so the cursor is still on the last
      -- counted frame and the pass above answers. A 0x80 block does NOT count
      -- it, so the cursor steps onto index n -- past every duration held here
      -- -- and without this that final tick came back as "cannot say" on a
      -- countdown that was otherwise exact. Zabel: 19 of 20 right, the 20th nil.
      local i = (ptr - a.block) / 0x18
      if i == #a.durations then return 1 end
    end
  end
  return nil
end

-- Run the game's own integrator forward. Y_POS is compared as its HIGH word
-- against FLOOR_Y, which is why the full 16.16 position is needed: a fractional
-- velocity moves the value for several ticks before that word changes.
local function hop_remaining(dec, s)
  local v = signed32(s.y_vel)
  local p = signed32(s.y_full)
  local a = signed32(s.y_acc) or dec.y_acc
  local floor = s.floor
  if not (v and p and a and type(floor) == "number") or a >= 0 then return nil end
  for t = 1, 600 do
    v = v + a
    p = p + v
    local high = math.floor(p / 0x10000)
    if dec.own_ground_test then
      -- Felicia tests the floor herself: no velocity condition, and INCLUSIVE.
      if high <= floor then return t end
    elseif v < 0 and high < floor then
      return t
    end
  end
  return nil   -- never lands within the bound: say nothing, do not clamp
end

-- ---------------------------------------------------------------------
-- How much of the AIRBORNE arc is left
-- ---------------------------------------------------------------------
--
-- THIS WAS THE BLANK. `AIR_STATE` spans a launch and, later, a bounce, and this
-- model used to say nothing at all for either once hit-freeze had expired --
-- 45 ticks of a Demitri sweep on Morrigan, then 11 more, published as a lane
-- with no length. Three quarters of a second of "the tool shows nothing" while
-- the player is helpless, which is exactly the stretch they are looking at it
-- for.
--
-- The reasoning for withholding was that "how far into the arc this sample sits
-- is not knowable from one sample". That is false, and it is false for the same
-- reason the physics-kind ROLL is knowable: the arc is deterministic, so the
-- answer is to run the game's own integrator forward from the CURRENT velocity
-- and position -- the same four adds and a compare at 0x0273E2. It is a
-- derivation from the bytes the game itself branches on, not an estimate.
--
-- `[MEASURED 2026-08-06]` Replayed offline over EVERY per-tick recording in the
-- repo carrying `air`, `y_vel`, `y_acc` and `floor` -- 49 takes covering all
-- fifteen characters, all of them a Demitri 2HK (KNOCKDOWN_TYPE 0):
--
--     flight, LANDED_STATE 2 (launch)   1617 ticks   1617 exact, 0 wrong
--     flight, LANDED_STATE 6 (bounce)    539 ticks    539 exact, 0 wrong
--
-- TWO CONDITIONS WHERE THE INTEGRATOR MUST NOT BE ASKED, and both were paid for
-- in that same sweep:
--
--   * WHILE HIT-FREEZE COUNTS the physics fields are STALE -- they still hold
--     whatever the character was doing when the hit landed. Morrigan was
--     standing, so hers read 0/0 and the integrator merely declines; Zabel,
--     Aulbath, Bishamon and Sasquatch were falling, so theirs read a live
--     downward velocity and the integrator answers CONFIDENTLY AND WRONG on all
--     twelve frozen ticks. 539 ticks, 0 correct. The existing `freeze + launch`
--     claim is what covers this window and it is exact.
--   * ON THE ARMING TICK -- freeze has just reached 0 and LANDED_STATE is 0,
--     phase 0 of the knockdown machine (0x024B24), which is the phase that
--     loads the launch record and advances. The velocity has not been written
--     yet, so the physics still describes the old motion. 49 ticks, 0 correct.
--     `AIRBORNE[kd_type].launch` equalled the true remainder on all 49 -- but
--     those 49 are one knockdown replayed, not 49 observations, so this returns
--     PENDING rather than claiming it. One pending tick, down from forty-five.
--
-- Returns ticks remaining in THIS arc, or nil. NOT time-to-actionable: landing
-- from the launch leads to a bounce, a down-timer and the whole downed machine.
local function airborne_remaining(s, a)
  local freeze = s.freeze
  if type(freeze) == "number" and freeze > 0 then
    -- The frozen window. Both terms are known: the freeze is on screen and the
    -- flight is the record's arc.
    return (a and a.launch) and (freeze + a.launch) or nil
  end
  -- Phase 0: armed this tick, physics not written yet. Nothing honest to say.
  if (s.landed or 0) == 0 then return nil end
  -- Flying. `dec` is empty on purpose: the launch and the bounce use the shared
  -- strict ground test, not any character's roll-phase variant.
  return hop_remaining({}, s)
end

-- The recovery animation's length, or nil when this character's is not known.
--
-- SIX of the fifteen have no decoded recovery: their handler computes the id at
-- runtime (`move.b 0x27(a6), d0 / addq.b #1, d0`) instead of loading a literal,
-- so the extractor has no id to resolve a block from. Every use below went
-- through `dec.anims.roll_recovery.ticks` unguarded, which is a nil index --
-- the model CRASHED for Demitri, Gallon, Felicia, Bishamon, Q-Bee and Lei-Lei
-- rather than withholding. A model whose whole point is refusing to answer must
-- not die when it cannot.
-- Every wait phase before the slide lasts exactly ONE tick.
--
-- Measured across the whole cast, not fitted to a case: every LANDED_STATE run
-- in the countdown sweep shows `0 x1`, and `4 x1` or `2 x1` wherever a second
-- wait exists before the slide. They are waits on +0x23, so a longer one is
-- possible in principle -- which would make this projection short rather than
-- long, and short is the safe direction.
local WAIT_TICK = 1

-- And one tick after the last phase's work, LANDED_STATE returns to 0 before
-- the machine hands back. Visible as the trailing `0 x1` on every sweep.
local TRAILING_TICK = 1

-- How many one-tick waits are still ahead before the slide runs.
--
-- The chain is not simply "+2 each time" -- Zabel goes 0 -> 4 -> 6 while
-- Bulleta goes 0 -> 2 -> 4 and Gallon's slide IS the phase that phase 0 hands
-- to -- so it is read from the handler's own successors rather than counted.
local function waits_before_slide(dec, landed)
  if landed == dec.slide_state then return 0 end
  local n = WAIT_TICK                                   -- the phase we are in
  if landed ~= dec.roll_next_state
     and dec.roll_next_state ~= dec.slide_state then
    n = n + WAIT_TICK                                   -- and the one it hands to
  end
  return n
end

-- The recovery PHASE's length, which is the block plus its exit tick -- as
-- against recovery_ticks below, which is the block alone.
--
-- Two names because the two are genuinely different numbers and one of them is
-- load-bearing elsewhere: the down-time branch's totals are pinned to a live
-- end-to-end measurement (36 no-roll, 55 rolling) and reproduce exactly with
-- the BLOCK length, so changing that shared helper fixed this path by breaking
-- that one. Measured here: Morrigan's recovery block is 20 and the phase runs
-- 21; Zabel's blocks 15 and runs 16.
local function recovery_phase_ticks(dec, roll_dir)
  local a = anim_dir(dec, "roll_recovery_toward", "roll_recovery_away", roll_dir)
  if not a then return nil end
  return a.ticks + (dec.recovery_animates_first and 0 or 1)
end

-- The get-up PHASE: its animation block plus the exit tick, the same
-- distinction recovery_phase_ticks draws and for the same reason.
local function getup_phase_ticks(dec)
  local a = dec.anims and dec.anims.getup
  if not a then return nil end
  return a.ticks + (dec.getup_animates_first and 0 or 1)
end

local function recovery_ticks(dec, roll_dir)
  local a = anim_dir(dec, "roll_recovery_toward", "roll_recovery_away", roll_dir)
  return a and a.ticks or nil
end

-- Add two lengths where BOTH must be known. nil + anything is nil, which is
-- rule 2 in arithmetic form: a total is only offered when every term is real.
local function add_known(a, b)
  if type(a) ~= "number" or type(b) ~= "number" then return nil end
  return a + b
end

-- Ticks until the animation reaches a frame whose byte 3 (+0x23) satisfies the
-- phase's test. Q-Bee's recovery and get-up wait for it to go NEGATIVE, and
-- Felicia's get-up waits for it to reach ZERO -- the branch after the `tst`
-- decides which, exactly as it does for ANIM_NEW_FLAG.
--
-- Unlike the ANIM_NEW_FLAG case there is no +1 here: that flag is set by the
-- animation system at the END of the tick that finishes a block, so the handler
-- reads it one tick later. +0x23 is loaded WITH the frame, so the handler sees
-- it on the first tick that frame is current and leaves without spending it.
-- Q-Bee's 15 and 16 come out exactly.
local function flag23_remaining(dec, s, keys, want_neg, offset)
  local ptr, left = s.anim, s.anim_t
  if type(ptr) ~= "number" or type(left) ~= "number" then return nil end
  for _, key in ipairs(keys) do
    local a = dec.anims and dec.anims[key]
    if a and a.flag23 and a.durations and a.block then
      local i = (ptr - a.block) / 0x18
      if i >= 0 and i < #a.flag23 and i == math.floor(i) then
        -- THE CURRENT FRAME COUNTS TOO. On the last tick of a test-first phase
        -- the cursor has already reached the frame that satisfies the test, so
        -- the handler exits on THIS tick and exactly one remains -- this one.
        -- Skipping straight to the following frames answered 9 on Felicia's
        -- final tick, where the truth was 1.
        local cur = a.flag23[i + 1]
        local cur_done = want_neg and (cur >= 0x80) or (not want_neg and cur == 0)
        if cur_done then return 1 end

        local total = left + (offset or 0)
        for k = i + 2, #a.flag23 do
          local v = a.flag23[k]
          local done = want_neg and (v >= 0x80) or (not want_neg and v == 0)
          if done then return total end
          total = total + a.durations[k]
        end
        return nil     -- the block ends without ever satisfying the test
      end
    end
  end
  return nil
end

local function slide_remaining(dec, s)
  if dec.kind == "timer" then
    return (type(s.timer) == "number" and s.timer > 0) and s.timer or nil
  elseif dec.kind == "physics" then
    return hop_remaining(dec, s)
  elseif dec.kind == "animation" or dec.kind == "anim-or-timer" then
    -- anim-or-timer stops at whichever fires first, so the honest remainder is
    -- the smaller of the two. Lei-Lei's block is 20 and her timer 24, so the
    -- animation wins -- but that is a fact about her constants, not a rule.
    local anim = anim_remaining(dec, s)
    local timer = (type(s.timer) == "number" and s.timer > 0) and s.timer or nil
    if anim and timer then return math.min(anim, timer) end
    return anim or (dec.kind == "anim-or-timer" and timer or nil)
  end
  return nil
end

-- ---------------------------------------------------------------------
-- The model
-- ---------------------------------------------------------------------

-- A lane is a SEGMENT: where it starts as well as how long it is.
--
-- `start` is ticks from NOW. It was missing, and its absence was drawn: the
-- panel renders every lane from the same left edge, so a knockdown appeared as
-- down(9), slide(24) and recovery(16) all beginning at this instant -- reading
-- as three things happening at once. They are a sequence, and the honest answer
-- is 49 ticks, not the longest bar's 24.
--
-- Carrying the offset generalises both shapes rather than picking one. The
-- BLOCK machine's windows really are concurrent -- hit-freeze, block-stun and
-- the pushback curve all run from impact, and summing them overstated
-- time-to-actionable by up to +7, which is rule 1 above. Those simply share a
-- start of 0. A sequence chains its starts. The renderer stops having to know
-- which kind of thing it is looking at.
local function lane(kind, label, frames, opts)
  opts = opts or {}
  return {
    kind    = kind,
    label   = label,
    frames  = frames,       -- nil means "length not known", never 0-as-unknown
    -- Ticks from now until this segment BEGINS. 0 = already running. nil would
    -- be ambiguous with 0, so an unknown start is expressed by `pending`.
    start   = opts.start or 0,
    pending = opts.pending or false,
    exact   = opts.exact or false,
  }
end

-- `s` is one observed tick, in the shape scripts/state/observers.lua produces:
--   char, substate, landed, air, hit_type, kd_type, roll_dir, roll_flag,
--   roll_norm, timer
--
-- Returns { lanes, span, actionable, handler, handler_known, phase }.
-- `actionable` is nil when nothing can be claimed; otherwise
-- { frames = n|nil, exact = bool }. frames = nil with exact = false is the
-- honest "stuck, but no figure" state -- rule 2.
function WakeupModel.lanes(s)
  s = s or {}
  local R = WakeupModel.REASON
  local out = {
    lanes = {}, span = 0, actionable = nil,
    handler = nil, handler_known = false, phase = "none",
    reason = why(R.free, "not_downed"),
  }

  local dec, handler = WakeupModel.decoded_for(s.char)
  out.handler = handler
  out.handler_known = dec ~= nil

  local sub = s.substate
  -- Rule 3: a player who is not in one of these machines projects nothing.
  --
  -- `free` IS WRONG HERE WHENEVER THE SUBSTATE IS ONE OF THE OTHER 25, and that
  -- distinction is the whole reframe: MOVE_SUBSTATE 0 really is "no reaction
  -- machine running", but 6, 8, 12 .. 54 are 25 states this project has not
  -- decoded, and a player in one of them is committed to SOMETHING. Saying
  -- "free" there would be a confident wrong answer on the one line a player
  -- acts on. PhaseModel.lanes is what sees this field, and it overrides the
  -- code for a player its own role test finds attacking or reacting.
  if sub ~= WakeupModel.SUBSTATE.knockdown and sub ~= WakeupModel.SUBSTATE.downed then
    if (sub or 0) ~= 0 and sub ~= WakeupModel.SUBSTATE.block then
      out.reason = why(R.unmapped, "substate_" .. tostring(sub))
    end
    return out
  end

  local rolling = (s.roll_dir or 0) ~= 0
  local add = function(l) out.lanes[#out.lanes + 1] = l end

  -- ---- airborne: substate 4 with AIR_STATE set
  if sub == WakeupModel.SUBSTATE.knockdown and (s.air or 0) ~= 0 then
    out.phase = "airborne"
    local a = airborne_for(s.kd_type)
    if a and a.launch then
      -- THE LAUNCH INTEGRATION WAS RIGHT ALL ALONG. What was wrong was adding
      -- it to the bounce and calling the sum the time in the air.
      --
      -- For kd_type 0 the first AIR_STATE run measures 45 ticks, and a per-tick
      -- recording decomposes it against an observable rather than by fitting:
      --
      --   12 ticks  HITFREEZE (+0x45) counting 11 -> 0, AIR_STATE already set,
      --             Y_POS not moving at all
      --   33 ticks  the launch flying -- the 34-tick arc, whose final tick is
      --             the landing and already reads AIR_STATE 0
      --
      -- The old "34 + 11 = 45, delta 0" was a false confirmation twice over: it
      -- compared against the FIRST run only, and 34 + 11 coincidentally equals
      -- that run, which is really freeze + flight. The bounce is a separate
      -- 11-tick run seven grounded ticks later, and it does match its record.
      --
      -- So a figure IS claimed now, and only while the freeze is still
      -- counting, because that is the only moment both terms are known: the
      -- freeze remaining is on screen and the flight is the record's arc. Once
      -- the freeze reaches 0 the launch is already underway and how far in it
      -- sits is not knowable from one sample -- rule 2, pending, exactly as
      -- before.
      local freeze = s.freeze
      local left = airborne_remaining(s, a)
      if left then
        add(lane(WakeupModel.KIND.airborne, "airborne", left, { exact = true }))
        out.reason = why(R.committed, "airborne")
      else
        add(lane(WakeupModel.KIND.airborne, "airborne", nil, { pending = true }))
        out.reason = why(R.pending, "airborne_arming")
      end
      -- NO TIME-TO-ACTIONABLE CLAIM IS MADE HERE ANY MORE, and the retraction
      -- is the point. `[MEASURED 2026-08-06]`
      --
      -- This used to report `freeze + launch` marked EXACT, which the strip
      -- rendered as "P1 45" -- reading as *free in 45*. It is not. 45 is where
      -- the LAUNCH ARC ends; landing from it leads to a bounce, then the
      -- down-timer, then the whole downed machine. In
      -- wakeup_detail-morrigan-roll.ndjson the airborne run starts at row 39
      -- and the downed machine does not hand back until past row 156, so the
      -- true figure is around 117, not 45. The spec that pinned 45 cited a
      -- measurement of the AIR_STATE RUN and the field it pinned it to means
      -- time-to-actionable -- an instrument answering a different question from
      -- the one in its name.
      --
      -- It went unnoticed because `verify_actionable_total.lua` scores only
      -- ticks where MOVE_SUBSTATE is 10, so this branch has never had an oracle.
      --
      -- WHY IT IS BEING FIXED NOW RATHER THAN LEFT AS AN `[OPEN]`: the strip's
      -- axis is fixed as of the same change, so a wrong number no longer slides
      -- about -- it sits still and reads as authoritative. A steady wrong figure
      -- is worse than a moving one.
      --
      -- The ARC length is not lost: the lane above carries it, exactly, which
      -- is the honest home for it. What is withheld is the one number that
      -- would read as "you are free HERE".
      out.actionable = { frames = nil, exact = false }
    else
      -- No `a` -> unknown knockdown type -> no lane at all (rule 3). The TYPE is
      -- what is missing, not the character and not the length: 0x028756 has no
      -- row for this KNOCKDOWN_TYPE.
      out.reason = why(R.no_record, "knockdown_type")
    end
    out.span = out.lanes[1] and out.lanes[1].frames or 0
    return out
  end

  -- ---- down-time: substate 4, phase 8, the +0x26 countdown
  if sub == WakeupModel.SUBSTATE.knockdown then
    out.phase = "downtime"
    local remaining = s.timer
    local table_len = downtime_for(s.hit_type, rolling, s.roll_norm)
    if type(remaining) == "number" and remaining > 0 then
      add(lane(WakeupModel.KIND.downtime, "down", remaining, { exact = true }))
      out.reason = why(R.committed, "downtime")
    elseif table_len then
      add(lane(WakeupModel.KIND.downtime, "down", table_len, { pending = true }))
      out.reason = why(R.projected, "downtime_table")
    else
      -- Neither the live countdown nor the table can say. GET_HIT_TYPE is off
      -- the end of the down-time tables at 0x0BD3xx -- a ROW that is missing,
      -- which is a different fact from this character being undecoded.
      out.reason = why(R.no_record, "downtime_hit_type")
    end

    -- What comes after the countdown is only knowable for a decoded handler.
    --
    -- These are the SEQUEL to the down-time, not companions to it, so each one
    -- starts where the previous ends. `remaining` is what is left of the
    -- countdown right now, then the dispatch ticks, then the slide, then the
    -- recovery -- exactly the terms the actionable total is built from below,
    -- which is why the offsets and that total cannot drift apart.
    if dec then
      local after, dispatch
      local at = (type(remaining) == "number" and remaining > 0) and remaining or nil
      if rolling then
        -- The recovery PHASE and the trailing tick, matching the branches that
        -- run later. This said `slide + recovery block` and stopped there,
        -- which measured two short of the machine -- the same two the mid-slide
        -- branch was missing. Two branches describing one wait have to agree,
        -- or the panel's countdown jumps as the player crosses between them.
        after = add_known(add_known(dec.slide,
                                    recovery_phase_ticks(dec, s.roll_dir)),
                          TRAILING_TICK)
        dispatch = DISPATCH_ROLL
        local slide_at = at and (at + dispatch) or nil
        add(lane(WakeupModel.KIND.roll_slide, "roll slide", dec.slide,
                 { pending = true, start = slide_at }))
        -- The PHASE, so the drawn chain and the number beside it are built
        -- from the same terms. Showing the block here while the total counted
        -- the phase put a tick of the wait in neither.
        add(lane(WakeupModel.KIND.roll_recovery, "roll recovery",
                 recovery_phase_ticks(dec, s.roll_dir),
                 { pending = true, start = add_known(slide_at, dec.slide) }))
      else
        -- Likewise the get-up: its block, its exit tick, and the trailing tick.
        after = add_known(getup_phase_ticks(dec), TRAILING_TICK)
        dispatch = DISPATCH_GETUP
        add(lane(WakeupModel.KIND.getup, "getup", getup_phase_ticks(dec),
                 { pending = true, start = at and (at + dispatch) or nil }))
      end
      if type(remaining) == "number" and remaining > 0 then
        out.actionable = { frames = remaining + dispatch + after, exact = true }
      else
        out.actionable = { frames = nil, exact = false }
      end
    else
      -- Rule 4. We know the down-time -- it is a shared table -- but not what
      -- follows it, so no total is offered.
      out.actionable = { frames = nil, exact = false }
      out.reason = why(R.no_handler, "downtime_no_handler")
    end
    -- Extent, not longest lane -- see the note at the foot of this function.
    -- This branch has its own copy because it returns early, and it was the one
    -- the sequencing spec caught: the chain reported a span of 24 while running
    -- 55 ticks.
    out.span = 0
    for _, l in ipairs(out.lanes) do
      if l.frames then
        local ends = (l.start or 0) + l.frames
        if ends > out.span then out.span = ends end
      end
    end
    return out
  end

  -- ---- substate 10: the downed/getup machine, per-character from here
  out.phase = rolling and "roll" or "getup"
  if not dec then
    -- Rule 4 again, and the important case: this is where Morrigan's numbers
    -- would silently be applied to fifteen other characters.
    out.actionable = { frames = nil, exact = false }
    out.reason = why(R.no_handler, "downed_no_handler")
    return out
  end

  local landed = s.landed or 0
  if not rolling then
    -- phase 0 -> anim 0x44, phase 2 waits for it to finish, on the same
    -- `tst.b 0x21(a6) / bpl` as everything else. So once the cursor is inside
    -- the get-up block the remainder is exact, and it is the time to
    -- actionable: the phase ends by writing 0x02020400 and REVERSAL = 5.
    --
    -- The lane used to carry the block's FULL length marked `exact = true`
    -- while the total was marked inexact -- which read as "this lane is a
    -- measured fact" when it was the whole animation, not what is left of it.
    -- Same gate: Victor, Felicia and Q-Bee exit the get-up on +0x23, not on
    -- ANIM_NEW_FLAG, so their remainder is not the animation's.
    -- Exact only while actually IN the get-up phase, and only where that phase
    -- exits on the animation's sign bit. Victor gets up in phase 6 and Felicia
    -- in phase 10, not phase 2 -- the phase is per-character like every other.
    local in_getup = (dec.getup_state == nil) or (landed == dec.getup_state)
    local left
    if in_getup then
      if dec.getup_exit == "anim" then
        left = anim_remaining(dec, s, { "getup" })
      else
        local off = dec.getup_animates_first and 0 or 1
        if dec.getup_exit == "f23_neg" then
          left = flag23_remaining(dec, s, { "getup" }, true, off)
        elseif dec.getup_exit == "f23_zero" then
          left = flag23_remaining(dec, s, { "getup" }, false, off)
        end
      end
    end
    local whole = dec.anims.getup and dec.anims.getup.ticks or nil
    add(lane(WakeupModel.KIND.getup, "getup", left or whole,
             { exact = left ~= nil, pending = left == nil }))
    -- The get-up ENDS by writing REVERSAL = 5 (0x039178 / 0x024CD2), so the
    -- window opens where the get-up finishes rather than alongside it.
    add(lane(WakeupModel.KIND.reversal, "reversal", REVERSAL_TICKS,
             { pending = true, start = left }))
    out.actionable = { frames = add_known(left, TRAILING_TICK),
                       exact = left ~= nil }
    out.reason = left and why(R.committed, "getup")
                      or why(R.pending, "getup_remainder")
  elseif dec.multi_segment and landed > dec.slide_state then
    -- STILL ROLLING, between segments. Felicia's roll is two hops with a
    -- re-arm between them, so the phases after her slide are more roll -- not a
    -- recovery, and not the pre-slide state either. Falling through to the
    -- generic branch below labelled them "roll slide, pending, 13 ticks", which
    -- is the slide she has already finished.
    --
    -- No figure: the second hop's remainder IS derivable the same way the
    -- first's is, but which segment is running and how they chain is not
    -- decoded yet, so this says so instead of guessing. [OPEN]
    add(lane(WakeupModel.KIND.roll_slide, "roll (multi-segment)", nil,
             { pending = true }))
    out.actionable = { frames = nil, exact = false }
    out.reason = why(R.unmapped, "multi_segment_roll")
  elseif dec.recovery_state and landed == dec.recovery_state then
    -- PAST the slide: this is the recovery, and the slide is over.
    --
    -- Matched with `>=` this fell into the slide branch, which then ran the
    -- integrator forward from a body already on the ground and reported "roll
    -- slide: 1 tick, exact" for every tick of Bulleta's five-tick recovery. A
    -- confident wrong number, which is the one thing rule 2 exists to stop --
    -- and the countdown probe could not see it, because it only samples ticks
    -- where LANDED_STATE equals the slide phase.
    -- The recovery ends the same way the animation slide does -- the shared
    -- handler's phase 2 is `tst.b 0x21(a6) / bpl`, and so is every other
    -- character's -- so its remainder is the same arithmetic on the same
    -- cursor, and it is EXACT rather than pending. When it expires the handler
    -- writes 0x02020400 and REVERSAL = 5, which is the actionable moment, so
    -- the recovery's remainder IS the time to actionable.
    -- ONLY when this handler's recovery actually waits on ANIM_NEW_FLAG.
    -- Q-Bee's waits on +0x23 instead, and answering from her animation block
    -- put a 53-tick countdown on a phase that measured 16 -- a confident wrong
    -- number derived from an animation the phase is not watching.
    local rkeys = { "roll_recovery_toward", "roll_recovery_away" }
    local left
    if dec.recovery_exit == "anim" then
      left = anim_remaining(dec, s, rkeys)
    else
      local off = dec.recovery_animates_first and 0 or 1
      if dec.recovery_exit == "f23_neg" then
        left = flag23_remaining(dec, s, rkeys, true, off)
      elseif dec.recovery_exit == "f23_zero" then
        left = flag23_remaining(dec, s, rkeys, false, off)
      end
    end
    add(lane(WakeupModel.KIND.roll_recovery, "roll recovery",
             left or recovery_ticks(dec, s.roll_dir),
             { exact = left ~= nil, pending = left == nil }))
    out.actionable = { frames = add_known(left, TRAILING_TICK),
                       exact = left ~= nil }
    out.reason = left and why(R.committed, "roll_recovery")
                      or why(R.pending, "roll_recovery_remainder")
  elseif landed == (dec.slide_state or 6) then
    -- THE SLIDE PHASE, which is NOT always 6. Phase 0 picks its own successor,
    -- so Bishamon slides in 6, Bulleta and Demitri in 4, Lei-Lei in 2. Keyed to
    -- 6 this branch labelled Bulleta's RECOVERY as her slide and never saw the
    -- slide itself.
    local remaining = slide_remaining(dec, s)
    add(lane(WakeupModel.KIND.roll_slide, "roll slide",
             remaining or dec.slide, { exact = remaining ~= nil }))
    -- The recovery begins where the slide ends, so it is offset by whatever is
    -- left of the slide. With no exact remainder there is no honest offset
    -- either, and `pending` already says the start is unknown.
    add(lane(WakeupModel.KIND.roll_recovery, "roll recovery",
             recovery_phase_ticks(dec, s.roll_dir),
             { pending = true, start = remaining }))
    if remaining then
      local total = add_known(add_known(remaining,
                                        recovery_phase_ticks(dec, s.roll_dir)),
                              TRAILING_TICK)
      out.actionable = { frames = total, exact = total ~= nil }
      out.reason = why(R.committed, "roll_slide")
    else
      out.actionable = { frames = nil, exact = false }
      out.reason = why(R.pending, "roll_slide_remainder")
    end
  else
    -- BEFORE THE SLIDE IS ARMED. The roll animation is up, the slide has not
    -- started, and the whole remaining machine is ahead.
    --
    -- This claimed slide + recovery and nothing else, which measured 4 ticks
    -- short of the truth: it omitted the one-tick waits still ahead, the
    -- recovery's exit tick, and the trailing tick. Morrigan's downed machine
    -- runs 48 from here and the projection said 44.
    --
    -- The terms are now the phases themselves, in order, each grounded in a
    -- measurement rather than a constant chosen to make the total land.
    local which = anim_dir(dec, "roll_toward", "roll_away", s.roll_dir)
    local waits = waits_before_slide(dec, landed)
    local rec_span = recovery_phase_ticks(dec, s.roll_dir)

    add(lane(WakeupModel.KIND.roll_slide, "roll slide", dec.slide,
             { pending = true, start = waits }))
    -- The recovery's start IS knowable here even though its phase has not
    -- begun: the waits are one tick each and the slide's length is a ROM
    -- constant, so the offset is arithmetic rather than a guess. It stays
    -- `pending` because the START is a projection, not an observation.
    add(lane(WakeupModel.KIND.roll_recovery, "roll recovery", rec_span,
             { pending = true, start = add_known(waits, dec.slide) }))

    local total = which and add_known(add_known(waits, dec.slide), rec_span) or nil
    out.actionable = { frames = total and (total + TRAILING_TICK) or nil,
                       exact = false }
    out.reason = total and why(R.projected, "pre_slide")
                       or why(R.pending, "pre_slide_no_anim")
  end

  -- SPAN IS THE EXTENT, which is where the last segment ENDS -- not the longest
  -- one's length. With every lane starting at 0 those are the same number, which
  -- is why the old form survived; once a chain carries offsets they diverge, and
  -- a span of 24 would clip a 49-tick sequence to its longest link.
  --
  -- Rule 1 is untouched: this is still not a sum. Concurrent windows overlap and
  -- their extent stays the longest of them.
  out.span = 0
  for _, l in ipairs(out.lanes) do
    if l.frames then
      local ends = (l.start or 0) + l.frames
      if ends > out.span then out.span = ends end
    end
  end
  return out
end

return WakeupModel
