--[[
  Can a PLAYING MACRO and ANOTHER LUA WRITER OF THE PAD coexist -- and does
  `macro.play_from(row)` really start where it says?

  These are the two claims the tape deck's `(>)` and `>->` keys rest on, and
  both were argued from source before this probe existed. Argued is not
  measured, and the specific thing being tested is a claim about ORDERING
  inside the emulator that no offline spec can reach.

  ---------------------------------------------------------------------------
  WHAT IT PROVES, AND WHAT A PASS LOOKS LIKE.

  Run (THE RIG MUST BE EMPTY FIRST -- `lemalta status`; a second instance
  stalls this probe after "# loading savestate" and times out looking like a
  hang, which is a different failure from the one it reports):

    lemalta test vsavj --alongside \
      --lua scripts/probes/macro/verify_deck_playback.lua \
      --log verify_deck_playback.log \
      --marker DECK_PLAYBACK_DONE --timeout 200

  Log lands beside this file, at
  scripts/probes/macro/verify_deck_playback.log. `--log` is a BARE FILENAME
  because lemalta resolves it beside the script, which is where FBNeo's
  chdir() puts it; a `--log` carrying any other directory points the poller at
  a file nothing writes and reports a hang on a run that succeeded.

  EXPECT: `SUMMARY: 16 passed, 0 failed` on a build that has macro.play_from
  (17 checks are written; the 17th is the "this build has no macro.play_from"
  branch, which fires INSTEAD of the three play_from checks -- so a build that
  predates `lemalta build` reports `13 passed, 1 failed` and names the rebuild
  in the failure text rather than skipping quietly). In the log:

    * `# drives: P1=true P2=false` -- the take claims ONE player. If it claims
      both, the recording drove P2 by accident and phase B below proves
      nothing, so that line is asserted rather than merely printed.
    * `# phase B  p1 moved <n> | p2 moved <n> | p2 frames driven 24` -- BOTH
      non-zero. This is the whole finding: P1 is being driven by the macro and
      P2 by `joypad.set` on the same frames.
    * `# phase B control (no macro) p2 moved <n>` -- also non-zero, so a P2
      that moved during playback is not being credited to something that would
      have moved it anyway.
    * `# play_from(<r>) landed on row <r>` -- and the seek+play demonstration
      one line below it landing on row 0, which is WHY macro.play_from exists.
    * `# play armed in <n> frame(s)` -- a measurement, not an assertion. The
      2-4 frames macro-take.lua records is for macro.record(); this is the
      first reading for the play side and it is expected to be small and NOT
      constant between the two plays this probe performs.

  A WRONG RESULT LOOKS LIKE: `p2 moved 0` with `p2 frames driven 24`. That is
  the exact shape of the defect fbneo-rr src/burner/win32/run.cpp:381 records
  ("a scripted P2 press reaching the driver on 0 of 10 frames while a P1-only
  macro played"), and it would mean the MacroUpdate-after-Lua-hooks ordering
  has regressed -- in which case the tape deck's `(>)` key silently forces
  every unclaimed player to neutral and the dummy trainers stop working during
  a replay.

  A `p2 frames driven 0` is the OTHER wrong result and it means this probe
  pressed nothing (CLAUDE.md: a probe that pressed `"hp P2"` ran to completion,
  passed its neutral control and reported zero exchanges). It is asserted
  separately from the movement for exactly that reason.

  ---------------------------------------------------------------------------
  WHAT THIS IS NOT.

  IT IS NOT THE TRAINING STACK'S DUMMY. A probe loads scripts/dev/harness.lua,
  not scripts/app.lua, so `dummyNeutral`/`autoguard`/`throwTech` are not
  running here. What they all funnel into is ONE call --
  `joypad.set(globals.state._input)` at scripts/hooks/register-before.lua:162
  -- and that is what phase B performs. So this measures the seam the dummy
  trainers sit on rather than the trainers themselves, and the distinction is
  worth keeping: a change that broke a trainer's own logic would not show up
  here.

  IT DOES NOT TEST THE HASH ROUND TRIP. scripts/probes/macro/verify_macro_playback.lua
  owns that question and has an [OPEN] on it. `anchor_diff` is read here on the
  frame its own luadoc names -- macro.frame() == macro.base_frame() -- on BOTH
  the recording and the replay side, because the luadoc is explicit that a bare
  nonzero number on the replay side proves nothing and only the DIFFERENCE
  between the two runs indicts anything. Both are logged, neither is asserted.
]]

local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local X = MemoryMap.Player.X_POS

local run = Dev.begin{
  title = "a playing macro and a second writer of the pad coexist",
  log = "verify_deck_playback.log",
  marker = "DECK_PLAYBACK_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

-- NEVER INVENTED. `Dev.begin` discovers the real names; a probe that typed
-- "hp P2" ran to completion, passed its neutral control and pressed nothing
-- for 180 frames.
local k1 = joypadKeys.discover(log, 1)
local k2 = joypadKeys.discover(log, 2)
Dev.check(run, k1.right ~= nil and k2.right ~= nil,
          "both players' joypad key names were discovered")

local function x1() return memory.readword(P1 + X) end
local function x2() return memory.readword(P2 + X) end

-- ---------------------------------------------------------------------
-- Phase A -- record a take that claims ONE player
-- ---------------------------------------------------------------------

local WALK, ATTACK, TAIL = 14, 4, 6
local TOTAL = WALK + ATTACK + TAIL
local function p1_drive(i)
  if i <= WALK then return { [k1.right] = true }
  elseif i <= WALK + ATTACK then return { [k1.lp] = true }
  else return {} end
end

-- GATED ON THE STATE THE ENGINE PUBLISHES, never "wait N frames then sample":
-- macro.record() is deferred and the first one in a session is measurably
-- slower than later ones, and driving input inside that window puts those
-- frames BEFORE the anchor.
macro.record()
local armed_rec = 0
while not macro.is_recording() and armed_rec < 180 do
  emu.frameadvance(); armed_rec = armed_rec + 1
end
Dev.check(run, macro.is_recording(),
          ("recording is really on before any input is driven (%d frames)")
            :format(armed_rec))
log(("# record armed in %d frame(s)"):format(armed_rec))

-- THE CONTROL FOR anchor_diff, on the frame its luadoc names. Read on the
-- RECORDING side too, because "the frame's own pre-step work perturbs some
-- bytes on both sides, so a bare nonzero result during a replay proves
-- nothing".
local rec_diff, rec_first, rec_total = nil, nil, nil
if macro.frame and macro.base_frame and macro.frame() == macro.base_frame() then
  rec_diff, rec_first, rec_total = macro.anchor_diff()
end

local p1_before = x1()
for i = 1, TOTAL do
  pcall(joypad.set, p1_drive(i))
  emu.frameadvance()
end
pcall(joypad.set, {})
macro.stop()
emu.frameadvance()

local rows = macro.row_count()
log(("# recorded %d row(s) over %d driven frames; p1 x %d -> %d")
      :format(rows, TOTAL, p1_before, x1()))
Dev.check(run, rows > 0, "the recording captured rows")
Dev.check(run, x1() ~= p1_before,
          "and the driven inputs really moved P1 -- a take of nothing proves nothing")
Dev.check(run, macro.has_anchor(), "and an anchor was taken to replay from")

-- THE DRIVES MASK IS THE MECHANISM UNDER TEST, so it is asserted rather than
-- assumed. MacroRecordStop derives it from what was actually recorded
-- (fbneo-rr src/burner/macro_data.cpp, MacroRecordStop): a player who never
-- touched anything was not being recorded, and injectRow then skips them
-- entirely. If this take claimed BOTH players, phase B would be measuring a
-- macro that never had anything to leave alone.
local d1 = macro.drives and macro.drives(0)
local d2 = macro.drives and macro.drives(1)
log(("# drives: P1=%s P2=%s"):format(tostring(d1), tostring(d2)))
Dev.check(run, d1 == true, "the take claims P1, which it drove")
Dev.check(run, d2 == false, "and does NOT claim P2, which it never touched")

-- ---------------------------------------------------------------------
-- Phase B -- play it back while a SECOND writer drives the other player
-- ---------------------------------------------------------------------

local function play_and_wait_armed(call)
  call()
  local n = 0
  while not macro.is_playing() and n < 180 do
    emu.frameadvance(); n = n + 1
  end
  return n
end

local armed_play = play_and_wait_armed(function() macro.play(false) end)
Dev.check(run, macro.is_playing(),
          ("playback really started (%d frames): %s")
            :format(armed_play, tostring(macro.last_error())))
log(("# play armed in %d frame(s)"):format(armed_play))

-- The replay-side reading of the same measurement the record side took.
local rep_diff, rep_first, rep_total = nil, nil, nil
if macro.frame and macro.base_frame and macro.frame() == macro.base_frame() then
  rep_diff, rep_first, rep_total = macro.anchor_diff()
end

local b_p1_before, b_p2_before = x1(), x2()
local p1_moves, p2_moves, p2_driven, played = 0, 0, 0, 0
local prev1, prev2 = b_p1_before, b_p2_before
local guard = 0
while macro.is_playing() and guard < TOTAL * 6 do
  -- THE SECOND WRITER. This is what register-before.lua:162 does every frame
  -- with whatever the dummy trainers computed; here it is one held direction,
  -- so a driver that received it has somewhere visible to put it.
  pcall(joypad.set, { [k2.left] = true })
  p2_driven = p2_driven + 1
  emu.frameadvance()
  guard = guard + 1
  if macro.is_playing() then played = played + 1 end
  if x1() ~= prev1 then p1_moves = p1_moves + 1; prev1 = x1() end
  if x2() ~= prev2 then p2_moves = p2_moves + 1; prev2 = x2() end
end
pcall(joypad.set, {})
Dev.check(run, not macro.is_playing(),
          ("playback finished on its own (%d frames)"):format(guard))

log(("# phase B  p1 moved %d | p2 moved %d | p2 frames driven %d | rows %d")
      :format(p1_moves, p2_moves, p2_driven, rows))
log(("# phase B  p1 x %d -> %d | p2 x %d -> %d")
      :format(b_p1_before, x1(), b_p2_before, x2()))

-- NON-VACUITY FIRST, and separately: 0 frames driven passes every downstream
-- check by saying nothing, and it is exactly what a probe pressing the wrong
-- key name looks like.
Dev.check(run, p2_driven >= 8,
          ("the probe really pressed something for P2 (%d frames)"):format(p2_driven))
Dev.check(run, p1_moves > 0,
          "the MACRO drove P1 during the replay -- injection is happening at all")
-- THE FINDING. fbneo-rr src/burner/win32/run.cpp:381 records the defect this
-- would be: "a scripted P2 press reaching the driver on 0 of 10 frames while a
-- P1-only macro played". Nonzero here is the ordering plus the drives mask
-- doing what their comments claim.
Dev.check(run, p2_moves > 0,
          ("a SECOND writer reached the driver while the macro played (%d moves)")
            :format(p2_moves))

-- THE CONTROL. Two runs of nearly identical code disagreeing is the cheapest
-- check there is -- and without it, a P2 that moved during playback could be
-- credited to something that would have moved it anyway.
local c_before = x2()
local c_moves = 0
local cprev = c_before
for _ = 1, p2_driven do
  pcall(joypad.set, { [k2.left] = true })
  emu.frameadvance()
  if x2() ~= cprev then c_moves = c_moves + 1; cprev = x2() end
end
pcall(joypad.set, {})
log(("# phase B control (no macro) p2 moved %d over %d frames")
      :format(c_moves, p2_driven))
Dev.check(run, c_moves > 0,
          "the control moves P2 with no macro playing, so the P2 key really works")

-- ---------------------------------------------------------------------
-- Phase C -- play_from(row) starts where it says, and seek+play does not
-- ---------------------------------------------------------------------

local FROM = math.floor(rows / 2)

if type(macro.play_from) ~= "function" then
  Dev.check(run, false,
            "this build has no macro.play_from -- rebuild fbneo-rr (lemalta build)")
else
  local armed2 = play_and_wait_armed(function() macro.play_from(FROM) end)
  local landed = macro.playhead()
  log(("# play_from(%d) landed on row %s (armed in %d frame(s), err %q)")
        :format(FROM, tostring(landed), armed2, tostring(macro.last_error())))
  Dev.check(run, macro.is_playing(), "play_from started a playback")
  -- WITHIN ONE ROW, not exactly: the playhead is read after the arming loop
  -- advanced at least one frame, and MacroUpdate moves it one row per frame.
  -- A tighter assertion would be measuring where the read stood rather than
  -- where the playback started; a looser one would pass on a play from row 0,
  -- which is the whole thing being ruled out.
  Dev.check(run, type(landed) == "number" and landed >= FROM and landed <= FROM + 2,
            ("play_from(%d) started at row %s, not at the top")
              :format(FROM, tostring(landed)))
  local g2 = 0
  while macro.is_playing() and g2 < TOTAL * 6 do emu.frameadvance(); g2 = g2 + 1 end
  -- FEWER FRAMES THAN THE WHOLE TAKE. This is the second, independent way of
  -- saying the same thing, and it does not depend on when the playhead was
  -- sampled at all.
  log(("# play_from(%d) ran %d frames; a full play ran %d")
        :format(FROM, g2, played))
  Dev.check(run, g2 < played,
            ("a play from row %d must be shorter than the whole take (%d vs %d)")
              :format(FROM, g2, played))

  -- WHY THE BINDING EXISTS, MEASURED RATHER THAN ASSERTED FROM THE HEADER.
  -- seek(row) then play() is the composition anyone would reach for, and it
  -- replays from row 0 because MacroPlayStart reloads the anchor and resets the
  -- base frame. Logged as a demonstration; NOT asserted, because it is a fact
  -- about the two OTHER bindings and this probe should not go red if they are
  -- ever changed to do something else.
  macro.seek(FROM)
  for _ = 1, 4 do emu.frameadvance() end
  local seeked = macro.playhead()
  local armed3 = play_and_wait_armed(function() macro.play(false) end)
  local after_play = macro.playhead()
  log(("# seek(%d) -> playhead %s, then play() -> playhead %s"
       .. " (armed in %d) -- THIS is why macro.play_from exists")
        :format(FROM, tostring(seeked), tostring(after_play), armed3))
  local g3 = 0
  while macro.is_playing() and g3 < TOTAL * 6 do emu.frameadvance(); g3 = g3 + 1 end
end

-- ---------------------------------------------------------------------
-- The anchor readings, logged together so the pair is readable at once
-- ---------------------------------------------------------------------

log(("# anchor_diff on the base frame: record side %s/%s (first %s)"
     .. " | replay side %s/%s (first %s)")
      :format(tostring(rec_diff), tostring(rec_total), tostring(rec_first),
              tostring(rep_diff), tostring(rep_total), tostring(rep_first)))
log("# neither is asserted: macro.anchor_diff's own luadoc says a bare nonzero"
    .. " result on the replay side proves nothing, and only the DIFFERENCE"
    .. " between the two runs indicts the round trip.")

Dev.finish(run)
