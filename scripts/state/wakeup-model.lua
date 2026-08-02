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

    4. AN UNDECODED HANDLER PROJECTS NOTHING CHARACTER-SPECIFIC. Roll_Handlers
       (0x0BD47A) has 11 distinct handlers for 16 characters and exactly ONE of
       them has been read -- Morrigan's. The others may use different animation
       lengths, a different slide, or a different phase order. Every
       generalisation this project has had to retract was one character's
       arrangement published as a property of the game, so the model reports
       `handler_known = false` and withholds the figure rather than assuming
       Morrigan's numbers travel.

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
WakeupModel.SUBSTATE = { block = 2, knockdown = 4, downed = 10 }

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
  local rec = h and Rom.DECODED[h] or nil
  if not rec then return nil, h end
  -- Ids 0x10-0x1F are alias slots that mostly dispatch to their base
  -- character's handler, so they inherit that character's record. Mostly, not
  -- always: id 24 (0x18) points at 0x053CC0, a TWELFTH handler that no base
  -- slot uses -- so the alias is confirmed against the dispatch table rather
  -- than assumed from the id, and 24 correctly resolves to nothing.
  local per = rec.chars and rec.chars[char_id]
  if not per and char_id >= 16 and char_id <= 31 then
    local base = char_id - 16
    if Rom.HANDLERS[base + 1] == h then per = rec.chars and rec.chars[base] end
  end
  if not per then return nil, h end
  return {
    kind            = rec.kind,
    slide_state     = rec.slide_state,
    roll_next_state = rec.roll_next_state,
    n_phases        = rec.n_phases,
    y_vel           = rec.y_vel,
    y_acc           = rec.y_acc,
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
-- The model
-- ---------------------------------------------------------------------

local function lane(kind, label, frames, opts)
  opts = opts or {}
  return {
    kind    = kind,
    label   = label,
    frames  = frames,       -- nil means "length not known", never 0-as-unknown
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
  local out = {
    lanes = {}, span = 0, actionable = nil,
    handler = nil, handler_known = false, phase = "none",
  }

  local dec, handler = WakeupModel.decoded_for(s.char)
  out.handler = handler
  out.handler_known = dec ~= nil

  local sub = s.substate
  -- Rule 3: a player who is not in one of these machines projects nothing.
  if sub ~= WakeupModel.SUBSTATE.knockdown and sub ~= WakeupModel.SUBSTATE.downed then
    return out
  end

  local rolling = (s.roll_dir or 0) ~= 0
  local add = function(l) out.lanes[#out.lanes + 1] = l end

  -- ---- airborne: substate 4 with AIR_STATE set
  if sub == WakeupModel.SUBSTATE.knockdown and (s.air or 0) ~= 0 then
    out.phase = "airborne"
    local a = airborne_for(s.kd_type)
    if a and a.launch then
      -- NO LENGTH IS CLAIMED, and that is a correction, not caution.
      --
      -- The integration predicts launch 34 + bounce 11 for type 0. A per-tick
      -- recording of exactly that knockdown (scripts/probes/wakeup/record_wakeup.ndjson,
      -- kd_type 0) shows TWO airborne runs of 45 and 11 ticks, separated by a
      -- 7-tick ground contact. The bounce matches exactly; the launch does not.
      --
      -- Worse, the earlier "45 ticks, delta 0" result was a FALSE CONFIRMATION:
      -- that probe measured the first AIR_STATE run only, and 34 + 11 happens
      -- to equal 45, so a wrong decomposition matched a right-looking total.
      -- Only per-tick sampling separated the two arcs and exposed it.
      --
      -- So the lane is drawn but carries no figure until the launch
      -- integration is re-derived. Rule 2: pending, never a plausible number.
      add(lane(WakeupModel.KIND.airborne, "airborne", nil, { pending = true }))
      out.actionable = { frames = nil, exact = false }
    end
    -- No `a` -> unknown knockdown type -> no lane at all (rule 3).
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
    elseif table_len then
      add(lane(WakeupModel.KIND.downtime, "down", table_len, { pending = true }))
    end

    -- What comes after the countdown is only knowable for a decoded handler.
    if dec then
      local after, dispatch
      if rolling then
        after = dec.slide + dec.anims.roll_recovery.ticks
        dispatch = DISPATCH_ROLL
        add(lane(WakeupModel.KIND.roll_slide, "roll slide", dec.slide, { pending = true }))
        add(lane(WakeupModel.KIND.roll_recovery, "roll recovery",
                 dec.anims.roll_recovery.ticks, { pending = true }))
      else
        after = dec.anims.getup.ticks
        dispatch = DISPATCH_GETUP
        add(lane(WakeupModel.KIND.getup, "getup", dec.anims.getup.ticks, { pending = true }))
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
    end
    out.span = 0
    for _, l in ipairs(out.lanes) do
      if l.frames and l.frames > out.span then out.span = l.frames end
    end
    return out
  end

  -- ---- substate 10: the downed/getup machine, per-character from here
  out.phase = rolling and "roll" or "getup"
  if not dec then
    -- Rule 4 again, and the important case: this is where Morrigan's numbers
    -- would silently be applied to fifteen other characters.
    out.actionable = { frames = nil, exact = false }
    return out
  end

  local landed = s.landed or 0
  if not rolling then
    -- phase 0 -> anim 0x44, phase 2 waits for it to finish.
    add(lane(WakeupModel.KIND.getup, "getup", dec.anims.getup.ticks, { exact = true }))
    add(lane(WakeupModel.KIND.reversal, "reversal", REVERSAL_TICKS, { pending = true }))
    out.actionable = { frames = dec.anims.getup.ticks, exact = false }
  elseif landed >= 6 then
    -- phase 6: the slide is running and +0x26 is its countdown, so what
    -- remains IS known exactly -- the one place in the roll where it is.
    local remaining = (type(s.timer) == "number" and s.timer > 0) and s.timer or nil
    add(lane(WakeupModel.KIND.roll_slide, "roll slide",
             remaining or dec.slide, { exact = remaining ~= nil }))
    add(lane(WakeupModel.KIND.roll_recovery, "roll recovery",
             dec.anims.roll_recovery.ticks, { pending = true }))
    if remaining then
      out.actionable = { frames = remaining + dec.anims.roll_recovery.ticks, exact = true }
    else
      out.actionable = { frames = nil, exact = false }
    end
  else
    -- phases 0/4: the roll animation is up but the slide has not been armed.
    local which = (s.roll_dir or 0) > 0 and dec.anims.roll_toward or dec.anims.roll_away
    add(lane(WakeupModel.KIND.roll_slide, "roll slide", dec.slide, { pending = true }))
    add(lane(WakeupModel.KIND.roll_recovery, "roll recovery",
             dec.anims.roll_recovery.ticks, { pending = true }))
    out.actionable = { frames = which and (dec.slide + dec.anims.roll_recovery.ticks) or nil,
                       exact = false }
  end

  out.span = 0
  for _, l in ipairs(out.lanes) do
    if l.frames and l.frames > out.span then out.span = l.frames end
  end
  return out
end

return WakeupModel
