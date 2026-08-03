--[[
  Which timing regime a macro was recorded under, and whether we are still in it.

  THE PROBLEM THIS EXISTS FOR. Macro rows are indexed by the EMULATED FRAME
  (`pos = frame - s_baseFrame`) and inputs are staged into the input ring per
  frame (`injectRow(frame + i, ...)`). That is only faithful while an emulated
  frame means a fixed amount of GAME time -- and in VSAV it does not. Above
  game_speed 0 a frame computes one or two logic ticks (measured 180 frames /
  199 ticks), so the same row array replayed at a different speed lands on
  different game time. A reversal recorded on the tick after wakeup arrives
  early or late, and nothing says so: it reads as an inconsistent game.

  WHY NOT JUST COUNT TICKS INSTEAD. Because it does not fix it. Within a frame
  that computes two ticks there is exactly ONE input block, so both ticks
  receive the same input whatever the playhead counts. Keying to ticks would
  correct the duration while dropping or repeating rows; it cannot make replay
  tick-exact. Per-tick input would need the game's own input read hooked per
  tick, which is a different mechanism and not what the macro system is.

  So the fix is to make the frame-to-tick mapping the SAME at record and replay
  time, and to make a mismatch loud. This module supplies the key the C++ side
  stores; the C++ side is driver-agnostic and cannot know what decides VSAV's
  timing.

  The rules here are pure and specced (scripts/tests/macro_timing_spec.lua);
  only `publish` touches memory.
]]
local Frameskip = require 'scripts.state.frameskip'

local MacroTiming = {}

-- ZERO IS RESERVED, so the speed cannot be the key directly.
--
-- The C++ side treats key 0 as "this take said nothing" -- which is what every
-- macro recorded before the field existed says, and what must NOT be reported
-- as a disagreement. game_speed 0 is a real, common setting (it is what the
-- harness forces), so encoding it as 0 would make every macro recorded at
-- normal speed look unkeyed. Shift by one.
function MacroTiming.key(speed)
  if type(speed) ~= "number" then return 0 end
  return (speed % 16) + 1
end

-- Back the other way, for reporting. nil for the reserved 0.
function MacroTiming.speed_of(key)
  if type(key) ~= "number" or key <= 0 then return nil end
  return (key - 1) % 16
end

-- A sentence about a mismatch, or nil when there is nothing to say. Kept here
-- rather than at the call site so the wording is the same wherever it surfaces.
function MacroTiming.describe(recorded, live)
  if not (recorded and live) then return nil end
  if recorded == 0 or live == 0 then return nil end
  if recorded == live then return nil end
  return ("this take was recorded at game_speed %s and the machine is at %s -- "
          .. "a frame is a different amount of game time, so its timing will not reproduce")
    :format(tostring(MacroTiming.speed_of(recorded)),
            tostring(MacroTiming.speed_of(live)))
end

-- Tell the macro system what regime the machine is in. Call once per frame.
function MacroTiming.publish()
  if type(macro) ~= "table" or not macro.set_timing_key then return false end
  macro.set_timing_key(MacroTiming.key(memory.readbyte(Frameskip.SPEED_ADDR)))
  return true
end

-- nil when the open macro's regime matches, or there is nothing to compare.
function MacroTiming.mismatch()
  if type(macro) ~= "table" or not macro.timing_key then return nil end
  return MacroTiming.describe(macro.timing_key(), macro.live_timing_key())
end

return MacroTiming
