--[[
  Creates a savestate with P1/P2 already at point-blank range (pushbox-
  limited distance, dx~=32-36), so every future test can start from it
  directly instead of scripting a distance-closing dance each time -- the
  actual source of the drift/oscillation bug in investigate_contact_jitter.lua
  (holding no input once "close enough" let the characters wander apart
  again between attack attempts).

  Loads vsavj_p1_demitri.fs, closes distance, then holds BOTH players
  neutral (no input) for a settle window once close, and saves the result
  to vsavj_p1_demitri_pointblank.fs alongside the source savestate.

  BOTH PATHS ARE RESOLVED BY THE HARNESS, at call time, and that is the fix
  applied 2026-08-06 -- see "THE DEFECT" below for what they were.

  savestate.save's Lua binding discards BurnStateSave's return value entirely,
  so if fopen() fails because the parent directory does not exist from whatever
  the real cwd is, pcall(savestate.save, ...) still reports success. That silent
  failure is exactly what happened the first time this script was run: "saved"
  with no file ever appearing on disk. So the write is verified independently
  afterwards -- the file is REMOVED first, then re-opened and checked for a
  non-trivial size and a real "FB1 " BurnStateSave header -- instead of trusting
  the pcall. Dev.save_state_file does all three; nothing here reads pcall.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/savestate/make_pointblank_savestate.lua \
      --log make_pointblank_savestate.log \
      --marker POINTBLANK_SAVESTATE_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/savestate/make_pointblank_savestate.log.

  EXPECT: SUMMARY: 2 passed, 0 failed --

    1. "point-blank distance reached and held (dx=N, wanted <= 36)" -- the
       NON-VACUITY CHECK, and dx is RE-READ after the 30-tick settle rather than
       inherited from the phase transition. That re-read is the point: the
       drift/oscillation this fixture exists to kill happens inside the settle
       window, so a check that trusted the transition could not see it.
    2. "a fresh point-blank savestate landed at <DEST>" -- the file was DELETED,
       re-saved, re-opened, and read back with an "FB1 " header and >= 64 bytes.

  CHECK 1 GATES CHECK 2: nothing is written unless the distance held, so a
  fixture whose name lies about its distance cannot reach the disk. Therefore

    2 passed, 0 failed  the artefact exists and is at point-blank range
    1 passed, 1 failed  good distance, the WRITE failed -- read the
                        "# on-disk verification:" line for the path it could
                        not verify; that is the resolver or a permissions
                        problem, and DEST has been deleted, not left stale
    0 passed, 1 failed  either the walk never closed within 600 ticks, or it
                        closed and then drifted back out during the settle.
                        The "# settled at dx=" line says which. NOTHING WAS
                        WRITTEN in this case, by design.

  Compare the reported byte count against `ls -l dev-scripts/savestates/`.

  A REFERENCE FIGURE: the sibling fixture vsavj_p1_morrigan_midjump.fs is 22620
  bytes, so expect roughly that. A few hundred bytes would be a truncated write
  passing the header check.

  THE DEFECT, and why NO earlier result from this probe exists to be doubted.
  [MEASURED 2026-08-06, by inspection and by `find`; not by a run]

  DEST was built as `devtools.script_path() .. "../dev-scripts/savestates/..."`.
  Once the probes moved to scripts/probes/<subject>/ that resolves to
  scripts/probes/dev-scripts/savestates/ -- a directory that does not exist --
  and the canonical store is three levels up at the CHECKOUT ROOT.
  `find . -name '*pointblank*'` returns this script and nothing else, so
  vsavj_p1_demitri_pointblank.fs HAS NEVER EXISTED. There is no committed log
  and no artefact from this probe; there is nothing here to re-judge, only work
  that never happened.

  Two things made that survive: savestate.save reports success on a write that
  never touched the disk (above), and the old first check was
  `Dev.check(run, ok, "savestate.save call did not error")` -- pcall's first
  return, on a function that never raises. A check that cannot fail. It is gone;
  the on-disk verification is the only thing that speaks now.

  THE SOURCE side survived the move only because Dev.begin routes it through
  Harness.state_path, which falls back to the basename across every depth.
  DEST went straight to savestate.save and got no such help -- so the fix is
  the missing other half of that resolver, Dev.save_path + Dev.save_state_file
  (scripts/dev/harness.lua), and it is now shared with css_make_savestate.lua
  and capture_motion_savestate.lua, which had the same defect in a different
  spelling.

  RESOLVED AT SAVE TIME, INSIDE THE CALLBACK, not at load time: cwd is the
  script's own directory when this file loads and the CHECKOUT ROOT inside the
  frameskip callback, so a path computed once is wrong for half the run.

  ANYTHING THAT CLAIMS TO USE THIS FIXTURE HAS NEVER HAD IT. Nothing in the
  checkout references vsavj_p1_demitri_pointblank.fs today (`grep -rn` finds
  only this file), so no probe is silently running on a substitute -- but a
  successful run should also be catalogued in dev-scripts/savestate-library.json
  before anything depends on it. This probe does not add it; that is deliberate
  and it is the next step, not an oversight. [OPEN]

  UNRUN. Every expectation above is structural -- read off the two Dev.check
  calls and the resolver -- because this session could not launch the emulator.
  `[OPEN]` until someone runs the command above and reports the byte count.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player

-- Bare names, both sides. Dev.begin resolves SOURCE through Harness.state_path
-- and the save below resolves DEST through Harness.save_path -- both probe
-- every depth and both cwds at CALL time. The old spellings were built from
-- devtools.script_path() and pointed at scripts/probes/dev-scripts/, which does
-- not exist; see the header.
local SOURCE = "vsavj_p1_demitri.fs"
local DEST_FILE = "vsavj_p1_demitri_pointblank.fs"

local run = Dev.begin{
  title = "create a point-blank-range savestate from vsavj_p1_demitri.fs",
  log = "make_pointblank_savestate.log",
  marker = "POINTBLANK_SAVESTATE_DONE",
  savestate = SOURCE,
  require = { in_match = true },
}
if not run then return end
local log = run.log
log("# SOURCE (resolved by Dev.begin) = " .. SOURCE)
log("# DEST filename                  = " .. DEST_FILE)

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local function x_of(b) return memory.readword(b + P.X_POS) end

local phase = "close_distance"
local settle_ticks = 0
local done = false
local TICKS_MAX = 600

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  if run.frame > TICKS_MAX then
    done = true
    log("# TIMEOUT -- distance never closed")
    Dev.check(run, false,
      ("point-blank distance reached and held (never closed within %d ticks)")
        :format(TICKS_MAX))
    Dev.finish(run)
    return
  end

  local set = {}
  local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
  if dx < 0 then dx = -dx end

  if phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    if dx <= 36 then
      phase = "settle"
      log(("# tick %d: reached point-blank (dx=%d), settling %d ticks with no input")
            :format(run.frame, dx, 30))
    end
  elseif phase == "settle" then
    -- Explicitly neutral -- no input at all, let position/state settle
    -- fully before saving, so replays from this savestate start from a
    -- clean, quiescent frame rather than mid-approach momentum.
    settle_ticks = settle_ticks + 1
    if settle_ticks >= 30 then
      done = true
      -- The distance is the fixture's whole point, so assert it BEFORE saving:
      -- a state written from the wrong distance is worse than none, since
      -- everything downstream trusts the name "pointblank".
      --
      -- MEASURED AGAIN HERE, not inherited from the phase transition, and that
      -- is the entire reason the settle window exists. The transition only
      -- proved dx <= 36 THIRTY TICKS AGO; the drift/oscillation this fixture
      -- was built to kill (investigate_contact_jitter.lua -- holding no input
      -- once "close enough" let the characters wander apart again) happens
      -- inside exactly this window. Re-reading dx is what makes the check able
      -- to fail on the thing it is named after.
      log(("# settled at dx=%d after %d ticks"):format(dx, run.frame))

      -- THE DISTANCE CHECK GATES THE SAVE. A partial artefact plus a
      -- passing-looking SUMMARY is impossible by construction: if the fixture
      -- is not at point-blank range it is not written at all, so nothing
      -- downstream can pick up a state whose name lies about its distance.
      if Dev.check(run, dx <= 36,
           ("point-blank distance reached and held (dx=%d, wanted <= 36)"):format(dx)) then

        -- RESOLVED HERE, inside the callback, where cwd is the checkout root --
        -- not at load time, where it is this script's own directory.
        local dest, perr = Dev.save_path(DEST_FILE)
        if dest then
          -- Deletes first, saves, then RE-OPENS and reads the header back.
          -- pcall's status is never consulted: savestate.save does not raise,
          -- and its binding discards BurnStateSave's return value, so it
          -- reports success for a write that never touched the disk.
          local verified, detail = Dev.save_state_file(dest)
          log("# on-disk verification: " .. detail)
          Dev.check(run, verified, "a fresh point-blank savestate landed at " .. dest)
        else
          log("# DEST could not be resolved: " .. tostring(perr))
          Dev.check(run, false,
            "a fresh point-blank savestate landed at <dev-scripts not found>")
        end
      end

      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
