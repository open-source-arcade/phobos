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

  Rule 4 does the most work here, and in one specific place: the defender's gap
  between the pushback curve ending and actually being able to act. It is
  MEASURED at 20/30/38 ticks for Demitri's three strengths and its encoding is
  [OPEN] (docs/hit-interactions-handoff.md). One character's three numbers is
  exactly the shape of generalisation this project has had to retract before,
  so that lane says "then a gap" and offers nothing else. See TO_ACTIONABLE.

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
local function pushback_remaining(s)
  local st = s.strength
  if type(st) ~= "number" then return nil end
  local curve = MoveData.pushback_curves and MoveData.pushback_curves[st]
  if not curve then return nil end
  local i = s.pushback
  if type(i) ~= "number" or i < 0 then return nil end
  local left = #curve - i
  if left <= 0 then return nil end
  return left
end

PhaseModel.pushback_remaining = pushback_remaining

-- WHAT IS DELIBERATELY NOT COMPUTED HERE.
--
-- The gap between the pushback curve ending and the defender actually being
-- able to act is real, it is large, and it is where all the strength scaling
-- lives: MEASURED at 20 / 30 / 38 ticks for light / medium / heavy against
-- Demitri, while the block-stun timer's own duration (28) does not change
-- across strengths at all -- which is the opposite of the obvious assumption.
--
-- Its ENCODING is unknown. Seven strength-scaling fields in the 32-byte move
-- record were surveyed and none of them is it; +0x1C looked like it and was
-- DISCONFIRMED by instrumenting its only read site.
--
-- So: three numbers, one character, no encoding. Publishing them as a
-- countdown would be one character's arrangement presented as a property of
-- the game -- rule 4, and the exact shape of every generalisation this project
-- has had to retract. The lane is drawn, labelled, and carries no figure.
local TO_ACTIONABLE = "then a gap"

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
  local out = { lanes = {}, span = 0, actionable = nil, role = role,
                windows_dropped = 0 }

  -- Rule 3. A neutral player projects nothing, and that is not an empty
  -- result to be tidied away -- it is the control every probe here leans on.
  -- "There were lanes during the move" is worth nothing unless their ABSENCE
  -- was observed first.
  if role == PhaseModel.ROLE.none then return out end

  -- The downed machines are already modelled to the tick. Delegating rather
  -- than re-deriving is the whole reason that model is pure.
  if role == PhaseModel.ROLE.downed then
    local w = WakeupModel.lanes(s)
    w.role = role
    w.windows_dropped = 0
    return w
  end

  local add = function(l) out.lanes[#out.lanes + 1] = l end
  local ahead = read_byte and AnimBlock.ahead(read_byte, s.anim, s.anim_t) or nil

  -- A truncated walk means the cursor is not a frame boundary, or the pointer
  -- was sampled mid-write. Withhold everything block-derived; do not fall back
  -- to a plausible shape.
  if ahead and ahead.truncated then ahead = nil end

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
        add(lane(PhaseModel.KIND.recovery, "recovery", ahead.recovery,
                 { start = last and (last.start + last.ticks) or 0,
                   exact = true, pending = true }))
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
        -- Everything left in the block is recovery, and its length is exact.
        add(lane(PhaseModel.KIND.recovery, "recovery", ahead.remaining,
                 { exact = true }))
      end

      -- THE BLOCK'S END, WHICH IS NOT PROVABLY THE ACTIONABLE MOMENT.
      --
      -- `remaining` is exact -- it is a sum over the game's own frame
      -- durations. What is [OPEN] is whether being actionable coincides with
      -- it. The published frame data for nine Demitri normals is a CONSTANT
      -- +1 startup / +2 recovery against these sums, with active frames
      -- matching exactly nine times out of nine, and two readings fit that
      -- equally well: a counting convention (numbering from the input frame,
      -- plus two frames of returning to neutral), or three REAL ticks outside
      -- the block. ROM cannot separate them; a tick-counting run can, and
      -- scripts/probes/wakeup/investigate_attacker_actionable.lua is written to.
      --
      -- So the figure is offered and marked NOT exact. Claiming exactness
      -- would settle an open question by assertion, and claiming nothing would
      -- withhold a number that is right to within a constant and that the
      -- lanes above already show in full.
      -- `block_end`, NOT `remaining`: the cursor sits on a 0x40 terminator for
      -- its duration plus one, so the duration sum is one short of when the
      -- move actually ends. [MEASURED] both directions -- see anim-block.lua.
      if ahead.block_end then
        out.actionable = { frames = ahead.block_end, exact = false }
      end
    else
      -- Attacking, but the block could not be read. Say that, rather than
      -- drawing nothing (which would read as neutral) or a shape (which would
      -- be invented).
      add(lane(PhaseModel.KIND.recovery, "attacking", nil, { pending = true }))
      out.actionable = { frames = nil, exact = false }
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

    local pb = pushback_remaining(s)
    if pb then
      add(lane(PhaseModel.KIND.pushback, "pushback", pb, { exact = true }))
    end

    -- A genuine countdown on the shared decrement ladder, so the value IS
    -- ticks remaining. It is NOT time-to-actionable, and the two must not be
    -- collapsed: the timer's duration is the same across strengths and the
    -- recovery gap is not.
    local bs = s.blockstun
    if type(bs) == "number" and bs > 0 then
      add(lane(PhaseModel.KIND.blockstun, "blockstun", bs, { exact = true }))
    end

    -- Rule 4. Drawn where it belongs on the axis -- after the longest known
    -- lane -- with no length, so it reads as "and then something, we cannot
    -- say how long" rather than as an absence.
    if #out.lanes > 0 then
      local ends = 0
      for _, l in ipairs(out.lanes) do
        local e = (l.start or 0) + (l.frames or 0)
        if e > ends then ends = e end
      end
      add(lane(PhaseModel.KIND.gap, TO_ACTIONABLE, nil,
               { start = ends, pending = true }))
      -- And therefore no actionable claim at all. The gap is 20 to 38 ticks
      -- against Demitri and unencoded; a total that omits it would be wrong by
      -- most of the answer, in the dangerous direction.
      out.actionable = { frames = nil, exact = false }
    end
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

return PhaseModel
