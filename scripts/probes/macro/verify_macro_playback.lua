--[[
  Does a recorded macro actually reproduce what was recorded?

  This is the macro editor's central promise -- "record live play / play back
  into the running game" -- and nothing checked it. The subsystem was
  untestable until fbneo-rr 15dbaf57f (the input map was latched before the
  driver's control layout existed), so the whole editor shipped on the strength
  of being tried by hand.

  The assertion is `savestate.hash()` (BurnStateHash), the same primitive the
  rerecord/determinism work uses: drive a distinctive input sequence while
  recording, note the machine's hash, then play the macro back -- MacroPlayStart
  reloads the anchor itself -- and require the hash to come back identical. A
  weaker check (positions, health) could pass while some other part of the
  machine diverged; the hash covers the whole state.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance stalls
  this probe after "# loading savestate" and times out looking like a hang):

    lemalta test vsavj --alongside \
      --lua scripts/probes/macro/verify_macro_playback.lua \
      --log verify_macro_playback.log \
      --marker MACRO_PLAYBACK_DONE --timeout 200

  `--log` IS A BARE FILENAME ON PURPOSE. lemalta resolves it beside this script,
  which is where FBNeo's chdir() puts the log. This header used to say
  `--log scripts/verify_macro_playback.log`; lemalta then polled a path nothing
  writes, timed out at 200s and reported a hang on a run that had completed --
  while a stale log from six days earlier sat at the polled path reading as a
  live failure. `python3 tools/probe_headers.py --check` now catches that.

  Log lands at scripts/probes/macro/verify_macro_playback.log.

  EXPECT, as of 2026-08-05: SUMMARY: 7 passed, 1 failed.
    * x 554 -> 587 recorded, and x -> 587 on replay. Position round-trips.
    * the one FAIL is the hash: 3733446152 vs 549808465. Replay puts P1 exactly
      where the recording did and the machine state still differs.
    * a lead, not a finding: the recording drove 24 frames and playback finished
      in 23. One tick short would leave x identical (Demitri has stopped) while
      the hash diverges.

  A result of `6 passed, 2 failed` with `x -> 554` is the OLD defect -- recording
  through joypad.set capturing 25 neutral rows -- fixed by fbneo-rr's input
  reorder on 2026-07-31. If it comes back, that reorder regressed.
]]

local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P1 = MemoryMap.P1_BASE
local X  = MemoryMap.Player.X_POS

local run = Dev.begin{
  title = "a recorded macro replays to the same machine state",
  log = "verify_macro_playback.log",
  marker = "MACRO_PLAYBACK_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log
local keys1 = joypadKeys.discover(log, 1)

local function frames(n) for _ = 1, n do emu.frameadvance() end end
local function apply(fn, ...) fn(...); frames(3); return macro.last_error() end
local function x_of() return memory.readword(P1 + X) end

-- The sequence is deliberately not idle: walking moves x, and an attack drives
-- animation state. A macro that replayed nothing at all would still match on a
-- sequence where nothing happened.
local WALK, ATTACK, TAIL = 12, 4, 8
local function drive(i)
  if i <= WALK then return { [keys1.right] = true }
  elseif i <= WALK + ATTACK then return { [keys1.lp] = true }
  else return {} end
end
local TOTAL = WALK + ATTACK + TAIL

-- --- Record -----------------------------------------------------------------

--[[ Wait for recording to be REALLY on before driving a single frame.

  macro.record() is deferred, and the first one in a session takes noticeably
  longer to take effect than later ones -- measured at ~7 frames, against 1-2
  for subsequent recordings (the anchor snapshot is taken on that first
  request). Driving input during that window puts those frames BEFORE the
  anchor: they change the machine but are not in the macro, so playback
  reproduces a shorter run and lands somewhere else entirely. That is exactly
  what the first version of this test did, and it read as a playback bug.

  So this gates on the state the editor publishes rather than settling for a
  guessed number of frames -- CLAUDE.md's rule, and this is precisely the class
  of mistake it exists to prevent.
]]
macro.record()
local waited = 0
while not macro.is_recording() and waited < 120 do
  emu.frameadvance(); waited = waited + 1
end
Dev.check(run, macro.is_recording(),
          ("recording is actually on before any input is driven (%d frames)")
            :format(waited))
log(("# record() took %d frame(s) to take effect"):format(waited))

local x_before = x_of()
for i = 1, TOTAL do
  pcall(joypad.set, drive(i))
  emu.frameadvance()
end
pcall(joypad.set, {})
apply(macro.stop)

local recorded_hash = savestate.hash()
local recorded_x    = x_of()
local rows          = macro.row_count()
log(("# recorded %d row(s) over %d driven frames; x %d -> %d; hash %s")
      :format(rows, TOTAL, x_before, recorded_x, tostring(recorded_hash)))

Dev.check(run, rows > 0, "the recording captured rows")
Dev.check(run, recorded_x ~= x_before,
          "and the driven inputs actually moved the game (x changed)")
Dev.check(run, macro.has_anchor(), "and an anchor was taken to replay from")

-- --- Replay -----------------------------------------------------------------
--
-- MacroPlayStart reloads the anchor itself, so this does not reload anything:
-- doing so by hand would test savestate.load rather than playback. No input is
-- driven from here -- the macro owns the sticks now, and driving would mask a
-- playback that injected nothing.

local play_err = apply(macro.play, false)
Dev.check(run, play_err == nil or play_err == "",
          "playback started: " .. tostring(play_err))

local guard = 0
while macro.is_playing() and guard < TOTAL * 6 do
  emu.frameadvance()
  guard = guard + 1
end
Dev.check(run, not macro.is_playing(),
          ("playback finished on its own (%d frames)"):format(guard))

local replayed_hash = savestate.hash()
local replayed_x    = x_of()
log(("# replayed over %d frames; x -> %d; hash %s")
      :format(guard, replayed_x, tostring(replayed_hash)))

-- The whole point.
Dev.check(run, replayed_x == recorded_x,
          ("replay left P1 where the recording did (%d vs %d)")
            :format(replayed_x, recorded_x))
Dev.check(run, replayed_hash == recorded_hash,
          ("replay reproduced the machine state exactly (hash %s vs %s)")
            :format(tostring(replayed_hash), tostring(recorded_hash)))

Dev.finish(run)
