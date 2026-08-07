--[[
  investigate_savestate_stall -- does `savestate.load` stop the frame clock?

  THE QUESTION. As of 2026-08-07 three probes time out on HEAD while a fourth
  runs to completion, and the difference between them is not what anyone
  guessed:

    verify_margin_geometry    PASSES, 13/13 -- and loads NO savestate
    verify_input_provenance   blocks
    verify_input_lanes        blocks
    verify_impossible_gate    blocks       -- and never touches the margins

  All four end up in a match at game_speed 0 with the round timer frozen, and
  the passing one drives 238 frames through the margin row grid, so the
  rendering path and frame advancing both work. The ONE thing the three blocking
  probes share and the passing one does not is that they load a savestate
  through Dev.begin{savestate=...}.

  WHAT WAS ALREADY RULED OUT, so nobody re-runs it:
    * NOT a crash. Measured over 144s at 8s intervals: the process stays alive
      and the game window stays mapped (`xdotool search --name "Fightcade
      FBNeo"` returns 1 throughout).
    * NOT a spin. CPU is 0.0% for the whole run -- it is BLOCKED, not burning.
    * NOT a contended rig. Every run above was on a rig `lemalta status`
      reported empty.
    * NOT the margins. verify_impossible_gate never calls margin.layout().
    * NOT one savestate. Both vsavj_p1_demitri.fs and vsavj_p1_morrigan.fs do it.

  WHAT THIS PROBE DOES. It splits the two halves that were always fused, by
  taking NO savestate through Dev.begin -- exactly as verify_margin_geometry
  does -- and then loading one itself, in the middle, with the frame clock
  measured on both sides of the call:

    phase 1  advance CONTROL_F frames, no load           -- must complete
    phase 2  savestate.load(...)                         -- must return
    phase 3  advance CONTROL_F frames, after the load    -- the question

  Each phase logs every 10 frames, so the exact statement that stops is in the
  log rather than inferred from where it went quiet.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4). The rig must be EMPTY first
  -- `lemalta status`:

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/investigate_savestate_stall.lua \
      --log investigate_savestate_stall.log \
      --marker SAVESTATE_STALL_DONE --timeout 120

  Log lands at scripts/probes/engine/investigate_savestate_stall.log.

  HOW TO READ THE RESULT -- both outcomes are informative, which is why this is
  an `investigate_` and not a `verify_`:

    * Phase 1 completes, the load returns, phase 3 STOPS partway (the log's last
      line is `# C frame 10/30` or similar, and no SUMMARY appears):
      CONFIRMED -- loading a savestate stops the frame clock. That is a shell
      defect, and every probe that loads one is blocked by it.
    * All three phases complete and the marker appears: REFUTED -- the load is
      not the trigger, and the difference between the two probe groups is
      something else. Say so and look again; do not leave the hypothesis
      standing on this file's name.
    * Phase 1 itself stops: the rig or the binary is broken in a way that has
      nothing to do with savestates, and every measurement above is suspect.

  `[OPEN]` this probe locates the trigger. It does not explain it -- what
  blocks, and on what, needs the C++ side.
]]

local Dev = require 'scripts.dev.harness'

-- No savestate and no preconditions, deliberately: that is the shape of the
-- probe that PASSES, and the point is to add the one missing ingredient by
-- hand rather than to have Dev.begin fold it in before the clock is measured.
local run = Dev.begin{
  title = "does savestate.load stop the frame clock",
  log = 'investigate_savestate_stall.log',
  marker = 'SAVESTATE_STALL_DONE',
}
if not run then return end
local log = run.log

local CONTROL_F = 30

-- Advance `n` frames, logging every 10, and return how many actually happened.
-- The count is what makes a stop legible: a phase that reports 30/30 ran, and a
-- phase whose last line is 10/30 stopped inside frame 11.
local function advance(tag, n)
  local done = 0
  for f = 1, n do
    emu.frameadvance()
    done = done + 1
    if f % 10 == 0 then log(("# %s frame %d/%d"):format(tag, f, n)) end
  end
  return done
end

-- --- phase 1: the control ---------------------------------------------------
log("# A advancing " .. CONTROL_F .. " frames with NO savestate loaded")
local a = advance("A", CONTROL_F)
Dev.check(run, a == CONTROL_F,
  ("control: %d/%d frames advanced before any load -- if this fails the rig or "
   .. "the binary is broken independently of savestates and nothing below is "
   .. "measuring what it claims"):format(a, CONTROL_F))

-- --- phase 2: the load ------------------------------------------------------
--
-- The same path Dev.begin uses, and the same pcall discipline: savestate.load's
-- FIRST return is "did it raise", not "did it work", so a bare pcall status
-- reads a failed load as a success.
local PATH = '../../../dev-scripts/savestates/vsavj_p1_morrigan.fs'
log("# B loading " .. PATH)
local pok, ok, lerr = pcall(savestate.load, PATH)
log(("# B load returned: raised=%s ok=%s err=%s")
      :format(tostring(not pok), tostring(ok), tostring(lerr)))
Dev.check(run, pok and ok ~= false,
  ("the load itself returned (raised=%s ok=%s)"):format(tostring(not pok), tostring(ok)))

-- --- phase 3: the question --------------------------------------------------
log("# C advancing " .. CONTROL_F .. " frames AFTER the load")
local c = advance("C", CONTROL_F)
Dev.check(run, c == CONTROL_F,
  ("after the load: %d/%d frames advanced -- a phase that never reaches this "
   .. "line at all is the stall, and the log's last # C frame says where")
    :format(c, CONTROL_F))

Dev.finish(run)
