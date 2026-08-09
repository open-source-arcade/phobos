--[[
  What is coming, for one player, right now -- whichever side of the hit they
  are on.

  scripts/state/wakeup-model.lua answers this for a player who is DOWNED, to
  the tick, for all fifteen characters. This answers it for the other three
  quarters of a fight: throwing a move, and eating one. It does not replace the
  wakeup model -- it dispatches to it.

  ONE ROLE AT A TIME, AND THAT IS A FACT ABOUT THE GAME, not a simplification.
  Downed, attacking and reacting are different top-level states, so a player is
  in exactly one of them. That is also what keeps the published set inside the
  panel's eight-lane cap without truncating anything that matters.

  THE FOUR RULES ARE THE WAKEUP MODEL'S, CARRIED VERBATIM. Each replaced
  something measurably wrong there and none of them is obvious:

    1. LANES ARE CONCURRENT, never summed. `span` is the extent -- where the
       last segment ENDS -- not the sum of lengths.
    2. A CLAIM IS EXACT OR PENDING. Never a number invented to look precise.
    3. AN UNKNOWN INPUT PROJECTS NOTHING. A neutral player projects no lanes at
       all, and the probes treat that neutral stretch as the control.
    4. AN UNDECODED CASE PROJECTS NOTHING. Where the encoding is not known,
       the lane is drawn and labelled and carries NO figure.

  Rule 4 does the most work here, and where it applies is now WHEN rather than
  whether. A defender's time-to-actionable IS the pushback curve -- exactly, per
  docs/move-record-notes.md Phase 30 -- but only once the curve is WALKING.
  Before that the index sits pinned at the full curve length, which is not an
  estimate of the answer but a different number that looks like one, and
  claiming it overstates by up to +7 (Phase 31). See `walking`.

  THIS FILE PREVIOUSLY TAUGHT THE OPPOSITE, and the correction is worth keeping
  visible. It carried a `then a gap` lane for a supposed unencoded 20/30/38-tick
  wait after the curve, and therefore published no defender figure at all. That
  gap does not exist -- the number came off a stream firing ~1.937x per logic
  tick (Phase 23). So the model was withholding an answer it already held, which
  is the same failure as inventing one, pointed the other way.

  PURE, BY INJECTION, like the wakeup model. `read_byte` is passed in rather
  than reaching for memory.readbyte, so every rule here is testable with
  literals -- including states you cannot reliably produce by playing.
]]

local AnimBlock  = require 'scripts.state.anim-block'
local WakeupModel = require 'scripts.state.wakeup-model'
local MoveData    = require 'scripts.state.move-data'

local PhaseModel = {}

PhaseModel.KIND = {
  startup   = "startup",     -- the box is not out yet
  active    = "active",      -- it is
  recovery  = "recovery",    -- it is not, and you are still committed
  hurt      = "hurt",        -- the reaction animation
  pushback  = "pushback",    -- the curve at 0x027DE4
  blockstun = "blockstun",   -- the countdown on the 0x02246E ladder
  gap       = "gap",         -- known to exist, length NOT known
}

-- ---------------------------------------------------------------------
-- WHY THERE IS NOTHING TO DRAW
-- ---------------------------------------------------------------------
--
-- THE VOCABULARY IS THE WAKEUP MODEL'S, imported rather than restated -- one
-- table, read twice, for the reason `game_memory.lua` owns char ids. That model
-- is required here already and it cannot require this one back, so the lower
-- module is where the codes live. See its REASON block for what each means.
--
-- WHAT THIS IS FOR. A viewer that draws nothing is making a claim, and until
-- now it was making eight different claims with the same zero pixels: a free
-- player, an invulnerable one, a player committed for a length this model
-- cannot derive, a character whose handler is undecoded, a state the ROM has no
-- row for, one of the 25 MOVE_SUBSTATE handlers nobody has decoded, an
-- animation block that could not be walked, and a plain bug. Only the first is
-- good news and only the last is a defect, and they were indistinguishable.
PhaseModel.REASON = WakeupModel.REASON

local why = WakeupModel.why

-- WHAT A PERSON READS. Pure and separate from any drawing, for exactly the
-- reason `PhaseStrip.advantage_text` is: a string built inside a gui call can
-- only be checked with a camera, and this is a string a player would act on.
--
-- TWO FORMS, because the two surfaces have different room. The ImGui panel and
-- the logs get the sentence; the 117px in-game strip gets a token. Both are
-- swept for pairwise distinctness by scripts/tests/phase_reason_spec.lua -- if
-- two codes ever render alike the spec fails, which is the whole point: this
-- file exists because eight states rendered alike.
local REASON_TEXT = {
  committed  = "committed",
  projected  = "projected",
  pending    = "committed, length unknown",
  no_record  = "no ROM row for this input",
  no_handler = "this character is not decoded",
  unmapped   = "state not decoded",
  free       = "free",
  no_block   = "animation block unreadable",
}

-- TOKENS, and the width is a hard constraint rather than a style. The overlay
-- font is a FIXED 11px advance (PhaseStrip.FONT.char_w) on a surface whose
-- usable width the headless rig reports as 117px -- ten characters. The line
-- reads "P1 " plus this, so seven is the budget, and the spec asserts it rather
-- than trusting the count. `ADV P2 ~-99` has already overflowed twice.
--
-- `?` MARKS AN ADMISSION, deliberately and consistently: every token that means
-- "the model cannot say" opens with one, so the three that are not admissions
-- (FREE, and the two committed forms) cannot be mistaken for one at a glance.
local REASON_SHORT = {
  committed  = "BUSY",
  projected  = "SOON",
  pending    = "?LEN",
  no_record  = "?TYPE",
  no_handler = "?CHAR",
  unmapped   = "?STATE",
  free       = "FREE",
  no_block   = "?ANIM",
  -- The two that describe a stretch of the axis rather than a player. `?PAST`
  -- keeps the `?` convention -- it IS an admission, the model saying nothing
  -- about those ticks. `MORE` does not: the claim past the edge is real and
  -- known, it simply does not fit, which is a fact and not a gap.
}

-- `r` is a `lanes()` result's `.reason`, or a bare code string. Returns nil for
-- anything not in the vocabulary -- an unknown code renders as nothing rather
-- than as its own raw name, because a raw name on screen reads as a state.
function PhaseModel.reason_text(r)
  local code = type(r) == "table" and r.code or r
  return REASON_TEXT[code]
end

function PhaseModel.reason_short(r)
  local code = type(r) == "table" and r.code or r
  return REASON_SHORT[code]
end

-- Every code in the vocabulary, in one canonical order, so a sweep cannot
-- silently miss one that was added later.
function PhaseModel.reason_codes()
  return { "committed", "projected", "pending", "no_record",
           "no_handler", "unmapped", "free", "no_block" }
end

PhaseModel.ROLE = {
  none      = "none",
  downed    = "downed",
  attacking = "attacking",
  reacting  = "reacting",
}

-- Status 1 (+0x005) == 0x02 is "Hurt or Block". It is ONE state covering both,
-- and this model does not try to split it -- see the note on `reacting` below.
local STATUS1_HURT_OR_BLOCK = 0x02

-- HOW MANY ACTIVE WINDOWS ARE PUBLISHED, and why there is a cap at all.
--
-- The panel holds eight lanes per player (VSAV_MAX_LANES). Morrigan's 13-hit
-- super would want fifteen lanes on its own -- startup, thirteen windows and a
-- recovery -- so something must give. Truncating in the BINDING is silent from
-- the model's point of view; truncating here is not, because `windows_dropped`
-- comes back with the answer and the strip renders it.
--
-- CLAUDE.md: no silent caps. A bounded view that does not say it is bounded
-- reads as complete coverage.
local MAX_WINDOWS = 5

local function lane(kind, label, frames, opts)
  opts = opts or {}
  return {
    kind    = kind,
    label   = label,
    frames  = frames,             -- nil means "not known", never 0-as-unknown
    start   = opts.start or 0,    -- ticks from NOW until this segment begins
    pending = opts.pending or false,
    exact   = opts.exact or false,
  }
end

PhaseModel.lane = lane

-- ---------------------------------------------------------------------
-- Which machine is this player in
-- ---------------------------------------------------------------------

-- ORDER MATTERS. A downed player can read Status 1 == 0x02 as well, and the
-- knockdown machines are the more specific answer -- so they are asked first,
-- and the wakeup model (which already models them exactly) wins.
function PhaseModel.role(s)
  s = s or {}
  local sub = s.substate
  if sub == WakeupModel.SUBSTATE.knockdown or sub == WakeupModel.SUBSTATE.downed then
    return PhaseModel.ROLE.downed
  end
  if (s.attacking or 0) ~= 0 then return PhaseModel.ROLE.attacking end
  if (s.st2 or 0) == STATUS1_HURT_OR_BLOCK then return PhaseModel.ROLE.reacting end
  return PhaseModel.ROLE.none
end

-- ---------------------------------------------------------------------
-- The defender's pushback curve
-- ---------------------------------------------------------------------

-- Frames of curve still ahead, or nil.
--
-- The curve is selected by MOVE_STRENGTH_RECEIVED (+0x059) and walked by
-- PUSHBACK_TIMER (+0x164), which ASCENDS -- it is an index, not a countdown,
-- and reading it as one gives a number that shrinks when it should grow. The
-- run ends at the curve's first NEGATIVE byte, which is why the tables in
-- move-data.lua are already cut there.
--
-- This IS a derivation, not an estimate: both terms are the game's own.
-- HAS THE CURVE WALK ACTUALLY STARTED?
--
-- [ROM] The walk lives in one place: `addq.w #1, 0x164(a6)` at 0x027E06, inside
-- HitState_PushBack (0x027DE4). Nothing else in the image advances the index.
-- Reaching that instruction means passing four nested dispatches:
--
--   Status1_2      0x0237C6  on +0x005 == 2   (the reacting role itself)
--     0x0247F2               on +0x006 == 2   <- THE GATE
--       0x024A22             on +0x140 in {0, 2, 8}
--         0x024A3A           on +0x007 in {0, 2}
--
-- WHY THIS MATTERS ENOUGH TO READ FOUR BYTES. Before the walk begins the index
-- sits at 0, so `#curve - index` returns the FULL curve length -- and that is
-- not an estimate of the answer, it is a different number that happens to look
-- like one. Phase 31 measured the resulting overstatement at up to +7, always
-- in the direction that makes the defender look more helpless than they are.
--
-- +0x006 IS THE LOAD-BEARING ONE; the other two make it exact for two byte
-- reads. Note +0x007 includes 0, not just 2: 0x024A36 is a bare
-- `addq.b #2, 0x7(a6)` that FALLS THROUGH into the walk.
--
-- DO NOT gate on `PUSHBACK_TIMER > 0` -- pinned and the first walking tick are
-- both index 0 and byte-identical, so that test cannot separate them. And do
-- not gate on BLOCK_STUN_TIMER: nothing in this machine reads it.
local function walking(s)
  if (s.status2 or 0) ~= 0x02 then return false end
  local sub = s.substate or 0
  if sub ~= 0x00 and sub ~= 0x02 and sub ~= 0x08 then return false end
  local landed = s.landed or 0
  return landed == 0x00 or landed == 0x02
end

PhaseModel.walking = walking

local function curve_for(s)
  local st = s.strength
  if type(st) ~= "number" then return nil end
  return MoveData.pushback_curves and MoveData.pushback_curves[st] or nil
end

-- Ticks of curve still ahead, ONLY once the walk has started. nil otherwise --
-- see `walking` above for why a full-curve reading is not a usable answer.
local function pushback_remaining(s)
  local curve = curve_for(s)
  if not curve then return nil end
  if not walking(s) then return nil end
  local i = s.pushback
  if type(i) ~= "number" or i < 0 then return nil end
  local left = #curve - i
  -- 0 IS AN ANSWER HERE, and it is the one Phase 30 settled: the defender
  -- becomes actionable EXACTLY when the curve is exhausted, so at index ==
  -- length they are free on this tick and the honest remainder is zero.
  --
  -- This returned nil there at first, collapsing "free now" into "cannot say"
  -- -- and a live run caught it as 1 walking tick of 20 disagreeing. Elsewhere
  -- in this model 0 is banned as a length because a zero-length LANE reads as
  -- "free next tick"; that rule is about lanes, and the caller below skips
  -- drawing one. It is not a reason to lie about the count.
  if left < 0 then return nil end
  return left
end

PhaseModel.pushback_remaining = pushback_remaining

-- WHAT THE DEFENDER IS WAITING FOR BEFORE THE WALK BEGINS.
--
-- [ROM] 0x0243E4 is the +0x006 == 0 handler and it is a HIT-FREEZE loop:
-- it counts HITFREEZE_TIMER (+0x05C) down and, on the tick it reaches zero,
-- does `addq.b #2, 0x6(a6)` -- which is exactly the transition that opens the
-- gate above. So the pinned window is not unknowable: it is `freeze` ticks of
-- waiting, and then the whole curve.
--
-- This answers the `[OPEN]` docs/move-record-notes.md Phase 31 left --
-- "what moves Status 2 from 0x00 to 0x02?" -- and its own log agrees: the
-- index starts moving at tick 40, the tick after hitfreeze reads 1 at tick 39.
--
-- `[OPEN]` THE SUM IS NOT VERIFIED. Against Phase 31's log `freeze + #curve`
-- gives 19 where the truth was 17, and 12 where it was 11 -- the right shape
-- and the right order, but not exact, and that log was taken on the doubled
-- clock. So this is offered NOT exact until a probe checks it on the tick
-- clock. Claiming it exact would be inventing precision, which is rule 2.
local function until_walk_starts(s)
  local f = s.freeze
  if type(f) ~= "number" or f <= 0 then return nil end
  return f
end

-- THE `then a gap` LANE AND ITS RATIONALE LIVED HERE, and both are gone.
--
-- It described "the gap between the pushback curve ending and the defender
-- actually being able to act", MEASURED at 20/30/38 for Demitri and with an
-- encoding nobody could find -- seven strength-scaling fields in the move
-- record surveyed, +0x1C disconfirmed at its only read site.
--
-- Nobody could find the encoding because THE GAP IS NOT REAL. Phase 30 of
-- docs/move-record-notes.md: "the defender becomes actionable exactly when the
-- pushback curve is exhausted. There is no separate recovery timer, which is
-- why four phases of looking for one found nothing." The 20/30/38 came off the
-- doubled clock; the corrected figures are the curve lengths themselves.
--
-- Kept as a note rather than deleted because that rationale sent a later
-- session hunting the ROM for it, and excluded two candidate mechanisms from
-- the instructions before anyone read Phase 30.

-- ---------------------------------------------------------------------
-- The model
-- ---------------------------------------------------------------------

-- `s` is one observed tick in the shape scripts/state/observers.lua produces
-- for Observers.PHASES:
--   char, substate, landed, attacking, st2, anim, anim_t, pushback, strength,
--   blockstun, ... plus everything WakeupModel.lanes reads.
--
-- `read_byte` reads ROM/RAM by hardware address, for walking the animation
-- block. Omit it and every block-derived lane is withheld rather than guessed
-- -- which is what a caller running off-emulator gets, correctly.
--
-- Returns { lanes, span, actionable, role, windows_dropped }.
function PhaseModel.lanes(s, read_byte)
  s = s or {}
  local role = PhaseModel.role(s)
  local R = PhaseModel.REASON
  local out = { lanes = {}, span = 0, actionable = nil, role = role,
                windows_dropped = 0, reason = why(R.free, "neutral") }

  -- Rule 3. A neutral player projects nothing, and that is not an empty
  -- result to be tidied away -- it is the control every probe here leans on.
  -- "There were lanes during the move" is worth nothing unless their ABSENCE
  -- was observed first.
  --
  -- BUT "NOTHING TO DRAW" IS NOT ALWAYS "FREE", and this is where the two used
  -- to be collapsed. `role` is `none` whenever IS_ATTACKING is clear, Status 1
  -- is not 2, and MOVE_SUBSTATE is not 4 or 10 -- which includes being in any
  -- of the 25 undecoded MOVE_SUBSTATE handlers. The wakeup model already
  -- distinguishes those, so its verdict is taken rather than overwritten with a
  -- cheerful "free".
  if role == PhaseModel.ROLE.none then
    local w = WakeupModel.lanes(s)
    if w.reason and w.reason.code ~= R.free then out.reason = w.reason end
    return out
  end

  -- The downed machines are already modelled to the tick. Delegating rather
  -- than re-deriving is the whole reason that model is pure.
  if role == PhaseModel.ROLE.downed then
    local w = WakeupModel.lanes(s)
    w.role = role
    w.windows_dropped = 0
    -- Belt and braces: a branch added there without a reason must not arrive
    -- here as nil and render as "nothing at all".
    w.reason = w.reason or why(R.pending, "downed_unreasoned")
    return w
  end

  local add = function(l) out.lanes[#out.lanes + 1] = l end
  local ahead = read_byte and AnimBlock.ahead(read_byte, s.anim, s.anim_t) or nil

  -- A truncated walk means the cursor is not a frame boundary, or the pointer
  -- was sampled mid-write. Withhold everything block-derived; do not fall back
  -- to a plausible shape.
  if ahead and ahead.truncated then ahead = nil end

  -- DOES THIS ANIMATION'S END TELL YOU WHEN THE ATTACKER IS FREE?
  --
  -- Two things have to be true, and the second was missed the first time.
  --
  -- 1. The animation must actually END here -- a 0x80 is a GOTO and the engine
  --    keeps playing. `ahead.ends_here`. See docs/move-extent-decoded.md #2.
  --
  -- 2. THE ATTACKER MUST BE ON THE GROUND. `[MEASURED 2026-08-08]`, run
  --    special_extent-20260808-232628. An AIRBORNE attack ends when the
  --    character LANDS, and landing is the physics integrator's business, not
  --    the animation's. Demitri's LP_Demon_Cradle loops out into
  --    Demon_Cradle_Air_Recovery (0x12ED0A), which DOES terminate on a 0x40 --
  --    so `ends_here` alone happily published a figure for it, and that figure
  --    was wrong on 18 of 18 ticks: SHORT BY EXACTLY 2 for fifteen of them
  --    (block_end 16 against 18 truly remaining, 15/13, ... 1/3) and then
  --    INVERTED to +2 and +3 for the last three, when the cursor parks on the
  --    spent terminator and the figure climbs 1 -> 4 -> 4.
  --
  --    A countdown that goes back up is the tell, and it is why this is not a
  --    constant to subtract: the animation is 16 ticks and the move is 18
  --    THIS time, at THIS height. Fired from a jump it would differ again.
  --
  -- phase-feed.lua's own history-ring comment recorded the symptom long before
  -- anyone had the mechanism -- "the airborne `actionable` said 45 against a
  -- true ~117". That is this, at a bigger amplitude.
  --
  -- `air` is already in the observed shape (phase-feed.lua's `observe`), so
  -- this costs nothing and needs no new read.
  local airborne = (s.air or 0) ~= 0
  local names_its_end = ahead and ahead.ends_here and not airborne

  if role == PhaseModel.ROLE.attacking then
    if ahead then
      if ahead.startup then
        add(lane(PhaseModel.KIND.startup, "startup", ahead.startup,
                 { exact = true }))
      end

      local n = #ahead.windows
      local shown = n < MAX_WINDOWS and n or MAX_WINDOWS
      out.windows_dropped = n - shown
      for i = 1, shown do
        local w = ahead.windows[i]
        -- The label names the box, because that is what identifies the hit to
        -- a person and what the move records are indexed by. It deliberately
        -- does NOT name a hit COUNT: inside one contiguous window the box id
        -- can change every frame, and "one window whose hitbox changes shape"
        -- and "N separate hits" are the same bytes. That question is answerable
        -- and is not answered here.
        local label = (n > 1) and ("active %d/%d"):format(i, n) or "active"
        add(lane(PhaseModel.KIND.active, label, w.ticks,
                 { start = w.start, exact = true, pending = w.start > 0 }))
      end

      if ahead.recovery and ahead.recovery > 0 then
        local last = ahead.windows[#ahead.windows]
        -- ONLY A BLOCK THAT ENDS HAS A RECOVERY LENGTH. On a 0x80 the
        -- animation carries on -- usually looping back inside itself -- so
        -- `ahead.recovery` is the ticks to the JUMP, not to being free, and
        -- drawing it with a figure claims the move stops there.
        --
        -- The lane is still drawn, because the player IS in recovery and an
        -- empty strip reads as free. It just carries no number: rule 4, the
        -- same treatment an undecoded handler gets.
        add(lane(PhaseModel.KIND.recovery, "recovery",
                 names_its_end and ahead.recovery or nil,
                 { start = last and (last.start + last.ticks) or 0,
                   exact = names_its_end or false, pending = true }))
      elseif n == 0 and ahead.remaining and ahead.remaining > 0 then
        -- PAST THE LAST ACTIVE FRAME, with nothing else ahead.
        --
        -- `ahead.recovery` is nil here BY DESIGN -- with no window ahead there
        -- is no window to recover FROM, and anim-block is right to withhold it
        -- rather than name a phase relative to something it cannot see.
        --
        -- But an attacker in that state is emphatically not neutral, and this
        -- branch was missing: verify_phase_lanes.lua measured 50 attacking
        -- ticks publishing ZERO lanes, which on screen is indistinguishable
        -- from being free. That is the dangerous direction -- the whole point
        -- of the view is knowing you are still committed.
        --
        -- Everything left in the block is recovery, and its length is exact --
        -- but only if the block is the end of the animation. Same reasoning as
        -- the branch above.
        add(lane(PhaseModel.KIND.recovery, "recovery",
                 names_its_end and ahead.remaining or nil,
                 { exact = names_its_end or false,
                   pending = not names_its_end }))
      end

      -- THE BLOCK'S END IS THE ACTIONABLE MOMENT. `[MEASURED 2026-08-04]`
      --
      -- This was flagged not-exact for a long time, on the grounds that the
      -- published Demitri frame data sits a constant +1 startup / +2 recovery
      -- above the ROM sums and nobody had shown whether that was a counting
      -- convention or three real ticks outside the block.
      --
      -- It is a counting convention, and the measurement needed no constant
      -- subtracted: IS_ATTACKING's OWN run, from its own edge, equals
      -- `block_end` exactly.
      --
      --     5LP  block_end 12  commit 12  delta 0
      --     5MP  block_end 28  commit 28  delta 0
      --     5HP  block_end 36  commit 36  delta 0
      --
      -- scripts/probes/wakeup/investigate_attacker_actionable.lua. Corroborated
      -- across ten characters and 358 attacking ticks by verify_phase_lanes.lua,
      -- which scores the projection against the attack run per tick, 0 wrong.
      --
      -- WHY THE EARLIER RUNS COULD NOT SETTLE IT: they used "hold UP and watch
      -- AIR_STATE flip" as ground truth, which measures when a JUMP comes out --
      -- this plus prejump. Prejump is per-character, so the answer depended on a
      -- constant nobody had measured in that rig, and three runs went into
      -- subtracting it. A different observable has no such confound.
      --
      -- `block_end`, NOT `remaining`: the cursor sits on a 0x40 terminator for
      -- its duration plus one, so the duration sum is one short of when the
      -- move actually ends.
      --
      -- AND ONLY WHEN THE BLOCK IS THE END OF THE ANIMATION. `[ROM]`
      -- docs/move-extent-decoded.md. Every measurement above was taken on
      -- Demitri's normals, and all thirty of those end on a 0x40 where
      -- `block_end` is right. A 0x80 is a GOTO -- the engine follows a pointer
      -- and keeps animating -- so `block_end` there is when ANIM_NEW_FLAG first
      -- goes negative, which the attack machine is free to ignore. 369 of the
      -- 394 non-terminating attack blocks jump back INSIDE themselves, so the
      -- animation is an infinite loop and there is no length to publish at all:
      -- a Demon Cradle ends when Demitri LANDS, which is physics and is not in
      -- the animation data.
      --
      -- 394 of 1141 attack blocks (34.5%) are affected -- every one of
      -- Demitri's specials, 6.2% of Sasquatch's blocks and 54.1% of Felicia's.
      -- Until this gate they all published an exact, confident, wrong figure,
      -- and `advantage` below turned it into a wrong frame-advantage number.
      --
      -- THE HONEST ANSWER IS `pending`: committed, length unknown. Withholding
      -- it costs the ADV readout on those moves -- `advantage` refuses when
      -- either term is missing -- and that is the correct trade. A number a
      -- player acts on must not be a guess.
      if ahead.block_end and names_its_end then
        out.actionable = { frames = ahead.block_end, exact = true }
        out.reason = why(R.committed, "attack_block")
      else
        out.actionable = { frames = nil, exact = false }
        out.reason = why(R.pending,
          airborne and "attack_airborne"
          or (ahead.loops and "attack_block_loops" or "attack_block_continues"))
      end
    else
      -- Attacking, but the block could not be read. Say that, rather than
      -- drawing nothing (which would read as neutral) or a shape (which would
      -- be invented).
      add(lane(PhaseModel.KIND.recovery, "attacking", nil, { pending = true }))
      out.actionable = { frames = nil, exact = false }
      -- `read_byte` was absent, or the walk came back truncated. Either way the
      -- block is what could not be read -- NOT the character, and not the state.
      out.reason = why(R.no_block, "attack_block_unreadable")
    end

  elseif role == PhaseModel.ROLE.reacting then
    -- HURT AND BLOCK ARE ONE STATE HERE, and splitting them is not attempted.
    -- Status 1 == 0x02 covers both; memory-map.lua records that they are
    -- separated by ACTION_STATE, and that ACTION_STATE's own two values are
    -- named inconsistently between the map and the ROM -- an [OPEN] this model
    -- has no need to resolve, because every lane below is keyed on a byte that
    -- means the same thing either way.
    if ahead and ahead.remaining then
      add(lane(PhaseModel.KIND.hurt, "reaction", ahead.remaining,
               { exact = true }))
    end

    -- THE PUSHBACK CURVE, AND WHERE ON THE AXIS IT ACTUALLY SITS.
    --
    -- This lane used to be emitted with the default `start = 0` and
    -- `exact = true` whenever a curve existed, which claimed the curve was
    -- running NOW even while it was still pinned. That is where the +7 lived:
    -- not in a missing gap after the curve, but in the lane asserting the curve
    -- had begun when hit-freeze was still counting.
    local curve = curve_for(s)
    local pb = pushback_remaining(s)
    if pb then
      -- Walking: exact, running now, and per Phase 30 this IS time-to-actionable.
      -- A zero-length lane is not drawn -- it would read as "free next tick"
      -- when the truth is "free now" -- but the CLAIM is still made.
      if pb > 0 then
        add(lane(PhaseModel.KIND.pushback, "pushback", pb, { exact = true }))
      end
      out.actionable = { frames = pb, exact = true }
      out.reason = why(R.committed, "pushback_walking")
    elseif curve then
      -- Pinned: the whole curve is ahead, and it starts when hit-freeze ends.
      local wait = until_walk_starts(s)
      add(lane(PhaseModel.KIND.pushback, "pushback", #curve,
               { start = wait or 0, exact = true, pending = true }))
      if wait then
        -- Offered, flagged NOT exact -- the sum is the right shape and is
        -- unverified on the tick clock. See until_walk_starts.
        out.actionable = { frames = wait + #curve, exact = false }
      else
        out.actionable = { frames = nil, exact = false }
      end
      out.reason = why(R.projected, "pushback_pinned")
    else
      -- REACTING, AND THE CURVE IS UNKNOWN. This is the state the user is in
      -- when they have BLOCKED and are locked in: Status 1 == 2, no curve
      -- resolvable from MOVE_STRENGTH_RECEIVED. Before this it produced an
      -- empty strip, which on screen says "you are free" to someone who is not.
      --
      -- The reaction and block-stun lanes below may still fire; the code says
      -- what is missing, and `PhaseStrip` only shows it when nothing is drawn.
      out.reason = why(R.no_record, "pushback_strength")
    end

    -- A genuine countdown on the shared decrement ladder, so the value IS
    -- ticks remaining. It is NOT time-to-actionable, and the two must not be
    -- collapsed: the timer's duration is the same across strengths and the
    -- recovery gap is not.
    local bs = s.blockstun
    if type(bs) == "number" and bs > 0 then
      add(lane(PhaseModel.KIND.blockstun, "blockstun", bs, { exact = true }))
    end

    -- THERE IS NO `then a gap` LANE ANY MORE, and its removal is the point.
    --
    -- It existed to say "after all that, an unencoded wait of 20 to 38 ticks",
    -- and no such wait exists. docs/move-record-notes.md Phase 30 settled it:
    -- the defender becomes actionable EXACTLY when the pushback curve is
    -- exhausted -- index 11/16/20 against curve lengths 11/16/20 at the last
    -- stunned tick, then 6/6 across two defenders. The 20/30/38 figure came off
    -- the doubled clock (Phase 23) and should never have existed.
    --
    -- Drawing it cost more than a stray lane: because the model believed a
    -- large unknown followed the curve, it refused to publish ANY
    -- time-to-actionable for a defender -- while already holding the exact
    -- answer in `pushback_remaining`. Withholding what you can compute is the
    -- same failure as inventing what you cannot, pointed the other way.
  end

  -- ONE INVARIANT, AND IT IS THE ONE THAT MATTERS: `free` means NO LANE.
  --
  -- Every other code says "committed, and here is what is missing". If a branch
  -- above ever publishes lanes while leaving the code at `free`, the strip would
  -- draw bars under the word FREE -- which is the two-surfaces-disagreeing bug
  -- one level down. Asserted in phase_reason_spec.lua as well as fixed here.
  if #out.lanes > 0 and out.reason and out.reason.code == R.free then
    out.reason = why(R.committed, "lanes_published")
  end

  -- SPAN IS THE EXTENT -- where the last segment ends, not the longest one's
  -- length. Rule 1 is untouched: this is still not a sum, and concurrent lanes
  -- sharing a start of 0 still take the longest of them.
  for _, l in ipairs(out.lanes) do
    if l.frames then
      local ends = (l.start or 0) + l.frames
      if ends > out.span then out.span = ends end
    end
  end
  return out
end

-- ---------------------------------------------------------------------
-- Frame advantage
-- ---------------------------------------------------------------------

-- HOW MUCH SOONER THE ATTACKER ACTS THAN THE DEFENDER, in ticks.
--
-- docs/move-record-notes.md Phase 21 named this "the single highest-value thing
-- left in this document" and could not build it, for two stated reasons -- no
-- reliable end-of-animation rule, and slot reuse making phases ambiguous. Both
-- are gone (the +0x01 terminator rule; _anim_windows keyed by block address),
-- so both terms are now derivable per tick.
--
--   positive  the attacker recovers FIRST and is that many ticks ahead
--   zero      both free on the same tick
--   negative  the defender recovers first -- the attacker is punishable
--
-- IT IS WITHHELD ENTIRELY IF EITHER SIDE IS. A difference is only as good as
-- its weaker term, and this one has a specific weak case: while hit-freeze is
-- counting, the defender's figure is `freeze + curve` and NOT exact, so the
-- advantage would inherit that. `moves-panel.lua` shipped a "stun difference"
-- line for a long time precisely because it could not do this honestly; the
-- fix is not to relabel that number but to refuse when a term is missing.
--
-- BOTH ARGUMENTS ARE `PhaseModel.lanes` RESULTS, so this composes with whatever
-- role each player is in -- including a DOWNED defender, whose figure comes
-- from the wakeup model. Returns nil, or { frames, exact }.
function PhaseModel.advantage(attacker, defender)
  if not (attacker and defender) then return nil end
  local a = attacker.actionable
  local d = defender.actionable
  if not (a and d) then return nil end
  if a.frames == nil or d.frames == nil then return nil end
  return {
    frames = d.frames - a.frames,
    -- Exact only when BOTH are. One estimated term makes the difference an
    -- estimate, and an advantage figure that looks precise is worse than none:
    -- it is the number a player would actually act on.
    exact  = (a.exact and d.exact) or false,
  }
end

-- WHICH SIDE IS THE ATTACKER, and the advantage oriented to them.
--
-- `PhaseModel.advantage` cannot be called without first answering "attacker
-- relative to whom", and that decision was the only thing standing between the
-- figure existing and it being displayable. It lives here rather than in the
-- feed or the strip because it is a rule about the game, it is the kind of rule
-- that gets it backwards silently, and here it can be specced offline.
--
-- Takes two `PhaseModel.lanes` results, P1's and P2's. Returns nil, or
-- { attacker = 1|2, frames, exact } where `frames` is from the ATTACKER's point
-- of view -- positive means they recover first.
--
-- IT REFUSES A TRADE. If both sides are attacking there is no single "the
-- attacker", and picking one would publish a number whose sign depends on an
-- arbitrary choice this function made -- the failure mode being that it looks
-- like an answer. Neither side attacking is not an exchange at all.
--
-- A defender in ROLE.none needs no special case: `lanes` returns with no
-- `actionable`, so `advantage` already withholds.
function PhaseModel.exchange(m1, m2)
  if not (m1 and m2) then return nil end
  local A = PhaseModel.ROLE.attacking
  local a1, a2 = m1.role == A, m2.role == A
  if a1 == a2 then return nil end          -- both, or neither
  local atk, def, who
  if a1 then atk, def, who = m1, m2, 1 else atk, def, who = m2, m1, 2 end
  local adv = PhaseModel.advantage(atk, def)
  if not adv then return nil end
  return { attacker = who, frames = adv.frames, exact = adv.exact }
end

-- THE SAME EXCHANGE, READ FROM ONE PLAYER'S SEAT.
--
-- `exchange` orients its figure to whoever is ATTACKING, which is the right
-- answer for a neutral record and the wrong one to read mid-match: the sign
-- flips depending on who happened to swing, so the number cannot be glanced at.
-- A player wants "am I plus or minus", and that question has a fixed subject.
--
-- So this re-seats it. +5 for the attacker IS -5 for the defender -- the same
-- fact stated from the other chair -- and the negation is exact rather than an
-- estimate, so `exact` carries through untouched.
--
-- `player` is 1 or 2. Returns nil, or { frames, exact, attacking }. `attacking`
-- is carried because the sign alone cannot distinguish "I attacked and came out
-- plus" from "I blocked and came out plus", and those call for opposite
-- decisions at the same number.
function PhaseModel.advantage_for(ex, player)
  if not (ex and ex.frames and ex.attacker and player) then return nil end
  local mine = (ex.attacker == player)
  return {
    frames    = mine and ex.frames or -ex.frames,
    exact     = ex.exact or false,
    attacking = mine,
  }
end

return PhaseModel
