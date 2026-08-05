--[[
  THE MACHINE AS THE ORACLE: what a move's tick boundaries ACTUALLY are,
  measured by running it, and how far the model's projection is from that.

  WHY THIS EXISTS. `phase-model.lua` derives an attack's phases by walking the
  animation block under the cursor. It is right for ten of fifteen characters
  and wrong for five -- Aulbath 99/115, Anakaris 27/79, Felicia 25/89, Jedah
  20/95, Lei-Lei 17/98 (`verify_phase_lanes`). Four of the five chain TWO
  animation blocks in one attack and the walk cannot see the second coming.

  A rollout does not walk anything. It runs the game and watches
  `IS_ATTACKING` go 1 -> 0, so chaining is invisible to it. The emulator is its
  own oracle -- `spec_rollout.h`: "given identical input a re-simulation is
  bit-exact" -- which makes this ground truth rather than a second model to
  reconcile with the first.

  FELICIA IS THE DEFAULT ON PURPOSE. She is the one failing character that
  chains NOTHING, so she discriminates "the model has a chaining bug" from "the
  model is wrong more broadly". If the oracle agrees with the model on Felicia,
  the five failures are not one cause.

  WHY `watch` IS ENOUGH HERE, AND WHY THAT NEEDED CHECKING. `watch` fires once
  per STEP, i.e. once per emulated FRAME, and VSAV computes one to two logic
  ticks per frame -- so at turbo a per-step probe structurally cannot see a tick
  that was computed and never drawn, and `hooks = true` exists for exactly that.
  BUT the harness pins `game_speed` to 0, where nothing is skipped and one frame
  IS one tick. And tick durations are speed-INVARIANT: `game_speed` changes
  which ticks are drawn, never how many the animation lasts. So measuring at
  speed 0 is not a compromise, it is the right place to measure -- there is no
  skipping to confound it. The precondition below ASSERTS speed 0 rather than
  trusting it, because the whole result rests on step == tick.

  RUN IT:

    VSAV_ROLL_CHAR=felicia lemalta --ws FBNEO_TEST_1 test --alongside \
      --lua scripts/probes/anim/investigate_rollout_oracle.lua \
      --log rollout_oracle-felicia.log --marker ORACLE_DONE --timeout 240

  An `investigate_` probe: it reports a measurement and a delta. It does NOT
  assert the model is right, because the whole point is that for five
  characters it is not.

  PASS means the MEASUREMENT is sound, not that the model agrees:
    * game_speed is 0, so step == tick;
    * the rollout restored the machine (else every later number is suspect);
    * the attack actually came out -- non-vacuity. Zero attacking ticks passes
      every downstream check by saying nothing, and is what a probe pressing
      the wrong key looks like;
    * a start and an end boundary were both found inside the horizon.

  READ THE LOG for the answer: `oracle N ticks | model M ticks | delta D`.

  ---------------------------------------------------------------------------
  [MEASURED 2026-08-05] FIRST RESULTS, standing 5HP from neutral, speed 0:

    character   verify_phase_lanes   oracle   model   delta
    Demitri     passes                  35      35      +0
    Felicia     fails 25/89             36      37      -1

  THE CONTROL IS WHAT MAKES THIS USABLE. Demitri is a character the model gets
  right, and the oracle agrees with it EXACTLY -- so the oracle is not emitting
  a constant offset, and the -1 on Felicia is hers rather than a convention
  difference between the two clocks. One run of each localises "Felicia 25/89"
  to a specific, reproducible off-by-one on a specific move.

  THE LEAD WORTH CHASING, and it is cheap: `anim-block.lua` records that a
  `0x40` terminator is spent for duration **+1** (88 of 88 loop-backs,
  cast-wide). A model that adds that terminator tick where IS_ATTACKING has
  already cleared would be long by exactly one -- which is what Felicia shows.
  That is a hypothesis, NOT a finding: it has to be checked against her actual
  block, because Demitri's blocks end the same way and he is not off by one.

  NOT YET ESTABLISHED, so do not repeat it as fact:
    * whether the -1 holds for Felicia's OTHER moves, or only 5HP;
    * whether the other four failing characters show -1 or something else;
    * whether the four that CHAIN blocks differ in kind from Felicia, who does
      not chain and is the reason this probe defaults to her.
]]
local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local Scenario   = require 'scripts.dev.scenario'
local PhaseModel = require 'scripts.state.phase-model'
local PhaseFeed  = require 'scripts.state.phase-feed'
local Frameskip  = require 'scripts.state.frameskip'

local want = (os.getenv("VSAV_ROLL_CHAR") or "felicia"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "felicia" end

local run = Dev.begin{
  title = "rollout-measured attack boundaries vs the model's projection",
  log = "rollout_oracle-" .. slug .. ".log", marker = "ORACLE_DONE",
  savestate = want, require = { in_match = true },
}
if not run then return end
local log = run.log

if type(spec) ~= "table" or type(spec.rollout) ~= "function" then
  Dev.check(run, false, "spec.rollout is present")
  Dev.finish(run); return
end

-- STEP == TICK, or nothing below means what it says.
local speed = memory.readbyte(Frameskip.SPEED_ADDR)
Dev.check(run, speed == 0,
  ("game_speed is 0 so one step is one tick (got %d) -- above 0 a frame is "
   .. "1-2 ticks and `watch` cannot see the undrawn one"):format(speed))
if speed ~= 0 then Dev.finish(run); return end

local P  = MemoryMap.Player
local P1 = MemoryMap.P1_BASE
local P2 = MemoryMap.P2_BASE

local W = {
  { k = "atk",  addr = P1 + P.IS_ATTACKING,          size = 1 },
  { k = "anim", addr = P1 + 0x1C,                    size = 4 },  -- anim pointer
  { k = "sub",  addr = P1 + P.MOVE_SUBSTATE,         size = 1 },
  { k = "hit",  addr = P2 + P.BLOCKING_OR_HIT_FLAG,  size = 1 },
}
local function warg()
  local o = {}
  for i, s in ipairs(W) do o[i] = { addr = s.addr, size = s.size } end
  return o
end

-- BOTH ANSWERS MUST DESCRIBE THE SAME TICK, which decides the whole shape of
-- this probe. The model PROJECTS from the animation cursor, so sampling it
-- before the attack exists returns nothing; and a rollout RESTORES, so we
-- cannot be inside the attack after one. So: drive the attack LIVE until it
-- starts, sample the model there, and roll out from that exact tick.
--
-- THE KEY NAMES ARE DISCOVERED, NEVER GUESSED. A probe that invented them
-- pressed nothing for 180 frames, passed its neutral control, and reported zero
-- exchanges -- the failure this repo's harness exists to make impossible.
local KEYS = run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

-- The name `verify_defender_lanes` uses, which is the probe the docs point at
-- for input driving BECAUSE it demonstrably lands its hits. The vocabulary is
-- "<player> <full button name>" -- `hp P1` is not a key and pressed nothing.
local PUNCH = key("P1 Strong Punch")

local started, waited = false, 0
while not started and waited < 240 do
  -- Pulsed, not held: a held button gives one attack and then nothing, so a
  -- run that starts mid-recovery would never see a fresh start.
  pcall(joypad.set, { [PUNCH] = (waited % 20 < 3) })
  emu.frameadvance()
  waited = waited + 1
  started = memory.readbyte(P1 + P.IS_ATTACKING) == 1
end

if not started then
  -- NAME WHAT WAS AVAILABLE. The previous failure said only "the key name is
  -- wrong", which is the diagnosis and not the evidence -- so the next reader
  -- had to go and find the vocabulary themselves, as I did.
  local names = {}
  for k in pairs(KEYS or {}) do names[#names + 1] = tostring(k) end
  table.sort(names)
  log("available joypad keys: " .. (#names > 0 and table.concat(names, ", ")
                                    or "(none discovered)"))
end

Dev.check(run, started,
  ("the attack came out live within %d frames (pressed `%s`) -- if this fails "
   .. "the key name is wrong and everything below would be vacuous; the log "
   .. "lists what was actually available"):format(waited, tostring(PUNCH)))
if not started then Dev.finish(run); return end

-- THE MODEL'S PROJECTION, sampled on the tick the attack began.
local model_ticks
do
  local m = PhaseModel.lanes(PhaseFeed.observe(P1),
                             function(a) return memory.readbyte(a) end)
  model_ticks = m and m.span or nil
  log(("model role=%s span=%s"):format(tostring(m and m.role), tostring(model_ticks)))
end

-- THE ORACLE, from the same tick. Neutral input: the attack is already in
-- flight and we are watching it finish, not driving it. HORIZON is generous --
-- a whiffed heavy is well under 100 ticks for the cast, and an attack still
-- running at the end is itself the finding.
local HORIZON = math.min(spec.max_steps(), 160)
local plan = {}
for i = 1, HORIZON do plan[i] = Scenario.row{ p1 = { dir = 5 } } end

local r = spec.rollout{ steps = HORIZON, watch = warg(), inputs = plan }
Dev.check(run, r and r.restored,
  "the rollout restored the machine -- a silent failure here poisons every "
  .. "later measurement in the run")
if not (r and r.rows) then Dev.finish(run); return end

-- Walk the observed rows for the boundaries.
local first_atk, last_atk, first_hit, anim_changes = nil, nil, nil, 0
local prev_anim
for i, row in ipairs(r.rows) do
  local v = {}
  for j, s in ipairs(W) do v[s.k] = row[j] end
  if v.atk == 1 then
    first_atk = first_atk or i
    last_atk = i
  end
  if v.hit and v.hit ~= 0 and not first_hit then first_hit = i end
  if prev_anim and v.anim ~= prev_anim then anim_changes = anim_changes + 1 end
  prev_anim = v.anim
end

Dev.check(run, first_atk ~= nil,
  "the attack actually came out (non-vacuity -- 0 attacking ticks passes every "
  .. "check below by saying nothing, and is what a wrong key name looks like)")
Dev.check(run, last_atk ~= nil and last_atk < #r.rows,
  ("the attack ENDED inside the horizon (last attacking tick %s of %d) -- if it "
   .. "did not, the span is a floor and not a measurement")
  :format(tostring(last_atk), #r.rows))

if first_atk and last_atk then
  -- first_atk is 1 by construction: we rolled out FROM the tick the attack
  -- began. If it is not 1, IS_ATTACKING flickered and the span is suspect.
  local oracle = last_atk - first_atk + 1
  local delta = model_ticks and (oracle - model_ticks) or nil
  log(("ORACLE  char=%s  attacking ticks %d..%d  span=%d")
      :format(slug, first_atk, last_atk, oracle))
  log(("MODEL   span=%s"):format(tostring(model_ticks)))
  log(("DELTA   %s   (oracle minus model; 0 means they agree)")
      :format(delta and ("%+d"):format(delta) or "n/a -- model withheld"))
  -- COUNTS CURSOR MOVES, NOT BLOCK CHANGES, and the distinction matters.
  -- +0x1C is ANIM_FRAME_PTR, the cursor into the block, so it advances on every
  -- frame record -- 24 of them over Demitri's 35 ticks. It says nothing about
  -- whether the move chained a second BLOCK, which needs the block BASE
  -- watched instead. Reported as raw movement, deliberately unlabelled as
  -- chaining: an earlier version of this line called it that and it was wrong.
  log(("anim CURSOR moved %d time(s) over the attack (frame records advanced, "
       .. "NOT blocks chained -- that needs the block base, see header)")
      :format(anim_changes))
  if first_hit then
    log(("first opponent hit/block flag at tick %d (offset %d from attack start)")
        :format(first_hit, first_hit - first_atk))
  end
end

Dev.finish(run)
