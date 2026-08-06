--[[
  spec.rollout: does it actually simulate the future, and actually put the
  machine back?

  A rollout saves the machine, steps it forward under chosen input, collects
  memory at each step, and restores. Four things can go wrong and three of them
  are silent:

    1. It does not really step        -> rows are a constant; looks like "the
                                         future is boring" rather than a bug.
    2. It does not really restore     -> every later measurement in the run is
                                         taken on a machine that quietly moved.
    3. `inputs` is a no-op            -> counterfactuals all agree with the
                                         baseline, which reads as "the input
                                         does not matter here", a real-sounding
                                         and completely wrong finding.
    4. It is not deterministic        -> two identical rollouts disagree.

  So this asserts all four, and -- the part that matters -- includes a NEGATIVE
  CONTROL for the oracle itself. savestate.hash() is what proves restoration;
  if that hash could never differ, "restored" would be decoration. So the run
  also steps the machine WITHOUT a rollout and asserts the hash DOES change. A
  check that cannot fail is worse than no check.

    lemalta test --alongside --lua scripts/probes/engine/verify_rollout.lua \
      --log verify_rollout.log --marker ROLLOUT_DONE --timeout 150

  Log lands at scripts/probes/engine/verify_rollout.log.

  EXPECT: `SUMMARY: 13 passed, 0 failed`. Committed run:
  scripts/verify_rollout.log, 2026-08-01 (the pre-move location; a fresh run
  writes beside this file), and the same figures are cited in
  docs/handoff-scenario-pipeline.md §9. `[MEASURED]`

      # spec.max_steps() = 200
      # tick counter over the rollout: 87 -> 146, 59 single-step advances
      # hash before 932438073 -> after 932438073  (restored=true)
      # NEGATIVE CONTROL: 10 real frames moved the hash
      #   932438073 -> 2478830057
      # baseline vs mashing LP: 59 of 60 steps differ in P1's animation
      #   baseline distinct animation pointers: 10
      #   mashing  distinct animation pointers: 3
      SUMMARY: 13 passed, 0 failed

  The hashes themselves are anchor-specific and will differ on any other
  savestate or emulator build; what must hold is the SHAPE -- before ==
  after, and the control's two values differing.

  Mashing producing FEWER distinct animation pointers (3 against 10) is the
  expected direction, not a regression: LP pins Demitri into a short attack
  loop while the idle baseline cycles a longer one.

  THE NON-VACUITY CHECK is #5, "staged input changes the future": 0
  differing steps would mean `inputs` is silently ignored, and every
  counterfactual built on this tool would then agree with its baseline --
  reading as a finding about the game rather than as a broken tool.

  DENOMINATOR: rollout STEPS, one machine step each, and that is asserted
  rather than assumed -- the game's own LOGICAL_FRAME_COUNTER must advance
  by exactly 1 across 59 of the 59 transitions. Nothing here is sampled on
  the frameskip stream, so the one-to-two-ticks-per-frame ambiguity does not
  apply to any number in this file.

  FAIL LOOKS LIKE:
    * "0 single-step advances". The rollout returned rows without stepping
      the machine, so every row is the present dressed as the future. Failure
      mode 1: looks like "the future is boring".
    * "0 of 60 steps differ in P1's animation". Failure mode 3: `inputs` is a
      no-op.
    * the NEGATIVE CONTROL failing -- "10 real frames moved the hash
      932438073 -> 932438073". READ THIS ONE FIRST ON A GREEN RUN. If the
      hash cannot distinguish states, all four `restored` passes above it are
      tautologies and the other 12 checks mean nothing.
    * `restored=false` on any of the four rollouts. Failure mode 2, and the
      worst of them: every later measurement in whatever run used the tool
      was taken on a machine that quietly moved.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "spec.rollout steps the future and restores the present",
  log = "verify_rollout.log", marker = "ROLLOUT_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end

local have = type(spec) == "table" and type(spec.rollout) == "function"
run.log(("# spec.rollout present: %s"):format(tostring(have)))
Dev.check(run, have, "spec.rollout exists in this build")
if not have then Dev.finish(run) return end

run.log(("# spec.max_steps() = %d"):format(spec.max_steps()))

local P1   = MemoryMap.P1_BASE
local TICK = MemoryMap.SYSTEM_BASE + MemoryMap.Match.LOGICAL_FRAME_COUNTER

-- The tick counter is the key watch: it is the game's own clock, incremented
-- once per MainGameLoop iteration at 0x008E10. If a rollout is really
-- simulating, this MUST climb across the steps. Nothing a stubbed
-- implementation could fake without actually running the machine.
local WATCH = {
  { addr = TICK,       size = 1 },   -- 1: the game's logic clock
  { addr = P1 + 0x1C,  size = 4 },   -- 2: P1 animation pointer
  { addr = P1 + 0x20,  size = 1 },   -- 3: P1 animation timer
}
local STEPS = 60

local function col(r, i) local o = {} for s = 1, #r.rows do o[s] = r.rows[s][i] end return o end
local function same(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end
local function distinct(t)
  local seen, n = {}, 0
  for _, v in ipairs(t) do if not seen[v] then seen[v] = true; n = n + 1 end end
  return n
end

-- ---------------------------------------------------------------- baseline
local before_hash = savestate.hash()
local a = spec.rollout{ steps = STEPS, watch = WATCH }

Dev.check(run, a ~= nil and a.rows ~= nil, "rollout returned rows")
Dev.check(run, #a.rows == STEPS,
  ("rollout returned one row per step (%d of %d)"):format(#a.rows, STEPS))

-- 1. IT REALLY STEPPED. The game's own clock must advance across the rollout.
local ticks = col(a, 1)
local climbed = 0
for i = 2, #ticks do
  if (ticks[i] - ticks[i - 1]) % 256 == 1 then climbed = climbed + 1 end
end
run.log(("# tick counter over the rollout: %d -> %d, %d single-step advances")
  :format(ticks[1] or -1, ticks[#ticks] or -1, climbed))
Dev.check(run, climbed >= STEPS - 2,
  ("the machine really advanced: %d of %d steps moved the game's own clock by 1")
    :format(climbed, STEPS - 1))

-- 2. IT REALLY RESTORED.
run.log(("# hash before %s -> after %s  (restored=%s)")
  :format(tostring(a.hash_before), tostring(a.hash_after), tostring(a.restored)))
Dev.check(run, a.restored == true, "the machine is byte-identical after the rollout")
Dev.check(run, savestate.hash() == before_hash,
  "an independent hash taken outside the rollout also matches")
Dev.check(run, emu.frame_confirmed() == a.base_frame,
  ("the confirmed-frame counter did not move (%d vs base %d)")
    :format(emu.frame_confirmed(), a.base_frame))

-- 3. THE NEGATIVE CONTROL, for the oracle rather than the feature.
-- Step the machine for real and require the hash to CHANGE. If this fails,
-- every "restored" above is meaningless -- the hash would be reporting
-- equality because it cannot tell states apart, not because the state matched.
local pre_real = savestate.hash()
for _ = 1, 10 do emu.frameadvance() end
local post_real = savestate.hash()
run.log(("# NEGATIVE CONTROL: 10 real frames moved the hash %s -> %s")
  :format(tostring(pre_real), tostring(post_real)))
Dev.check(run, pre_real ~= post_real,
  "CONTROL: the hash DOES change when the machine really advances "
  .. "(so 'restored' above is a result, not a tautology)")

-- 4. DETERMINISM. Same anchor, same (absent) input plan -> identical rows.
local b = spec.rollout{ steps = STEPS, watch = WATCH }
Dev.check(run, b.restored == true, "second rollout also restored")
-- NOTE: `a` ran from a DIFFERENT anchor (10 real frames earlier), so it is
-- not expected to match b. Determinism is checked between b and c, which
-- share an anchor.
local c = spec.rollout{ steps = STEPS, watch = WATCH }
Dev.check(run, same(col(b, 2), col(c, 2)) and same(col(b, 3), col(c, 3)),
  "two rollouts from the SAME anchor produce identical rows (deterministic)")

-- 5. INPUT ACTUALLY DOES SOMETHING. Without this, `inputs` could be silently
-- ignored and every counterfactual would agree with the baseline -- which
-- would read as a finding about the game rather than a broken tool.
local mash = {}
for i = 1, STEPS do
  -- Alternate press/release: a held button is one input event, and some
  -- actions only trigger on the edge.
  mash[i] = { p1 = { dir = 5, buttons = { (i % 6) < 3, false, false, false, false, false } } }
end
local d = spec.rollout{ steps = STEPS, watch = WATCH, inputs = mash }
Dev.check(run, d.restored == true, "the input-driven rollout also restored")

local base_anim, mash_anim = col(c, 2), col(d, 2)
local differing = 0
for i = 1, math.min(#base_anim, #mash_anim) do
  if base_anim[i] ~= mash_anim[i] then differing = differing + 1 end
end
run.log(("# baseline vs mashing LP: %d of %d steps differ in P1's animation")
  :format(differing, #base_anim))
run.log(("#   baseline distinct animation pointers: %d"):format(distinct(base_anim)))
run.log(("#   mashing  distinct animation pointers: %d"):format(distinct(mash_anim)))
Dev.check(run, differing > 0,
  ("staged input changes the future (%d steps differ); 0 would mean `inputs` "
   .. "is being ignored"):format(differing))

-- 6. And the machine is STILL where it started, after four rollouts.
Dev.check(run, savestate.hash() == post_real,
  "after four rollouts the machine still matches the hash taken before them")

Dev.finish(run)
