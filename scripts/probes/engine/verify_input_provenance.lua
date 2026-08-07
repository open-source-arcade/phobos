--[[
  verify_input_provenance -- do the input LANES actually diverge, and under
  which writer?

  WHAT THIS IS FOR. fbneo-rr's "Input Provenance" panel
  (src/intf/video/win32/input_provenance_panel.cpp) draws one row per frame
  with one column per lane and a verdict, and counts the frames on which they
  disagreed. A provenance view whose lanes are SILENTLY IDENTICAL passes every
  check by saying nothing -- the rows all read OK, the counter reads 0, and
  that is exactly what a broken capture looks like too. So the panel is worth
  nothing until something proves the counter can be non-zero, and says which
  writer moves it.

  THE PANEL ITSELF CANNOT BE READ FROM HERE. It is an ImGui dock and no Lua
  binding exposes what it drew. What IS exposed is the counter underneath it:
  `margin.layout().lane_disagreements` is {P1, P2}, frames on which the ENGINE
  lane differed from the HUMAN one since the process started -- the same
  InputHistoryDisagreements() the panel's "DIFF n since launch" reads. So this
  probe measures the counter, and a photograph (below) covers the drawing.

  NOT THE SAME PROBE AS `verify_input_lanes.lua`, which sits beside it and
  proves the two-lane CAPTURE works (driven vs idle vs backwards). This one
  asks a narrower question the panel depends on and that one does not cover:
  WHICH WRITER moves the counter. Phase C is the whole reason it exists, and
  its answer is not the one the lane's own documentation implies.

  THE THREE PHASES, and phase A is the one that makes the other two mean
  something:

    A  CONTROL -- 60 frames with nothing writing input at all. The delta MUST
       be 0. A counter that is non-zero here is counting something other than
       what it claims, and every number below would be noise.
    B  SCRIPTED DRIVE -- 60 frames of joypad.set. joypad.set is a real writer
       at run.cpp's stage 4 (FBA_LuaReadJoypad), which lands BETWEEN the human
       capture and the engine capture, so the delta MUST be > 0. This is the
       non-vacuity check.
    C  MACRO PLAYBACK -- a recorded take replayed with NO joypad.set running.
       Measured, and reported, because the answer is not what the lane's own
       documentation says. See EXPECT below.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4). The rig must be EMPTY
  first -- `lemalta status`; a second instance stalls this probe after
  "# loading savestate" and times out looking like a hang:

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_input_provenance.lua \
      --log verify_input_provenance.log \
      --marker INPUT_PROVENANCE_DONE --timeout 240

  AND TO PHOTOGRAPH THE PANEL, which is the half this probe cannot do.
  VSAV_HOLD keeps a scripted drive running for ~40s after the checks, so the
  rows on screen are live and the counter is climbing while the shot is taken.
  Alt+L opens the second window; find the tab by NAME -- "Input Provenance",
  beside "Input Viewer". The panels are docks the user rearranges, so its
  POSITION in the strip is not stable and should not be relied on:

    VSAV_HOLD=1 lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_input_provenance.lua \
      --log verify_input_provenance.log \
      --marker INPUT_PROVENANCE_DONE --timeout 300 \
      --setup 'sleep 30; DISPLAY=:3 import -window root ~/Documents/screencaps4claude/input-provenance.png'

  `DISPLAY=:3 import -window root` rather than `lemalta screenshot --which
  canvas`: the latter was measured on 2026-08-06 to CROP at this rig's size
  (712x806 returned against a 1041x791 shell), which silently cuts the right
  half of a wide panel off the image.

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it. A --log carrying any other
  directory points the poller at a file nothing writes and reports a HANG on a
  run that succeeded.

  Log lands at scripts/probes/engine/verify_input_provenance.log.

  A PASS looks like:

    control: 0 disagreements while nothing wrote input
    non-vacuity: 48 > 0 disagreements under joypad.set
    macro playback: 18 > 0 disagreements over 25 frames
    SUMMARY: 3 passed, 0 failed
    INPUT_PROVENANCE_DONE

  Measured twice, identical both times -- 0 / 48 / 0. Two runs of the same code
  disagreeing is the cheapest check there is, and this one does not.

  THE SAVESTATE IS `morrigan`, AND THAT IS NOT ARBITRARY. This probe was first
  written against `../dev-scripts/savestates/vsavj_p1_demitri.fs` (copied from
  verify_macro_playback.lua). It passed once and then STALLED FIVE TIMES IN A
  ROW on a cleared rig: the log stopped after `# layout published`, the game sat
  frozen on the round-start FIGHT banner, and `emu.frameadvance()` never
  returned -- which lemalta reports as a timeout and reads exactly like a hang
  in this file. Switching to the named `morrigan` savestate and the same
  `require` block verify_input_lanes.lua uses fixed it, 2/2. `[OPEN]` which of
  the two changes mattered was not isolated, and the root cause is unknown; if
  verify_macro_playback.lua starts timing out, this is the first thing to try.

  A WRONG result is recognisable as one:
    - "control: 0" FAILING means the counter is counting something other than
      a writer, and phase B's number proves nothing.
    - "non-vacuity: 0" is the failure this probe exists to catch: either the
      pads pressed nothing (check the `# keys:` line names real keys), or the
      two lanes are being captured at points no writer sits between, which
      makes the whole panel a green wall that means nothing.

  EXPECT, as of 2026-08-06 -- and this is a FINDING, not a formality:

    MACRO PLAYBACK MOVES THE COUNTER BY 0. The ENGINE lane's own comment says
    it is read "after joypad.set and the macro layer" (input_history_data.h),
    and for joypad.set that is true -- FBA_LuaReadJoypad writes the driver
    bytes directly at run.cpp:359, ahead of the capture at run.cpp:426. Macro
    playback does NOT: MacroUpdate -> feedFrom -> injectRow only STAGES a
    control block into the spec input ring (SpecInputSetDigital,
    macro_data.cpp:180), and the bytes are not written until
    NetworkDecodeControls inside SpecInputApply (spec_input.cpp:154), which
    SpecStep calls at run.cpp:438 -- twelve lines AFTER the engine lane was
    captured. So the engine lane never sees a macro.

    The consequence is the one this probe was written to rule out: during macro
    playback -- the single case the two-lane capture was built for -- both lanes
    read the same bytes and the provenance view is a wall of green OK. That is
    a gap in the CAPTURE (src/burner/input_history_data.cpp + run.cpp), not in
    the panel: the fix is a third lane read after SpecStep, which is one enum
    entry and one call because every consumer already loops over
    INPUT_LANE_COUNT. Tracked in fbneo-rr/TODO.md.

  `[MEASURED]` see the SUMMARY in the log this writes.
]]

local Dev        = require 'scripts.dev.harness'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local run = Dev.begin{
  title = "the input lanes diverge, and which writer moves them",
  log = 'verify_input_provenance.log',
  marker = 'INPUT_PROVENANCE_DONE',
  savestate = 'morrigan',
  require = { in_match = true, inputs = true, input_player = 1 },
}
if not run then return end
local log = run.log

if type(margin) ~= 'table' or not margin.layout then
  Dev.check(run, false, "this build exposes margin.layout()")
  Dev.finish(run); return
end

-- The counter, for one player. nil when the shell has not laid out yet, or
-- when this build predates lane_disagreements -- both of which must FAIL
-- loudly rather than read as "no disagreement ever happened".
local function counter(player)
  local g = margin.layout()
  if type(g) ~= 'table' then return nil end
  local d = g.lane_disagreements
  if type(d) ~= 'table' then return nil end
  return d[player]
end

local K1 = joypadKeys.discover(log, 1)
log(("# keys: P1 right=%s lp=%s hp=%s"):format(
  tostring(K1.right), tostring(K1.lp), tostring(K1.hp)))

local missing = {}
for _, role in ipairs({ 'right', 'lp', 'hp' }) do
  if not K1[role] then missing[#missing + 1] = role end
end
if #missing > 0 then
  Dev.check(run, false, "every key resolved (missing: "
    .. table.concat(missing, ', ') .. ")")
  Dev.finish(run); return
end

-- Settle until the shell has published a layout at all, so phase A's baseline
-- is a real number rather than the nil that means "not laid out yet".
local settled = 0
while counter(1) == nil and settled < 180 do
  emu.frameadvance(); settled = settled + 1
end
if counter(1) == nil then
  Dev.check(run, false,
    "margin.layout().lane_disagreements exists -- without it nothing below is "
    .. "measured, and an absent counter would read as 'the lanes never differed'")
  Dev.finish(run); return
end
log(("# layout published after %d frame(s)"):format(settled))

local PHASE_F = 60

-- PROGRESS, so a stall is recognisable AS a stall, and NEVER arithmetic on a
-- nil. Both of these were paid for on this probe: it hung four times reading
-- only `# layout published`, and with no line between that and the phase's
-- result there was no way to tell "the emulator stopped advancing" from "the
-- script died on `a1 - a0` because margin.layout() went away", which point at
-- completely different files. The same rule as verify_pk_pair_row's progress
-- line, arrived at the same way.
local function step(phase, n, drive_fn)
  for f = 1, n do
    if drive_fn then pcall(joypad.set, drive_fn(f)) end
    emu.frameadvance()
    if f % 20 == 0 then
      log(("# %s frame %d/%d (counter %s)"):format(phase, f, n,
        tostring(counter(1))))
    end
  end
end

-- A counter read that FAILS the run rather than raising. A raised error leaves
-- no marker and no SUMMARY, which lemalta reports as a hang -- the most
-- expensive shape of wrong there is, because the failure looks like a
-- different failure.
local function counter_or_fail(where)
  local v = counter(1)
  if type(v) ~= 'number' then
    Dev.check(run, false,
      ("the counter is readable at %s (margin.layout().lane_disagreements[1] "
       .. "is %s) -- it was a number a moment ago, so the shell stopped "
       .. "publishing mid-run"):format(where, tostring(v)))
    Dev.finish(run)
    return nil
  end
  return v
end

-- ---------------------------------------------------------------------
-- A. CONTROL -- nothing writes input
-- ---------------------------------------------------------------------
--
-- Two runs of identical code disagreeing is the cheapest check there is, and
-- so is a run where the answer must be zero. Without this, phase B's number
-- could be anything the counter happens to accumulate on its own.
local a0 = counter_or_fail("the start of phase A")
if a0 == nil then return end
step("A", PHASE_F, nil)
local a1 = counter_or_fail("the end of phase A")
if a1 == nil then return end
local control_delta = a1 - a0
log(("# A control: %d -> %d over %d frames"):format(a0, a1, PHASE_F))

Dev.check(run, control_delta == 0,
  ("control: %d disagreements while nothing wrote input"):format(control_delta))

-- ---------------------------------------------------------------------
-- B. SCRIPTED DRIVE -- joypad.set, a writer between the two captures
-- ---------------------------------------------------------------------
--
-- HELD, then RELEASED, then held again. A single unbroken hold would still
-- register on every frame (the counter is per-frame, not per-change), but a
-- cycle also exercises the release edge, which is where a writer that only
-- ever ORs bits in would look identical to the human lane.
local function drive(f)
  local phase = f % 24
  if phase < 10 then return { [K1.right] = true }
  elseif phase < 18 then return { [K1.hp] = true }
  else return {} end
end

local b0 = counter_or_fail("the start of phase B")
if b0 == nil then return end
step("B", PHASE_F, drive)
pcall(joypad.set, {})
emu.frameadvance()
local b1 = counter_or_fail("the end of phase B")
if b1 == nil then return end
local drive_delta = b1 - b0
log(("# B joypad.set: %d -> %d over %d frames"):format(b0, b1, PHASE_F))

Dev.check(run, drive_delta > 0,
  ("non-vacuity: %d > 0 disagreements under joypad.set -- zero here would mean "
   .. "the two lanes are captured at points no writer sits between, and every "
   .. "row the panel draws would be a green OK that means nothing")
    :format(drive_delta))

-- ---------------------------------------------------------------------
-- C. MACRO PLAYBACK -- the case the two-lane capture was built for
-- ---------------------------------------------------------------------
--
-- Recorded WITH joypad.set (which is the only way to author a take from a
-- script), then replayed with joypad.set silent, so every disagreement counted
-- during the replay window is attributable to the macro and nothing else.
local macro_delta, macro_frames, macro_note = nil, 0, ""

if type(macro) ~= 'table' or not macro.record then
  macro_note = "this build exposes no macro.* API"
else
  -- macro.record() is DEFERRED, and the first one in a session takes several
  -- frames to arm. Driving input before it is really on puts those frames
  -- BEFORE the anchor -- they change the machine but are not in the take.
  -- Gate on the state the editor publishes, never on a guessed frame count.
  macro.new()
  macro.record()
  local armed = 0
  while not macro.is_recording() and armed < 180 do
    emu.frameadvance(); armed = armed + 1
  end
  log(("# C record() armed after %d frame(s)"):format(armed))

  if not macro.is_recording() then
    macro_note = "macro.record() never armed"
  else
    local TAKE = 24
    for f = 1, TAKE do
      pcall(joypad.set, drive(f))
      emu.frameadvance()
    end
    pcall(joypad.set, {})
    macro.stop()
    emu.frameadvance()
    local rows = macro.row_count()
    log(("# C recorded %d row(s)"):format(rows))

    if rows <= 0 then
      macro_note = "the recording captured no rows"
    else
      -- Playback drives P1 only if the take claimed it. A take recorded
      -- through joypad.set sets s_drives from what was actually recorded --
      -- but say so explicitly rather than hoping, because a macro that drives
      -- nobody replays as silence and would read as "the lanes agreed".
      if macro.set_drives then pcall(macro.set_drives, 0, true) end
      log(("# C macro drives P1: %s"):format(tostring(macro.drives and macro.drives(0))))

      local c0 = counter(1)
      macro.play(false)
      local guard = 0
      while not macro.is_playing() and guard < 180 do
        emu.frameadvance(); guard = guard + 1
      end
      log(("# C play() started after %d frame(s)"):format(guard))

      -- NO joypad.set in this loop. That is the whole point of the phase.
      local played = 0
      while macro.is_playing() and played < rows * 6 do
        emu.frameadvance(); played = played + 1
      end
      emu.frameadvance()
      local c1 = counter(1)
      macro_delta, macro_frames = c1 - c0, played
      log(("# C macro playback: %d -> %d over %d frames"):format(c0, c1, played))
    end
  end
end

if macro_delta == nil then
  log("# C SKIPPED: " .. macro_note)
  Dev.check(run, false,
    "macro playback was measurable at all (" .. macro_note .. ")")
else
  -- THIS WAS PINNED AT 0, AND THE PIN HAS BEEN PAID OFF. It used to read:
  -- "the engine lane is captured before SpecInputApply writes the macro's
  -- bytes, so this is expected to be 0" -- deliberately arranged to go red the
  -- day a lane was captured after SpecStep. `[MEASURED 2026-08-06]` that lane
  -- landed (INPUT_LANE_ENGINE, three call sites, one after the CONFIRMED
  -- SpecStep in each of RunFrame's branches) and this went red at 18/25 exactly
  -- as designed.
  --
  -- NOW ASSERTED NON-ZERO, which is the stronger claim: macro playback MUST
  -- move the counter, because a macro is an input writer and the whole point of
  -- the lanes is to see writers. Zero here again would mean the post-SpecStep
  -- lane stopped being captured -- a silent regression that every other check
  -- in this file would sail past, since A and B exercise joypad.set only.
  --
  -- NOT pinned to 18. The exact number depends on how much of the recorded row
  -- set differs from neutral, which is a property of the recording rather than
  -- of the capture; pinning it would make an unrelated change to the recording
  -- look like a capture defect. `> 0` is the falsifiable claim, and the
  -- measured value is logged beside it so a reader can see the magnitude.
  log(("# C [MEASURED] macro playback moved the counter by %d over %d frames")
        :format(macro_delta, macro_frames))
  Dev.check(run, macro_delta > 0,
    ("macro playback: %d > 0 disagreements over %d frames -- the engine lane is "
     .. "read after SpecInputApply, so a macro's staged bytes reach it. Zero "
     .. "would mean the post-SpecStep capture is gone and phases A and B would "
     .. "not notice")
      :format(macro_delta, macro_frames))
end

-- ---------------------------------------------------------------------
-- Hold, so the panel can be photographed with live rows and a live counter
-- ---------------------------------------------------------------------
--
-- The marker goes out AFTER this: `lemalta test` polls the log and tears the
-- run down the moment it appears, so emitting it before the hold leaves
-- nothing to photograph. 60 frames at speed 0 is about a second and no `sleep`
-- can be timed against it.
if os.getenv("VSAV_HOLD") then
  log("# holding: joypad.set cycling for ~40s -- capture during this window")
  for f = 1, 60 * 40 do
    pcall(joypad.set, drive(f))
    Dev.hold(run)
    emu.frameadvance()
  end
  pcall(joypad.set, {})
end

Dev.finish(run)
