--[[
  Regression test for cps2-hitboxes.lua's DELAY BUFFER.

  What it guards: update_hitboxes() advances a DRAW_DELAY-deep buffer one
  slot per frame (shift_frame_buffer). Get that wrong -- copy vs
  reference, off-by-one, aliasing -- and the trainer draws hitboxes for
  the wrong frame. In a tool whose whole job is showing hitboxes
  accurately that is the worst possible silent bug, so any change to that
  advance needs evidence, not reasoning.

  HOW IT MEASURES, and why it is built this way. Two earlier designs
  failed, both instructive:

  1. Fingerprinting the gui.box/gui.drawline calls the renderer emits is
     NOT deterministic. Drawing frames alternate with skipped ones and
     the phase drifts between runs -- two runs of IDENTICAL code
     disagree, so a before/after diff reports pure noise. (Discovered
     only by running the control; the noisy diff had already looked like
     a real regression.)
  2. From an IDLE savestate every drawing frame yields the same
     fingerprint, so a one-frame delay error is invisible regardless.

  So this fingerprints the buffer's own DATA via a test seam
  (cps2HitboxModule.debug_draw_slot_fingerprint), sampled on a hook the
  emulated clock drives rather than the renderer -- no render timing
  involved -- and it DRIVES INPUT so the fighters move and the boxes
  genuinely change frame to frame. A delay-buffer error then shows up as
  a shifted sequence.

  Loads the stack via scripts/app.lua, which returns -- so this registers
  an ordinary chained after-hook instead of monkey-patching an unrelated
  module for a per-frame tick, which is what it had to do when the entry
  point never returned. Still lives in scripts/ because the stack reads
  its assets relative to cwd.

  RUN (writes hitbox_fingerprint.ndjson beside this file):
    lemalta test --alongside \
      --lua /home/nbee/dev/anita/phobos/scripts/hitbox_fingerprint.lua \
      --log hitbox_fingerprint.log --marker HITBOX_FP_DONE --timeout 240

  Compare two runs by diffing the `sum` column of the ndjson. Identical
  code MUST produce identical output -- verify that control before
  trusting any before/after comparison. That control PASSES today
  (two runs agree exactly), which the earlier draw-call version never did.

  STILL INCOMPLETE, and the run says so rather than passing quietly: the
  driven input does not reach the game, so the scene stays static and the
  "boxes actually changed over time" check FAILS with distinct=1. P1's X
  position and action state were confirmed unchanged across 400 frames.
  The training stack's own controller runs later in register-before than
  this probe's hook and sets the pad itself, so inputs set here are
  overwritten. Intercepting the global joypad.set to merge them in was
  tried and is WORSE -- replacing it before the stack loads breaks stack
  startup outright (zero frames sampled). The remaining approach is to
  drive motion THROUGH the stack rather than around it: its macro
  playback, or a dummy-action setting, or a savestate captured mid-move.
  Until then this measures determinism only, not correctness.
]]

local Dev = require 'scripts.dev.harness'
local Hitboxes = require 'scripts.state.cps2-hitboxes'
local MemoryMap = require 'scripts.state.memory-map'

-- No settle delay: the fixture savestate is captured MID-JUMP and the
-- arc plays out in about 40 frames, so waiting even one second before
-- sampling throws away the entire moving portion and leaves a static
-- scene -- which is exactly what happened, silently, when this was 60.
local SETTLE = 0
local FRAMES = 150     -- sampled frames; the jump arc is the first ~40

local run = Dev.begin{
  title = "hitbox delay-buffer fingerprint",
  log = "hitbox_fingerprint.log",
  marker = "HITBOX_FP_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_morrigan_midjump.fs",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log, KEYS = run.log, run.keys

local done = false
local ticks = 0        -- probe-local clock, driven by the emulated frame hook
local frames = 0
local nonzero = 0
local sums = {}

-- A fixed, repeating input pattern. Keyed off the probe's own frame
-- counter (not wall clock, not the renderer), so the motion -- and
-- therefore the box geometry -- is reproducible run to run.
local PATTERN = {
  { at = 0,   set = { "P1 Right" } },
  { at = 25,  set = { "P1 Right", "P1 Weak Punch" } },
  { at = 40,  set = {} },
  { at = 55,  set = { "P1 Up", "P1 Right" } },
  { at = 80,  set = { "P1 Strong Kick" } },
  { at = 95,  set = {} },
  { at = 110, set = { "P1 Left" } },
  { at = 135, set = { "P1 Down", "P1 Medium Punch" } },
  { at = 150, set = {} },
}
local CYCLE = 180

local function drive()
  local phase = ticks % CYCLE
  local chosen
  for _, step in ipairs(PATTERN) do
    if phase >= step.at then chosen = step.set end
  end
  if not chosen then return end
  local set = {}
  for _, name in ipairs(chosen) do
    local key = (KEYS and KEYS[name]) or name
    set[key] = true
  end
  pcall(joypad.set, set)
end

local function sample()
  ticks = ticks + 1
  if done then return end
  if ticks < SETTLE then return end
  drive()

  local sum, n = Hitboxes.debug_draw_slot_fingerprint()
  frames = frames + 1
  sums[#sums + 1] = sum
  if n > 0 then nonzero = nonzero + 1 end
  -- Diagnostic: is the GAME advancing and is input landing at all? A
  -- constant fingerprint could mean the buffer is broken, the game is
  -- paused, or the stack is overriding our inputs -- these tell them
  -- apart instead of leaving it to guesswork.
  -- game.active() (cps2-hitboxes.lua:131) gates the whole hitbox
  -- pipeline on these; if it reads false the buffer stays empty and the
  -- fingerprint is 0 no matter how much the fighters move.
  local a4  = memory.readdword(0xFF8004)
  local a8  = memory.readdword(0xFF8008)
  local w8  = memory.readword(0xFF8008)
  local wA  = memory.readword(0xFF800A)
  local p1x = memory.readword(MemoryMap.addr(1, MemoryMap.Player.X_POS))
  local p1anim = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.ACTION_SUB_STATE))
  run.streams:emit("hitbox.frame",
    { f = frames, sum = sum, fields = n, p1x = p1x, anim = p1anim,
      fc = emu.framecount(), a4 = a4, a8 = a8, w8 = w8, wA = wA,
      -- hooks/register-after.lua gates the whole systems dispatch --
      -- including the hitbox update -- on this flag.
      begun = (globals and globals.state and globals.state.game_state
               and globals.state.game_state.match_begun) and 1 or 0 })

  if frames >= FRAMES then
    local total = 0
    local distinct = {}
    for i, v in ipairs(sums) do
      total = (total * 17 + v + i) % 2147483647
      distinct[v] = true
    end
    local ndistinct = 0
    for _ in pairs(distinct) do ndistinct = ndistinct + 1 end

    -- SHIFT SENSITIVITY: the failure this test exists to catch is the
    -- drawn boxes lagging the game state by one frame too many or too
    -- few, which shows up as the whole sequence sliding one position.
    -- That is only detectable where consecutive frames DIFFER, so count
    -- them: it is exactly the number of positions at which a one-frame
    -- shift would be visible. A static scene scores 0 and the test is
    -- decorative no matter how many frames it samples.
    local shift_sensitive = 0
    for i = 2, #sums do
      if sums[i] ~= sums[i - 1] then shift_sensitive = shift_sensitive + 1 end
    end

    log(("# FINGERPRINT frames=%d total=%d distinct=%d shift_sensitive=%d")
      :format(frames, total, ndistinct, shift_sensitive))
    Dev.check(run, frames == FRAMES, ("sampled %d frames"):format(frames))
    Dev.check(run, nonzero > FRAMES * 0.9,
      ("the buffer held real box data on %d/%d frames"):format(nonzero, frames))
    Dev.check(run, ndistinct > 20,
      ("boxes changed over time (%d distinct fingerprints)"):format(ndistinct))
    Dev.check(run, shift_sensitive > 20,
      ("a one-frame delay error would be visible at %d positions -- this test "
       .. "can actually detect the bug it exists for"):format(shift_sensitive))
    Dev.finish(run)
    done = true
  end
end

-- Chain a normal after-hook onto the app's own.
--
-- This used to piggyback allocProfiler.frame() -- monkey-patching an
-- unrelated module purely to obtain a per-frame tick -- because the old
-- entry point never returned, so there was no "after the app loads" in
-- which to register anything. scripts/app.lua returns now, so this is
-- just a hook chained the ordinary way.
local app = require 'scripts.app'
local prev_after = emu.registerafter(function()
  if prev_after then prev_after() end
  sample()
end)

log("# app wired; running its loop")
app.run()
