--[[
  Q-Bee's Float -- the apex hover -- decoded from ROM.  `[ROM 2026-08-06]`

  Full writeup, with every claim tagged and the disassembly it came from:
  docs/qbee-float-decoded.md.  Re-derive and audit this file against the
  program image with:

      python3 tools/qbee_float_from_rom.py            # decode + audit
      python3 tools/qbee_float_from_rom.py --check    # exit 1 on disagreement

  WHAT FLOAT IS.  Float is a distinct value of `Player.LANDED_STATE` (+0x007),
  not a modifier on the airborne state.  Airborne is LANDED_STATE 2; Float is
  LANDED_STATE 0x10, which is a different arm of the same jump table -- so
  anything reading LANDED_STATE == 2 to mean "in the air" reports FALSE while
  Q-Bee is floating, even though `AIR_STATE` (+0x038) is still 1.

  IT IS NOT "HOLD UP FROM STANDING".  That is ANAKARIS, not Q-Bee, and the
  distinction is load-bearing -- see docs/qbee-float-decoded.md and the note
  in this repo's CLAUDE.md, which has it the wrong way round.  Q-Bee jumps
  normally; Float can only begin on the ONE tick her jump crosses its apex,
  and only while up is held.  There is no way to enter it from the ground.

  THE THREE THINGS THAT MAKE IT A HOVER.  The state handler (0x022DDA) does
  not call `Physics_IntegrateAndGroundTest`, so gravity is suspended outright
  -- Y_VELOCITY and Y_ACCELERATION are frozen for the whole float, not
  counteracted.  X_POS still accumulates the jump's existing X_VELOCITY, so
  she keeps drifting.  Y_POS receives only a cosmetic triangle wave from
  `BOB`, +/-0.5 px.

  WHICH FLOAT SHE GETS IS DECIDED BY MOMENTUM, NOT BY THE DIRECTION HELD.
  The community wiki says "hold 7/8/9", which reads as though the held
  direction picks the variant.  The ROM picks it from the sign of X_VELOCITY
  against FACING at the apex (0x02746E) -- the held direction only has to
  contain UP.  Holding 7 out of a forward jump still gives the FORWARD float.

  USE

    local Float = require 'scripts.state.qbee-float'

    Float.is_floating(char_id, landed_state)            -- in Float right now?
    Float.can_enter(char_id, y_vel, y_acc, input_held)  -- would it start?
    Float.variant_for(x_vel, facing)                    -- 0 / 1 / 2
    Float.duration_for(variant)                         -- ticks
    Float.apex_tick(y_vel0, y_acc)                      -- when the window is

  All of it is pure: pass values in, get values out.  Nothing here reads
  memory, so it is specced offline (scripts/tests/qbee_float_spec.lua).
  Addresses belong to scripts/state/memory-map.lua and are named, never
  restated, in the comments below.
]]

local QBeeFloat = {}

-- Q-Bee.  The compare is `cmpi.b #0x0C,CHAR_ID` at 0x027446 -- a bare equality
-- against one id, not a mask, so Float is hers alone.  The authoritative
-- id->name map is scripts.utilities.game_memory's `character_names`; the spec
-- checks this constant against it rather than trusting the comment.
QBeeFloat.CHAR_ID = 0x0C

-- Values of Player.LANDED_STATE (+0x007), which is the phase index of
-- whichever sub-state machine is running.  In the airborne machine
-- (0x022A0E, dispatching through the table at 0x022A24) index 8 is Float.
QBeeFloat.LANDED_STATE_FLOAT    = 0x10   -- written by 0x027466
QBeeFloat.LANDED_STATE_AIRBORNE = 0x02   -- restored by 0x022E36 on exit

-- Bit 3 of INPUT_HELD is UP -- see memory-map.lua's INPUT_HELD note, which
-- decodes the whole layout and warns that the direction bits are already
-- facing-normalised.  Hover-Jump tests it as `btst.b #3,+0x123`, the LOW byte
-- of that big-endian word, so as a mask over the word it is 0x0008.
QBeeFloat.UP_BIT_MASK = 0x0008

-- Animation indices passed to LoadNonAttackAnimation (0x027EC8).  Q-Bee's
-- anim table has distinct blocks at both (scripts/state/anim-index.lua, "QB"),
-- where several characters carry an idle placeholder at the same indices.
QBeeFloat.ANIM_FLOAT      = 0x1C   -- loaded on entry, 0x027492
QBeeFloat.ANIM_FLOAT_EXIT = 0x1D   -- loaded on exit,  0x022E3C

-- The two per-character AIR-DASH masks in the same airborne ladder, tested as
-- `btst.l CHAR_ID,Dn`.  Recorded here because they are the only per-character
-- dispatch in that ladder and they answer "who else is special" for the whole
-- cast at once -- Float itself is NOT one of them, it is the bare compare
-- above.  btst.l takes its bit number mod 32, so each mask is a 32-slot
-- roster and the high 16 bits are the unused EX aliases of the low 16.
QBeeFloat.AIR_DASH_MASK_DASH_INPUT = 0x28102810  -- 0x022AF2, via Is_Player_Dashing
QBeeFloat.AIR_DASH_MASK_FLAG_GATED = 0x90009000  -- 0x022B0A, via the +0x113 flag

-- Which float she gets.  Named, because 0/1/2 at a call site is unreadable.
QBeeFloat.VARIANT = { NEUTRAL = 0, FORWARD = 1, BACK = 2 }

-- Ticks of float per variant.  The 3-byte table at 0x027498, copied into
-- +0x026 by the entry action.  FORWARD is the long one, which is why the
-- community wiki describes the forward float as covering half the screen
-- while the neutral and back ones are "rather short" -- an independent
-- source agreeing with the ROM on the ORDER as well as the existence.
QBeeFloat.DURATION_TICKS = { [0] = 24, [1] = 32, [2] = 16 }

-- The Y-offset wave at 0x022E42: 32 signed 16.16 longwords, indexed by
-- `+0x026 & 0x1F`.  Stored 1-based because Lua arrays are; `bob_at` does the
-- conversion, so no caller ever does the arithmetic itself.
--
-- A symmetric triangle, amplitude 0.5 px, summing to exactly zero over the
-- full 32-tick period.  It is a wing-beat, not lift: the vertical motion of a
-- float is decoration.
QBeeFloat.BOB = {
        0,    4096,    8192,   12288,   16384,   20480,   24576,   28672,
    32768,   28672,   24576,   20480,   16384,   12288,    8192,    4096,
        0,   -4096,   -8192,  -12288,  -16384,  -20480,  -24576,  -28672,
   -32768,  -28672,  -24576,  -20480,  -16384,  -12288,   -8192,   -4096,
}

-- Fixed-point scale for every position/velocity field: 65536 == one pixel.
QBeeFloat.ONE_PIXEL = 65536

-- Is this player in Float right now?
--
-- Both arguments matter.  LANDED_STATE 0x10 means Float only inside the
-- AIRBORNE sub-state machine; the same byte is a phase index in the block,
-- knockdown and wakeup machines too (memory-map.lua's LANDED_STATE note), and
-- three unrelated routines write 0x10 into it.  Gating on char_id as well is
-- what keeps this from firing on another character's knockdown phase.
function QBeeFloat.is_floating(char_id, landed_state)
  return char_id == QBeeFloat.CHAR_ID
     and landed_state == QBeeFloat.LANDED_STATE_FLOAT
end

-- Is up held, given a raw INPUT_HELD word?
function QBeeFloat.holds_up(input_held)
  if type(input_held) ~= "number" then return false end
  return math.floor(input_held / QBeeFloat.UP_BIT_MASK) % 2 == 1
end

-- Is this the apex tick -- the one tick a jump's Y velocity crosses zero?
--
-- Straight off 0x02744E..0x027458, and the boundary cases are the whole
-- point.  `bpl` skips on ZERO as well as positive, so a tick where Y velocity
-- is exactly 0 is NOT the apex; `bmi` skips only on strictly negative, so the
-- previous tick's velocity being exactly 0 IS allowed.  Q-Bee's back jump
-- lands exactly on that seam (565248 - 23*24576 == 0), so getting the two
-- comparisons the same way round would move her back-jump window by a tick.
function QBeeFloat.is_apex(y_velocity, y_acceleration)
  if type(y_velocity) ~= "number" or type(y_acceleration) ~= "number" then
    return false
  end
  return y_velocity < 0 and (y_velocity - y_acceleration) >= 0
end

-- Would Float start on this tick?  The complete entry condition, in order.
--
-- This is the ENTRY test only.  It says nothing about whether she is already
-- floating -- ask is_floating for that.
function QBeeFloat.can_enter(char_id, y_velocity, y_acceleration, input_held)
  return char_id == QBeeFloat.CHAR_ID
     and QBeeFloat.is_apex(y_velocity, y_acceleration)
     and QBeeFloat.holds_up(input_held)
end

-- Which float variant, from horizontal momentum and facing (0x02746E).
--
-- The ROM tests X_VELOCITY with `tst.w`, i.e. only its HIGH word -- the whole
-- pixels.  A horizontal speed under one pixel per tick therefore reads as
-- zero and yields the NEUTRAL float, which is not what "she is drifting
-- forward" would suggest.
--
-- FACING is memory-map's +0x00B.  Zero means the character is mirrored, which
-- is why the sign test flips with it: Jump_StartUp negates the table's X
-- fields on exactly the same condition.
function QBeeFloat.variant_for(x_velocity, facing)
  local V = QBeeFloat.VARIANT
  if type(x_velocity) ~= "number" then return nil end
  local whole = math.floor(x_velocity / QBeeFloat.ONE_PIXEL)
  if whole == 0 then return V.NEUTRAL end
  if whole > 0 then
    return (facing ~= 0) and V.FORWARD or V.BACK
  end
  return (facing == 0) and V.FORWARD or V.BACK
end

-- Ticks a given variant lasts, or nil for anything that is not a variant.
function QBeeFloat.duration_for(variant)
  return QBeeFloat.DURATION_TICKS[variant]
end

-- The bob offset applied on the tick the float timer reads `timer`.
function QBeeFloat.bob_at(timer)
  if type(timer) ~= "number" then return nil end
  return QBeeFloat.BOB[(timer % 32) + 1]
end

-- Total Y displacement over a whole float of `duration` ticks, in 16.16.
--
-- NOT zero for two of the three variants, which is the counterintuitive bit.
-- The wave sums to zero over its full 32-tick period, and only the FORWARD
-- float is 32 ticks long; the shorter ones stop partway up the wave and keep
-- the difference.  So the SHORTER the float, the MORE she rises: +2.25 px
-- neutral, +4.00 px back, 0.00 px forward.
--
-- The indices come from the handler's own order: it decrements the timer
-- FIRST and exits the tick it reaches zero, so a float of N ticks uses
-- indices N-1 down to 1 and never touches index 0 or the initial value.
function QBeeFloat.net_rise(duration)
  if type(duration) ~= "number" or duration < 1 then return nil end
  local total = 0
  for t = duration - 1, 1, -1 do
    total = total + QBeeFloat.BOB[(t % 32) + 1]
  end
  return total
end

-- Which tick of a jump the float window opens on, from the jump's starting
-- kinematics (the per-character table at 0x0BDB7A -- see
-- docs/character-move-data.md, which already has every row).
--
-- Counts ticks of the AIRBORNE state, i.e. after AIR_STATE goes 1; prejump is
-- not included, because the integrator does not run during it.  Returns nil
-- for a non-falling jump rather than looping forever.
function QBeeFloat.apex_tick(y_velocity_0, y_acceleration)
  if type(y_velocity_0) ~= "number" or type(y_acceleration) ~= "number" then
    return nil
  end
  if y_acceleration >= 0 then return nil end
  local n = 1
  while n < 4096 do
    local v = y_velocity_0 + n * y_acceleration
    if QBeeFloat.is_apex(v, y_acceleration) then return n end
    n = n + 1
  end
  return nil
end

-- The character ids a 32-bit `btst.l` mask selects, ascending.
function QBeeFloat.chars_in_mask(mask)
  if type(mask) ~= "number" then return nil end
  local out = {}
  for bit = 0, 31 do
    if math.floor(mask / 2 ^ bit) % 2 == 1 then out[#out + 1] = bit end
  end
  return out
end

-- How this character air-dashes, per the two masks: "dash_input", "flag", or
-- nil for the ten characters in neither.  Reported from the masks rather than
-- hardcoded, so it follows the ROM if a mask is ever re-read.
function QBeeFloat.air_dash_kind(char_id)
  if type(char_id) ~= "number" then return nil end
  local function has(mask)
    return math.floor(mask / 2 ^ (char_id % 32)) % 2 == 1
  end
  if has(QBeeFloat.AIR_DASH_MASK_DASH_INPUT) then return "dash_input" end
  if has(QBeeFloat.AIR_DASH_MASK_FLAG_GATED) then return "flag" end
  return nil
end

return QBeeFloat
