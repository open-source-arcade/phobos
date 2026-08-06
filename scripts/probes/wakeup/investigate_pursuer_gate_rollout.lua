--[[
  §5.1: can the PURSUER half of the pursuit gate be closed at all?

  The pursuit gate (Pursuit, 0x027ACC) is nine conditions and reads BOTH
  players. Five of them are on the pursuer, four via
  canPlayerDoGroundedSpecialMove (0x0290B2) which is pure eligibility:

    +0x18A OTG_RESTRICTION   non-zero -> bail
    +0x110 IN_DARK_FORCE     mismatch -> bail
    +0x190 DARK_FORCE_ON_CRAB non-zero -> bail
    +0x038 AIR_STATE         airborne -> not eligible
    +0x175 DASH_ATTACK       non-zero -> not eligible
    +0x171 IS_TECH_HIT       non-zero -> not eligible
    +0x119 CHAIN_FLAG        non-zero -> not eligible

  Every one is implemented from ROM and NONE has ever been observed closing
  the gate live: in a sweep-and-watch capture the attacker recovers and stands
  there, so all five read zero on every tick. `flag 95 -> defender gate 78 ->
  both players 78` - the pursuer side removed nothing.

  The obvious provocation is to put the attacker in the air and watch
  AIR_STATE. That was tried and FAILED: "+0x038 non-zero on 0 ticks, max 0,
  despite the offset and key name both being correct. The input did not land."
  investigate_knockdown_sprites.lua:314 still fails on purpose because of it -
  a silent zero and an unwired code path read identically.

  WHY A ROLLOUT SETTLES IT. That failure was an INPUT DELIVERY problem, not a
  question about the game. spec.rollout stages input through the frame's own
  input record (the same path macro playback uses) and steps the machine
  itself, so "the input did not land" stops being a possible explanation.
  Either AIR_STATE moves or the field does not mean what the map says.

  THE ORACLE IS AN INDEPENDENTLY MEASURED NUMBER. docs/game-loop.md records
  that from a neutral idle, holding up takes ~9 ticks to make AIR_STATE
  non-zero (investigate_jump_startup_baseline.lua). So this is not merely
  "did something change" - there is a value to agree with, measured by a
  different method on a different day.

  THE CONTROL: the same rollout with NO input must leave AIR_STATE at zero.
  Without it, a probe that made every field non-zero for an unrelated reason
  would look like success.

    lemalta test --alongside --lua scripts/probes/wakeup/investigate_pursuer_gate_rollout.lua \
      --log pursuer_gate_rollout.log --marker PURSUER_GATE_DONE --timeout 150

  EXPECT: SUMMARY: 7 passed, 0 failed.

    * the control rollout restored the machine;
    * the CONTROL itself: standing still leaves AIR_STATE non-zero on 0 of 90
      ticks. A non-zero control means something other than the input is moving
      the field, and no number below it is attributable to anything;
    * the jump rollout restored the machine;
    * THE NON-VACUITY CHECK, and the reason this file exists: AIR_STATE
      non-zero on MORE THAN 0 of 90 ticks while up is held. Zero is exactly
      what investigate_knockdown_sprites.lua:314 has always reported, and a
      zero satisfies every downstream check by saying nothing;
    * the first non-zero step lands in 4..16, against the ~9 measured by a
      different method in investigate_jump_startup_baseline.lua;
    * at least one of the seven pursuer-side conditions moved;
    * two rollouts with the same input plan produce identical AIR_STATE
      columns -- without which none of the above is a measurement.

  [MEASURED] docs/handoff-scenario-pipeline.md §5.1, tagged
  `[VERIFIED 2026-07-31]`, records this probe's run:

    CONTROL (no input):  AIR_STATE non-zero on  0 of 90 ticks
    HOLDING UP:          AIR_STATE non-zero on 81 of 90 ticks, first at step 4
    same input plan twice: identical

  READ THE STARTUP CHECK'S MARGIN BEFORE TRUSTING IT. 4 is the LOWER BOUND of
  the 4..16 window, so the measured value sits exactly on the edge. A run
  reporting first-at-3 fails that check without the model being wrong; treat
  a failure there as a question about sampling phase, not as a refutation.

  FAIL LOOKS LIKE: `AIR_STATE non-zero on 0 of 90 ticks` under held up -- the
  input is still not landing, and §5.1 reverts to open. Or a NON-zero control,
  which invalidates the other six checks whatever they say. Or the two
  identical plans disagreeing, which means these are not measurements.

  NO LOG IS COMMITTED BESIDE THIS PROBE (`pursuer_gate_rollout.log` does not
  exist here), so the figures above come from the doc, not from a file a fresh
  run can be diffed against.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local run = Dev.begin{
  title = "can the pursuer half of the pursuit gate be closed",
  log = "pursuer_gate_rollout.log", marker = "PURSUER_GATE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end

if type(spec) ~= "table" or type(spec.rollout) ~= "function" then
  Dev.check(run, false, "spec.rollout exists (build fbneo-rr at 6376908f or later)")
  Dev.finish(run)
  return
end

local P    = MemoryMap.Player
local P1   = MemoryMap.P1_BASE
local TICK = MemoryMap.SYSTEM_BASE + MemoryMap.Match.LOGICAL_FRAME_COUNTER

-- Order matters: these indices are used below.
local WATCH = {
  { addr = TICK,                    size = 1 },  -- 1 the game's clock
  { addr = P1 + P.AIR_STATE,        size = 1 },  -- 2 airborne
  { addr = P1 + P.OTG_RESTRICTION,  size = 1 },  -- 3
  { addr = P1 + P.DASH_ATTACK,      size = 1 },  -- 4
  { addr = P1 + P.IS_TECH_HIT,      size = 1 },  -- 5
  { addr = P1 + P.CHAIN_FLAG,       size = 1 },  -- 6
  { addr = P1 + P.IN_DARK_FORCE,    size = 1 },  -- 7
  { addr = P1 + P.DARK_FORCE_ON_CRAB, size = 1 },-- 8
}
local IDX = { tick=1, air=2, otg=3, dash=4, tech=5, chain=6, df=7, crab=8 }
local STEPS = 90

local function col(r, i)
  local o = {}
  for s = 1, #r.rows do o[s] = r.rows[s][i] end
  return o
end
local function nonzero(t)
  local n, mx, first = 0, 0, nil
  for i, v in ipairs(t) do
    if v ~= 0 then
      n = n + 1
      if not first then first = i end
      if v > mx then mx = v end
    end
  end
  return n, mx, first
end

-- Hold a direction for the whole rollout. dir is numpad; 8 = up, 5 = neutral.
local function hold(dir, n)
  local rows = {}
  for i = 1, n do rows[i] = { p1 = { dir = dir } } end
  return rows
end

-- ------------------------------------------------------------ the control
local idle = spec.rollout{ steps = STEPS, watch = WATCH }
Dev.check(run, idle.restored, "control rollout restored the machine")

local idle_air, idle_air_max = nonzero(col(idle, IDX.air))
run.log(("# CONTROL (no input): AIR_STATE non-zero on %d of %d ticks (max %d)")
  :format(idle_air, STEPS, idle_air_max))
Dev.check(run, idle_air == 0,
  ("control: standing still leaves the attacker grounded (%d ticks airborne)")
    :format(idle_air))

-- ------------------------------------------------------------ the question
local jump = spec.rollout{ steps = STEPS, watch = WATCH, inputs = hold(8, STEPS) }
Dev.check(run, jump.restored, "jump rollout restored the machine")

local air = col(jump, IDX.air)
local air_ticks, air_max, air_first = nonzero(air)
run.log(("# HOLDING UP: AIR_STATE non-zero on %d of %d ticks (max %d), first at step %s")
  :format(air_ticks, STEPS, air_max, tostring(air_first)))

-- THE headline. investigate_knockdown_sprites.lua:314 has been failing on
-- exactly this for as long as it has existed.
Dev.check(run, air_ticks > 0,
  ("the attacker CAN be put airborne under scripted input (%d ticks); this is "
   .. "the check investigate_knockdown_sprites.lua:314 fails on"):format(air_ticks))

-- Agree with the independently measured jump startup (~9 ticks from neutral).
if air_first then
  run.log(("# jump startup: AIR_STATE first non-zero at step %d "
    .. "(docs/game-loop.md measured ~9 from neutral, different method)")
    :format(air_first))
  Dev.check(run, air_first >= 4 and air_first <= 16,
    ("startup lands near the independently measured ~9 ticks (got %d)")
      :format(air_first))
end

-- ------------------------------------ which pursuer conditions actually move
run.log("# pursuer-side conditions across the jump rollout:")
local closes = 0
for _, k in ipairs({ "air", "otg", "dash", "tech", "chain", "df", "crab" }) do
  local n, mx = nonzero(col(jump, IDX[k]))
  run.log(("#   %-6s non-zero on %3d ticks (max %d)"):format(k, n, mx))
  if n > 0 then closes = closes + 1 end
end
Dev.check(run, closes > 0,
  ("at least one pursuer-side condition is exercisable (%d of 7 moved)"):format(closes))

-- ------------------------------------------------- does it survive as data?
-- Two rollouts with the same input plan must agree, or the numbers above are
-- not a measurement of anything.
local jump2 = spec.rollout{ steps = STEPS, watch = WATCH, inputs = hold(8, STEPS) }
local a, b = col(jump, IDX.air), col(jump2, IDX.air)
local identical = #a == #b
for i = 1, #a do if a[i] ~= b[i] then identical = false break end end
Dev.check(run, identical, "the same input plan produces the same future twice")

run.log("# INTERPRETATION")
if air_ticks > 0 then
  run.log("#   The pursuer half of the gate is REACHABLE. The earlier zero was")
  run.log("#   input delivery, not the game: driving the same field through the")
  run.log("#   frame's input record moves it immediately. §5.1's open question")
  run.log("#   was about the probe, not about VSAV.")
else
  run.log("#   AIR_STATE stayed zero even under staged input. That is now a")
  run.log("#   claim about the GAME or the offset, not about input delivery -")
  run.log("#   spec.rollout stages through the same path macro playback uses.")
end

Dev.finish(run)
