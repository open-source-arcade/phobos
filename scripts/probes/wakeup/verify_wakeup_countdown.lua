--[[
  Is the countdown right on EVERY tick, in EVERY phase of the downed machine?

  WHAT THIS GATES. The model can now say how much of the roll slide is left for
  every character, not just the three whose handler arms +0x26. The other two
  mechanisms are read from the game's own state:

    animation  the cursor says which frame record is current (+0x1C) and how
               many ticks remain of it (+0x20); the rest of the block is ROM
    physics    run the integrator forward from the CURRENT Y velocity and
               position -- the same four adds and a compare the game runs

  Both are derivations, not estimates, so they are checkable to the tick.

  THE CHECK IS THE ONLY ONE WORTH MAKING. A countdown that is merely plausible
  -- starts near the right number, ends near zero -- is exactly what this
  project has shipped wrong before. So this asserts the STRONGEST form: at every
  tick of the slide, the model's claim must equal the ticks actually remaining,
  which is known afterwards because the recording says when the phase ended.

      claimed(tick i)  ==  last_slide_tick - i + 1

  Off by a constant anywhere and it fails; off by one only at the boundary and
  it fails. There is no tolerance and no fitting.

  IT ALSO CHECKS THE COUNTDOWN IS MONOTONE. A remainder that jumps around while
  averaging out would satisfy a start-and-end check and be useless to read.

    VSAV_ROLL_CHAR=bulleta lemalta test --alongside \
      --lua scripts/probes/wakeup/verify_wakeup_countdown.lua \
      --log wakeup_countdown-bulleta-roll.log --marker COUNTDOWN_DONE --timeout 300

  `--log` CARRIES THE MODE AS WELL AS THE CHARACTER, for the reason stated in
  the Dev.begin comment below. Set VSAV_WAKEUP_MODE=getup and it becomes
  `wakeup_countdown-bulleta-getup.log`. Until 2026-08-06 `probe_headers.py`
  skipped the `("..."):format(...)` log form entirely and could not have caught
  a mismatch here.

  EXPECT: `SUMMARY: 9 passed, 0 failed` for a ROLL run (two derivable phases,
  slide and recovery, each contributing an exactness check and a monotonicity
  check), and `7 passed, 0 failed` for a GET-UP run (one phase, so two fewer).

  The two lines that carry the verdict, and neither is the count:

    # state 6 (slide, derivable): N tick(s), 0 wrong
    # TOTAL: N tick(s) across P phase(s), 0 wrong

  `0 wrong` is the claim. Anything else is the model disagreeing with
  `last_tick_of_phase - i + 1`, which is arithmetic on the recording rather than
  a second model, so a disagreement is the model's.

  [MEASURED 2026-08-02/03] logs beside this file:

    bulleta roll    2 phases   29 ticks   0 wrong     9 passed, 0 failed
    zabel   roll    2 phases   36 ticks   0 wrong     9 passed, 0 failed
      (slide  LANDED_STATE 6, rows 111..130, 20 ticks
       recov  LANDED_STATE 2, rows 131..146, 16 ticks)
    jedah   roll    2 phases   37 ticks   0 wrong     9 passed, 0 failed
    qbee    roll    2 phases   40 ticks   0 wrong     9 passed, 0 failed
    qbee    getup   1 phase    15 ticks   0 wrong     7 passed, 0 failed
    felicia getup   1 phase    10 ticks   0 wrong     7 passed, 0 failed

  343 ticks across fifteen characters at 0 wrong is the figure
  `verify_actionable_total.lua` opens by citing; these six logs are part of it.

  FAIL LOOKS LIKE: a nonzero `wrong` count with a `first disagreement` line
  naming the row -- read that row's LANDED_STATE, because a constant offset
  across a whole phase is a boundary convention while a single bad tick at the
  phase edge is an exit-tick problem. `N phase(s) checked, expected at least M`
  failing means the run never entered the phase the ROM predicts, so nothing was
  measured; and `mode '<x>' and ROLL_DIRECTION agree` failing means the run
  measured the other branch entirely -- a get-up recorded under a roll's
  filename looks perfectly consistent and is the wrong machine.
]]
local Dev         = require 'scripts.dev.harness'
local MemoryMap   = require 'scripts.state.memory-map'
local Observers   = require 'scripts.state.observers'
local Recorder    = require 'scripts.dev.recorder'
local Scenario    = require 'scripts.dev.scenario'
local WakeupModel = require 'scripts.state.wakeup-model'

-- roll (default) or getup. The GET-UP is the no-roll path: P1 presses nothing
-- after the sweep, so ROLL_DIRECTION stays 0 and the handler runs its 0x44
-- animation instead of a roll. Same machine, different branch, and it needs its
-- own run because a single knockdown cannot be both.
local mode = (os.getenv("VSAV_WAKEUP_MODE") or "roll"):lower()
local want = (os.getenv("VSAV_ROLL_CHAR") or "zabel"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "the mid-slide countdown, checked on every tick",
  -- THE MODE IS IN THE FILENAME. Without it the get-up run overwrites the roll
  -- run's log and .ndjson for the same character -- which is exactly the
  -- mistake record_animation_roll made across the cast, one level down: there
  -- the character was missing from the name, here the mode was.
  log = ("wakeup_countdown-%s-%s.log"):format(slug, mode), marker = "COUNTDOWN_DONE",
  savestate = want,
  streams = true,
  require = { in_match = true },
}
if not run then return end
local log = run.log

if not (type(emu) == "table" and emu.in_rollout) then
  Dev.check(run, false, "needs observable-rollout support"); Dev.finish(run); return
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6
-- BUDGET REBALANCED, NOT LENGTHENED, and the difference matters.
--
-- The tail has to outlast the LONGEST phase, not the average one: at 130 the
-- recording cut Q-Bee's 53-tick recovery off after 16 ticks, and a truncated
-- run makes the ORACLE wrong rather than the model -- it read as the model
-- claiming 53 where "only 16 remained", when 16 was merely where the recording
-- stopped.
--
-- The obvious fix -- a longer rollout -- does not work. spec.rollout cost is
-- badly superlinear in steps: 190 steps completes in about a minute, while 230
-- and 270 both fail to finish inside 380 seconds. So the TOTAL stays at the
-- known-good 190 and the approach is shortened instead, moving 30 ticks from
-- the walk (which only has to close distance) to the tail (which has to outlast
-- a 53-tick recovery). See docs/harness.md on rollout cost.
local APPROACH, HORIZON = 30, 160
local plan = {}
for i = 1, APPROACH do plan[i] = Scenario.row{ p2 = { dir = p2_toward } } end
for i = 1, HORIZON do
  -- Mashing is what ARMS the roll. Withhold it and the same sweep produces a
  -- get-up instead, which is the only way to reach the 0x44 branch.
  local p1 = (mode == "roll" and i > 12)
             and { dir = p2_toward, lp = (i % 2 == 0) } or nil
  plan[APPROACH + i] = Scenario.row{
    p1 = p1, p2 = { dir = i < 4 and 2 or 5, hk = i < 4 },
  }
end

local rec = Recorder.open{ run = run, base = P1,
                           observers = Observers.WAKEUP, name = slug }
rec:start()
local r = rec:rollout{ steps = APPROACH + HORIZON, inputs = plan }
rec:stop()

Dev.check(run, r and r.restored, "the rollout restored the machine")

local defender = memory.readbyte(P1 + P.CHAR_ID)
local dec = WakeupModel.decoded_for(defender)
Dev.check(run, dec ~= nil, "the ROM decode covers this character")
if not dec then Dev.finish(run); return end
log(("# %s: mode=%s kind=%s | slide %d, recovery %s (%s), getup %s (%s)")
  :format(slug, mode, dec.kind, dec.slide_state,
          tostring(dec.recovery_state), tostring(dec.recovery_exit),
          tostring(dec.getup_state), tostring(dec.getup_exit)))

-- Did the intended BRANCH actually happen? A get-up run where P1 rolled anyway
-- would check the wrong phase and pass, and a roll run where nobody rolled has
-- nothing to measure.
local saw_roll = false
for _, row in ipairs(rec.rows) do
  if (row.roll_dir or 0) ~= 0 then saw_roll = true end
end
Dev.check(run, (mode == "roll") == saw_roll,
  ("mode '%s' and ROLL_DIRECTION agree (rolled = %s)"):format(mode, tostring(saw_roll)))

-- EVERY PHASE of the downed machine, not just the slide.
--
-- The slide was checked first because it is where the three mechanisms differ.
-- The recovery and the get-up are one mechanism -- both end on
-- `tst.b 0x21(a6) / bpl`, exactly like the animation slide -- but "one
-- mechanism" is a claim about the ROM, and the point of this file is that such
-- claims get measured rather than reasoned. Each phase is a contiguous run of
-- one LANDED_STATE value, so once the run ends its true remaining time at every
-- tick inside it is known, and that is the oracle.
local runs = {}
for i, row in ipairs(rec.rows) do
  if row.substate == 10 then
    local st = row.landed or 0
    local prev = runs[#runs]
    if prev and prev.state == st and prev.last == i - 1 then
      prev.last = i
    else
      runs[#runs + 1] = { state = st, first = i, last = i }
    end
  end
end

log("# LANDED_STATE runs while downed:")
for _, r0 in ipairs(runs) do
  log(("#   state %-2d rows %3d..%-3d (%d ticks)")
    :format(r0.state, r0.first, r0.last, r0.last - r0.first + 1))
end

-- WHICH PHASE IS THE RECOVERY IS READ FROM ROM, not inferred from the number.
-- The shared handler runs 0 -> 4 -> 6 -> 2, so its recovery phase has a LOWER
-- LANDED_STATE than its slide, and `state > slide_state` silently skipped it --
-- Zabel's sixteen-tick recovery went unchecked while the run still reported
-- everything green. `recovery_state` comes from the slide phase's own exit
-- write, and is nil for the two characters who have no recovery phase at all.
-- Returns the lane to watch, a label, and whether the model is SUPPOSED to be
-- able to put a number on it.
--
-- Not every phase is derivable, and that is a fact about the ROM rather than a
-- shortcoming: Q-Bee's recovery and the get-ups of Victor, Felicia and Q-Bee
-- exit on +0x23, a completion flag whose timing is not decoded, so no animation
-- remainder describes them. Demanding a number there is how a wrong one gets
-- added to make a test pass -- it already produced a 53-tick countdown on a
-- 16-tick phase. So a non-derivable phase is checked just as hard, in the
-- opposite direction: the model must WITHHOLD on every tick of it.
local function lane_for(state)
  if mode == "getup" then
    if state == (dec.getup_state or 2) then
      return WakeupModel.KIND.getup, "getup", dec.getup_exit ~= nil
    end
    return nil
  end
  if state == dec.slide_state then
    return WakeupModel.KIND.roll_slide, "slide", true
  end
  if dec.recovery_state and state == dec.recovery_state then
    return WakeupModel.KIND.roll_recovery, "recovery", dec.recovery_exit ~= nil
  end
  return nil
end

-- Runs shorter than three ticks are dispatch hops, not phases with a remainder
-- worth claiming, and a two-tick run cannot show a countdown from noise.
local MIN_TICKS = 3

local total_checked, total_wrong, phases = 0, 0, 0
for _, r0 in ipairs(runs) do
  local kind, label, derivable = lane_for(r0.state)
  local n = r0.last - r0.first + 1
    -- A run that reaches the end of the recording is TRUNCATED: its real length
    -- is unknown, so `last - i + 1` is not the ticks remaining, it is the ticks
    -- remaining *in the recording*. Using it as ground truth marks a correct
    -- model wrong. Skipped and reported, never silently dropped.
  local complete = r0.last < #rec.rows
  if kind and n >= MIN_TICKS and not complete then
    log(("# state %d (%s): TRUNCATED at the end of the recording (%d ticks) -- not checked")
      :format(r0.state, label, n))
  end
  if kind and n >= MIN_TICKS and complete then
    local checked, wrong, first_wrong = 0, 0, nil
    local prev, monotone = nil, true
    for i = r0.first, r0.last do
      local m = WakeupModel.lanes(rec.rows[i])
      local claim = nil
      for _, l in ipairs(m.lanes) do
        if l.kind == kind and l.exact then claim = l.frames end
      end
      -- Derivable: the claim must be the remaining ticks. Not derivable: the
      -- claim must be absent. Same loop, opposite expectation.
      local truth = derivable and (r0.last - i + 1) or nil
      checked = checked + 1
      if claim ~= truth then
        wrong = wrong + 1
        if not first_wrong then
          first_wrong = ("row %d: claimed %s, expected %s")
            :format(i, tostring(claim), tostring(truth))
        end
      end
      if prev and claim and claim >= prev then monotone = false end
      prev = claim
    end

    phases = phases + 1
    total_checked, total_wrong = total_checked + checked, total_wrong + wrong
    log(("# state %d (%s, %s): %d tick(s), %d wrong%s")
      :format(r0.state, label, derivable and "derivable" or "NOT derivable",
              checked, wrong, first_wrong and ("  -- " .. first_wrong) or ""))
    if derivable then
      Dev.check(run, wrong == 0,
        ("%s (LANDED_STATE %d) counts down exactly on every tick (%d of %d wrong)")
          :format(label, r0.state, wrong, checked))
      Dev.check(run, monotone,
        ("%s decreases every tick -- a countdown, not noise"):format(label))
    else
      Dev.check(run, wrong == 0,
        ("%s (LANDED_STATE %d) has no decoded exit, so the model WITHHOLDS on all %d tick(s)")
          :format(label, r0.state, checked))
    end
  end
end

log(("# TOTAL: %d tick(s) across %d phase(s), %d wrong")
  :format(total_checked, phases, total_wrong))

-- Demitri and Bishamon have NO recovery phase -- their slide writes the
-- actionable state directly -- so demanding two phases would fail them for
-- being correct. The ROM says which case this character is.
local want_phases = (mode == "getup") and 1 or (dec.recovery_state and 2 or 1)
Dev.check(run, phases >= want_phases,
  ("%d phase(s) checked, expected at least %d (recovery_state=%s)")
    :format(phases, want_phases, tostring(dec.recovery_state)))
Dev.check(run, total_wrong == 0,
  ("every phase is exact (%d of %d ticks wrong)"):format(total_wrong, total_checked))

Dev.finish(run)
