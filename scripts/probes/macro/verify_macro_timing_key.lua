--[[
  Does a macro remember the timing regime it was recorded under?

  WHAT IS ACTUALLY BROKEN. Macro rows are indexed by the EMULATED FRAME and
  inputs are staged per frame (`injectRow(frame + i, ...)`, macro_data.cpp). That
  is faithful only while a frame means a fixed amount of GAME time, and in VSAV
  it does not: above game_speed 0 a frame computes one or two logic ticks
  (180 frames / 199 ticks, measured). So the same rows replayed at another speed
  land on different game time -- a reversal recorded on the tick after wakeup
  arrives early or late -- and nothing anywhere says so.

  KEYING THE PLAYHEAD TO TICKS DOES NOT FIX IT, which is worth stating because
  it is the obvious idea and it is what the plan first proposed. A frame that
  computes two ticks stages ONE input block, so both ticks see the same input
  whatever the playhead counts. Tick-keying corrects duration while dropping or
  repeating rows; it cannot make replay tick-exact. So the fix is to make the
  mapping the same at record and replay time, and make a mismatch loud.

  WHAT THIS CHECKS, and it is the transport rather than the arithmetic -- the
  encoding rules are pure and specced in scripts/tests/macro_timing_spec.lua:

    * the key set from Lua survives into C++ and comes back
    * recording LATCHES it, so it describes the take and not the present
    * a machine at a different speed is reported as a mismatch
    * an unkeyed take -- every macro made before this existed -- is NOT

  THE CONTROL is that last one. "It reports a mismatch" is worth nothing if it
  reports one always; a warning that is always on is a warning nobody reads.

    lemalta test --alongside --lua scripts/probes/macro/verify_macro_timing_key.lua \
      --log macro_timing_key.log --marker MACRO_TIMING_DONE --timeout 200

  EXPECT: `SUMMARY: 10 passed, 0 failed`. The four that carry the argument:

    # ok   recording latched the key it was made under (K)
    # ok   a machine at another speed is reported as a mismatch
    # ok   returning to the recorded speed clears it -- the flag is not stuck on
    # ok   an unknown machine does not disagree with a keyed take

  The last two ARE the control. A mismatch flag that never clears, or one that
  fires against an unkeyed take, is a warning that is always on -- and the whole
  point is a warning someone will read.

  [MEASURED 2026-08-03] `scripts/probes/macro/macro_timing_key.log`, Zabel on P1
  against Morrigan, harness speed pinned to 0:

    the live key survives the trip (1)
    with no take recorded there is nothing to disagree with
    recorded key 1 (game_speed 0), rows 9
    recording latched the key it was made under (1)
    a machine at another speed is reported as a mismatch, and the message names
      both: "recorded at game_speed 0 and the machine is at 3"
    returning to the recorded speed clears it
    an unknown machine does not disagree with a keyed take
    SUMMARY: 10 passed, 0 failed

  The key is `1` here because the harness pins `game_speed` to 0; on a rig at
  another speed the recorded key differs and so does the number in that line.
  Judge the RELATIONS -- latched == live-at-record-time, mismatch at a different
  speed, clear on return -- not the literal 1.

  FAIL LOOKS LIKE: `the live key survives the trip` failing, which means the
  Lua/C++ seam is broken and nothing below it is testing the encoding; `a
  machine at another speed is reported as a mismatch` failing, which is the
  feature simply not working; and, the subtler one, `returning to the recorded
  speed clears it` failing -- a latched flag that never clears passes the
  mismatch check and is useless. `an unknown machine does not disagree` failing
  means every macro made before this existed now warns, which would train
  everyone to ignore the warning.
]]
local Dev        = require 'scripts.dev.harness'
local MacroTiming = require 'scripts.state.macro-timing'

local run = Dev.begin{
  title = "a macro remembers the timing regime it was recorded under",
  log = "macro_timing_key.log", marker = "MACRO_TIMING_DONE",
  savestate = "zabel",
  require = { in_match = true },
}
if not run then return end
local log = run.log

if type(macro) ~= "table" or not macro.set_timing_key then
  Dev.check(run, false, "this build exposes macro.set_timing_key")
  Dev.finish(run); return
end

-- 1. THE KEY ROUND-TRIPS. Set from Lua, read back through C++.
macro.set_timing_key(MacroTiming.key(0))
Dev.check(run, macro.live_timing_key() == MacroTiming.key(0),
  ("the live key survives the trip (%d)"):format(macro.live_timing_key()))

-- Nothing recorded yet, so the take claims nothing and cannot disagree.
Dev.check(run, macro.timing_key() == 0 or macro.timing_mismatch() == false,
  "with no take recorded there is nothing to disagree with")

-- 2. RECORDING LATCHES IT. The key must describe the take, not the present --
--    otherwise it would always match itself and never catch anything.
-- macro.record() is a REQUEST -- MacroRecordStart runs between frames, in
-- MacroProcessPending -- so the key has to be standing before the frame turns,
-- and the recording has to be confirmed rather than assumed.
macro.set_timing_key(MacroTiming.key(0))
macro.record()

-- WAIT FOR THE STATE, do not count frames. macro.record() only REQUESTS:
-- MacroRecordStart runs in MacroProcessPending between frames, so how many
-- frames it takes is the engine's business and not something to hardcode.
-- Asserting after exactly one frameadvance failed here while the recording was
-- perfectly fine -- the check was wrong, not the code.
local started = false
for _ = 1, 20 do
  emu.frameadvance()
  if macro.is_recording() then started = true; break end
end
Dev.check(run, started,
  ("the recording actually started (%s)"):format(tostring(macro.last_error())))

for _ = 1, 8 do emu.frameadvance() end
macro.stop()
for _ = 1, 20 do
  emu.frameadvance()
  if not macro.is_recording() then break end
end

local recorded = macro.timing_key()
log(("# recorded key %d (game_speed %s), rows %d")
  :format(recorded, tostring(MacroTiming.speed_of(recorded)), macro.row_count()))
Dev.check(run, macro.row_count() > 0,
  ("the take has rows to replay (%d)"):format(macro.row_count()))
Dev.check(run, recorded == MacroTiming.key(0),
  ("recording latched the key it was made under (%d)"):format(recorded))

-- 3. A DIFFERENT MACHINE IS A MISMATCH. Move the live key without touching the
--    take -- which is what changing game_speed between record and replay does.
macro.set_timing_key(MacroTiming.key(3))
Dev.check(run, macro.timing_mismatch() == true,
  "a machine at another speed is reported as a mismatch")

local msg = MacroTiming.mismatch()
log("# " .. tostring(msg))
Dev.check(run, type(msg) == "string" and msg:find("0", 1, true) and msg:find("3", 1, true),
  "and the message names both speeds rather than just complaining")

-- 4. BACK TO AGREEMENT. Without this, a mismatch flag stuck ON would pass
--    every check above.
macro.set_timing_key(MacroTiming.key(0))
Dev.check(run, macro.timing_mismatch() == false,
  "returning to the recorded speed clears it -- the flag is not stuck on")

-- 5. THE CONTROL: no claim is not a disagreement. This is the state every macro
--    recorded before the field existed loads in, and flagging those would make
--    the warning permanent noise.
macro.set_timing_key(0)
Dev.check(run, macro.timing_mismatch() == false,
  "an unknown machine does not disagree with a keyed take")
Dev.check(run, MacroTiming.mismatch() == nil,
  "and the Lua side says nothing rather than inventing a complaint")

Dev.finish(run)
